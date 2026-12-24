package local.stash.storage

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import local.stash.document.DocumentError
import local.stash.document.Node
import local.stash.document.Schema
import local.stash.document.plainText
import local.stash.model.CheckIn
import local.stash.model.Library
import local.stash.model.LibraryChange
import local.stash.model.LibraryState
import local.stash.model.TaskFilter
import local.stash.model.Note
import local.stash.model.newId

/** What could not be saved. All of it is still in the app. */
data class SaveProblems(
    /** Why, in words for the person using it. */
    val message: String? = null,
    /** Notes that were changed somewhere else while they were edited here. The library file keeps what was written here. */
    val conflicts: Set<String> = emptySet(),
) {
    val isEmpty: Boolean get() = message == null && conflicts.isEmpty()
}

/**
 * Keeps a [Library] in a folder: loads it once and then saves every change in the background.
 *
 * Use it from the one thread that its scope runs on. The scope has to live as long as the app, so that a save
 * isn't cut off when a screen closes.
 */
class Storage private constructor(
    private val file: LibraryFile, val library: Library, private var stored: Contents, private val scope: CoroutineScope,
    conflicts: Set<String>,
) {
    private sealed interface Key {
        data object Notebooks : Key
        data class OfNote(val id: String) : Key
        data class DeleteNote(val id: String) : Key
        data object Projects : Key
        data object Habits : Key
        data object DayOrder : Key
        /** Takes in what a sync downloaded. */
        data object Synced : Key
    }
    private data class CheckInKey(val habit: String, val day: LocalDate)
    /** What the library file holds of a note. */
    private class StoredNote(val revision: Long, val note: Note?)
    /** What the library file holds, to build on it and to send only what changed. */
    private class Contents(
        val notes: MutableMap<String, StoredNote>, val notebooks: MutableMap<String, JsonObject>,
        var preferences: Long, var appearance: JsonElement,
        val projects: MutableMap<String, JsonObject>, val tasks: MutableMap<String, JsonObject>,
        val habits: MutableMap<String, JsonObject>, val checkIns: MutableMap<CheckInKey, JsonObject>,
    )

    private val queue = SaveQueue<Key>(scope, urgent = Key.Notebooks)
    private val changedProjects = sortedSetOf<String>()
    private val changedTasks = sortedSetOf<String>()
    private val changedHabits = sortedSetOf<String>()
    private val changedCheckIns = linkedSetOf<CheckInKey>()
    /** Changes the library refused, and why. Changing them, or trying again, saves them once more. */
    private val refused = LinkedHashMap<LibraryChange, String>()

    private val _filters = MutableStateFlow(readFilters(stored.appearance["taskFilters"]))
    val filters: StateFlow<List<TaskFilter>> = _filters

    /** Filters are local appearance preferences, alongside the current app's other settings. */
    fun setFilters(filters: List<TaskFilter>) {
        if (filters == _filters.value) return
        val settings = stored.appearance as? JsonObject ?: firstAppearance
        stored.appearance = settings.with("taskFilters" to filters.map { it.record() })
        _filters.value = filters
        changed(LibraryChange.Notebooks)
    }

    private val _shown = MutableStateFlow(library.state)
    /** Everything the app shows. */
    val shown: StateFlow<LibraryState> = _shown
    private val _sync = MutableStateFlow(SyncState())
    /** How syncing goes. Connecting and syncing are further down. */
    val sync: StateFlow<SyncState> = _sync
    /** Called right after synced changes were put into the library, before anything else is saved. */
    var onSynced: () -> Unit = {}
    private var automaticSync: kotlinx.coroutines.Job? = null
    private var lastChange = TimeSource.Monotonic.markNow()

    private val _problems = MutableStateFlow(SaveProblems(conflicts = conflicts))
    val problems: StateFlow<SaveProblems> = _problems

    /** What was typed in an open note and isn't in the library yet. */
    var draft: (String) -> Draft? = { null }
    class Draft(val title: String, val content: Node)

    init {
        library.onChange = { changes ->
            _shown.value = library.state
            changes.forEach(::changed)
        }
    }

    // Opening

    companion object {
        /** Opens the library in a folder, or makes a new one. */
        suspend fun open(folder: File, tokens: TokenStore, scope: CoroutineScope): Storage {
            val file = LibraryFile(folder, tokens)
            try {
                val read = read(file)
                val library = Library(read.state)
                library.storedNotes = read.contents.notes.keys.toSet()
                val sync = syncRecord(file.call("sync_status"))
                return Storage(file, library, read.contents, scope, read.conflicts).also { it.showSync(sync) }
                    .also { scope.launch(Dispatchers.IO) { it.buildSearchIndex() } }
            } catch (error: Exception) {
                file.close()
                throw error
            }
        }
        /** The settings a library has to have. */
        private val firstAppearance = jsonOf("noteFont" to "system", "codeFont" to "sf-mono", "size" to 17, "width" to 80)

        private class Read(val contents: Contents, val state: LibraryState, val conflicts: Set<String>)
        /** Everything in the file, besides the contents of notes. */
        private suspend fun read(file: LibraryFile, shownPlaces: Map<String, Int>? = null): Read {
            val main = file.call("library")
            val projects = file.call("projects")
            val habits = file.call("habits")
            val lists = file.call("checklists")
            val activity = file.call("activity")
            val places = shownPlaces ?: dayOrder(file)
            return withContext(Dispatchers.Default) { read(main, projects, habits, lists, activity, places) }
        }
        private fun noteDays(log: JsonElement) =
            log.list.associate { LocalDate.parse(it.text("date")) to it["notes"].long!!.toInt() }

        private fun read(
            main: JsonElement, projects: JsonElement, habits: JsonElement, lists: JsonElement, activity: JsonElement, places: Map<String, Int>,
        ): Read {
            fun records(list: JsonElement?) = list.list.associateTo(LinkedHashMap()) { it.id to it as JsonObject }
            fun Map<String, JsonObject>.live() = values.filter { !it.isDeleted }

            val progress = lists.list.associate { it.id to Note.Progress(it["done"].long!!.toInt(), it["total"].long!!.toInt()) }
            val notes = main["notes"].list.map { note(it, progress[it.id]) }
            val checkIns = habits["checkins"].list.mapNotNull { record ->
                val day = try { LocalDate.parse(record.text("date")) } catch (_: DateTimeException) { return@mapNotNull null }
                CheckInKey(record.text("habitId"), day) to record as JsonObject
            }.toMap(LinkedHashMap())
            val contents = Contents(
                main["notes"].list.zip(notes).associateTo(LinkedHashMap()) { (record, note) -> note.id to StoredNote(record.revision, note) },
                records(main["notebooks"]), main["preferencesRevision"].long ?: 0, main["appearance"] ?: JsonNull,
                records(projects["projects"]), records(projects["tasks"]), records(habits["habits"]), checkIns,
            )

            // What was written here before the app ended is still a draft, on the version it was made to.
            val drafts = HashMap<String, Note>()
            for (draft in main["conflicts"].list.map { it["draft"]!! }) {
                val old = contents.notes[draft.id]?.takeIf { it.note?.isLinked == false } ?: continue
                try { drafts[draft.id] = old.note!!.with(draft) } catch (error: DocumentError) {
                    // It stays in the file, for a version that can read it.
                    System.err.println("A kept draft could not be read: $error")
                    continue
                }
                contents.notes[draft.id] = StoredNote(draft["expectedRevision"].long ?: 0, old.note)
            }
            val state = LibraryState(
                main["notebooks"].list.map(::notebook), notes.map { drafts[it.id] ?: it },
                contents.projects.live().map(::project),
                contents.tasks.live().mapNotNull { task(it, ZoneId.systemDefault())?.copy(dayOrder = places[it.id]) },
                contents.habits.live().mapNotNull(::habit),
                checkIns.entries.filter { (key, record) -> checkIn(record) != CheckIn() && contents.habits[key.habit]?.isDeleted == false }
                    .groupBy({ it.key.habit }) { it.key.day to checkIn(it.value) }.mapValues { it.value.toMap() },
                noteDays(activity),
            )
            return Read(contents, state, drafts.keys)
        }

        private fun dayOrderFile(file: LibraryFile) = File(file.folder, "day-order.json")
        /** A damaged file only costs the order, so it doesn't keep the library from opening. */
        private suspend fun dayOrder(file: LibraryFile): Map<String, Int> = withContext(Dispatchers.IO) {
            val places = dayOrderFile(file)
            if (!places.exists()) return@withContext emptyMap()
            try {
                (Json.parseToJsonElement(places.readText()) as JsonObject).mapValues { it.value.long!!.toInt() }
            } catch (error: Exception) {
                System.err.println("The order of tasks on their days could not be read: $error")
                emptyMap()
            }
        }
    }
    private suspend fun buildSearchIndex() {
        try { file.call("build_search_index") } catch (error: StorageError) {
            System.err.println("The search index could not be built: $error")
        }
    }

    /**
     * Puts a note's content into the library, if it isn't there yet. Throws a [local.stash.document.DocumentError]
     * for a note with something this version doesn't know.
     */
    suspend fun load(id: String) {
        var content: Node
        do {
            if (library.state.note(id)?.content != null) return
            val revision = stored.notes[id]?.revision
            content = file.content(id)
            // A sync may have changed the note while it was being read.
        } while (revision != stored.notes[id]?.revision)
        if (library.state.note(id)?.content != null) return
        library.adoptNote(id) { it.withContent(content) }
        val old = stored.notes[id] ?: return
        stored.notes[id] = StoredNote(old.revision, old.note?.withContent(content))
    }

    /** Read the full body even for a note that has only appeared in a list. */
    suspend fun duplicate(id: String): Note {
        load(id)
        val source = library.state.note(id)?.takeUnless { it.isLinked || it.isTrashed }
            ?: throw StorageError("This note is no longer available.")
        val current = draft(id)
        val title = (current?.title ?: source.title).ifBlank { "Untitled" }
        val body = current?.content ?: source.content ?: throw StorageError("The note could not be read.")
        val copy = source.copy(id = newId(), title = "$title copy", isPinned = false, updated = Instant.now())
            .withContent(body.duplicated())
        library.add(copy)
        return copy
    }

    /** Delete between saves, never over a newer revision or a restore that arrived during Undo. */
    suspend fun deleteTrashed(note: Note) {
        val id = note.id
        if (!note.isTrashed || note.isLinked) throw StorageError("Only ordinary notes in Trash can be deleted.")
        if (!save()) throw StorageError("Save your changes before deleting this note.")
        val key = Key.DeleteNote(id)
        var result: Result<Unit>? = null
        queue.add(key) {
            result = try {
                val revision = stored.notes[id]?.revision
                if (revision == null || library.state.note(id) != note || id in problems.value.conflicts) {
                    throw StorageError("The note changed. Check Trash and try again.")
                }
                file.call("delete_trashed_note", jsonOf("id" to id, "expectedRevision" to revision))
                stored.notes.remove(id)
                library.load(library.state.copy(notes = library.state.notes.filterNot { it.id == id }), stored.notes.keys.toSet())
                lastChange = TimeSource.Monotonic.markNow()
                Result.success(Unit)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                Result.failure(error)
            }
        }
        queue.flush()
        if (result == null) {
            queue.remove(key)
            throw StorageError("The library could not be saved.")
        }
        result.getOrThrow()
    }

    /** Editing the time or removing the date would replace a separate plan or a multi-day schedule. */
    fun hasExtraSchedule(id: String): Boolean =
        stored.tasks[id]?.let { !shown(it, ZoneId.systemDefault()).fits } ?: false

    /** Refresh the local edit log after leaving the editor, including a save still in the queue. */
    suspend fun noteActivity(): Map<LocalDate, Int> {
        save()
        val log = file.call("activity")
        return withContext(Dispatchers.Default) { noteDays(log) }
    }

    suspend fun backlinks(id: String): List<String> {
        save()
        return file.call("backlinks", jsonOf("id" to id)).strings
    }

    val pdfs = PdfLibrary(file)

    /** The shared store creates the note and mapping together. Never overwrite an open draft. */
    suspend fun companionNote(pdf: PdfFile): String {
        val record = file.call("ensure_pdf_companion", jsonOf("id" to pdf.id))
        val id = record.id
        if (library.state.note(id) == null) {
            val added = note(record, null)
            stored.notes[id] = StoredNote(record.revision, added)
            library.load(library.state.copy(notes = library.state.notes + added), library.storedNotes + id)
        }
        return id
    }

    /** Read the indexed references, including a task just inserted into the open note. */
    suspend fun taskMentions(id: String): List<String> {
        save()
        return file.call("task_mentions", jsonOf("id" to id)).strings
    }

    /** Read committed schedules, including fields the phone editor cannot represent. */
    suspend fun reminderTasks(zone: ZoneId): List<local.stash.model.RemindedTask> {
        save()
        val records = stored.tasks.values.toList()
        return withContext(Dispatchers.Default) { records.mapNotNull { remindedTask(it, zone) } }
    }

    // Saving

    /** An open note was typed in. Its text is read when it is saved, so this costs nothing. */
    fun typed(id: String) = changed(LibraryChange.OfNote(id))

    /** Saves everything now, for example before the app is left. False when something could not be saved. */
    suspend fun save(): Boolean {
        // Something may change while the rest is being saved.
        do {
            if (queue.flush() != null) break
        } while (queue.status.value == SaveQueue.Status.SAVING)
        return problems.value.isEmpty
    }
    /** Tries again what could not be saved. */
    suspend fun retry(): Boolean {
        refused.keys.toList().forEach(::changed)
        return save()
    }
    /** Waits for the calls that are running, and lets go of the folder. */
    suspend fun close() {
        automaticSync?.cancel()
        save()
        withContext(Dispatchers.IO) { file.close() }
    }

    private fun changed(change: LibraryChange) {
        lastChange = TimeSource.Monotonic.markNow()
        when (change) {
            LibraryChange.Notebooks -> add(Key.Notebooks, ::saveNotebooks)
            LibraryChange.DayOrder -> queue.add(Key.DayOrder, ::saveDayOrder)
            is LibraryChange.OfNote -> add(Key.OfNote(change.id)) { attempt: Attempt<NoteInput> -> saveNote(change.id, attempt) }
            is LibraryChange.OfProject -> {
                changedProjects += change.id
                add(Key.Projects, ::saveProjects)
            }
            is LibraryChange.OfTask -> {
                changedTasks += change.id
                add(Key.Projects, ::saveProjects)
            }
            is LibraryChange.OfHabit -> {
                changedHabits += change.id
                add(Key.Habits, ::saveHabits)
            }
            is LibraryChange.OfCheckIn -> {
                changedCheckIns += CheckInKey(change.habitId, change.day)
                add(Key.Habits, ::saveHabits)
            }
        }
    }
    /**
     * What a save sent. It stays the same when the save is repeated, so that a save that did arrive is
     * recognized and not made twice.
     */
    private class Attempt<Input> { var input: Input? = null }
    private fun <Input> add(key: Key, save: suspend (Attempt<Input>) -> Unit) {
        val attempt = Attempt<Input>()
        queue.add(key) { save(attempt) }
    }
    private fun show(failure: String? = null, conflicts: Set<String> = problems.value.conflicts) {
        _problems.value = SaveProblems(failure ?: refused.values.firstOrNull(), conflicts)
    }
    /**
     * A record the library refuses must not keep the others from being saved. When the file itself fails,
     * everything waits.
     */
    private suspend fun attempt(change: LibraryChange, title: String, save: suspend () -> Unit) {
        try {
            save()
            refused -= change
            show()
        } catch (error: StorageError) {
            if (error.isFile) throw failed(error)
            refused[change] = "“${if (title.length > 40) title.take(38) + "…" else title}”: ${error.message}"
            show()
        } catch (error: IOException) {
            throw failed(error)
        }
    }
    private fun failed(error: Exception): Exception = error.also { show(it.message ?: it.toString()) }

    private class NoteInput(val note: Note, val hasContent: Boolean, val revision: Long) {
        val operation = newId()
        fun json(): JsonObject {
            val details = jsonOf(
                "id" to note.id, "title" to note.title, "notebookIds" to note.notebookIds, "quickAccess" to note.isQuickAccess,
                "tags" to note.tags, "text" to "", "pinned" to note.isPinned, "trashed" to note.isTrashed,
                "status" to note.status?.id, "expectedRevision" to revision, "operationId" to operation,
            )
            // Without content only the note's details change.
            val content = note.content?.takeIf { hasContent } ?: return details
            return details.with("content" to content.json, "text" to content.plainText)
        }
    }
    private suspend fun saveNote(id: String, attempt: Attempt<NoteInput>) {
        val input = attempt.input ?: run {
            var note = library.state.note(id) ?: return
            draft(id)?.let { note = note.copy(title = it.title, content = it.content) }
            val old = stored.notes[id]
            // A new note is only kept once there is something in it.
            if (old == null && note.title.isEmpty() && note.content == Schema.notes.emptyDocument) return
            val hasContent = note.content != null && note.content !== old?.note?.content
            val before = old?.note
            if (!hasContent && before != null && before.hasSameDetails(note)) return
            NoteInput(note, hasContent, old?.revision ?: 0).also { attempt.input = it }
        }
        attempt(LibraryChange.OfNote(id), input.note.displayTitle) {
            val saved = try {
                file.call("save_note", input = input::json) { it }
            } catch (error: StorageError) {
                if (!error.isConflict) throw error
                show(conflicts = problems.value.conflicts + id)
                return@attempt
            }
            if (id in problems.value.conflicts) {
                file.call("clear_conflict", jsonOf("id" to id))
                show(conflicts = problems.value.conflicts - id)
            }
            stored.notes[id] = StoredNote(saved.revision, input.note)
            library.storedNotes += id
            if (input.hasContent) library.adoptNote(id) { it.copy(tags = saved["tags"].strings) }
        }
    }

    private suspend fun saveNotebooks(attempt: Attempt<JsonObject>) {
        val input = attempt.input ?: jsonOf(
            "notebooks" to library.state.notebooks.map { it.record(stored.notebooks[it.id]) },
            "expectedRevision" to stored.preferences, "operationId" to newId(),
            // With all the settings that only the current app has.
            "appearance" to if (stored.appearance is JsonNull) firstAppearance else stored.appearance,
        ).also { attempt.input = it }
        attempt(LibraryChange.Notebooks, "Notebooks") {
            stored.preferences = file.call("save_preferences", input).revision
            for (record in input["notebooks"].list) stored.notebooks[record.id] = record as JsonObject
        }
    }

    /** Records to save together. The library takes all of them or none. */
    private class Records(
        /** The two kinds, by the name of their list. */
        val lists: Map<String, List<Outgoing>>,
    ) {
        class Outgoing(val change: LibraryChange, val title: String, val record: JsonObject)
        fun json(only: Outgoing? = null) =
            JsonObject(lists.mapValues { (_, list) -> json(list.filter { only == null || it === only }.map { it.record }) })
    }
    private suspend fun save(records: Records, send: suspend (JsonObject) -> Unit) {
        val all = records.lists.values.flatten()
        if (all.isEmpty()) return
        try {
            send(records.json())
            refused -= all.map { it.change }.toSet()
            show()
        } catch (error: StorageError) {
            if (error.isFile) throw failed(error)
            // One by one, only those with something wrong stay behind.
            for (one in all) attempt(one.change, one.title) { send(records.json(one)) }
        }
    }
    private fun outgoing(change: LibraryChange, title: String, old: JsonObject?, new: JsonObject?): Records.Outgoing? {
        val record = new ?: old ?: return null
        return Records.Outgoing(change, title, record.outgoing(old.revision, deleted = new == null))
    }

    private suspend fun saveProjects(attempt: Attempt<Records>) {
        val records = attempt.input ?: run {
            var last = stored.projects.values.mapNotNull { it["sort"].double }.maxOrNull() ?: 0.0
            val projects = changedProjects.mapNotNull { id ->
                val old = stored.projects[id]
                val project = library.state.project(id)
                if (old == null) last++
                outgoing(LibraryChange.OfProject(id), project?.name ?: "Project", old, project?.record(old, last))
            }
            val tasks = changedTasks.mapNotNull { id ->
                val old = stored.tasks[id]
                val task = library.state.task(id)
                outgoing(LibraryChange.OfTask(id), task?.title ?: "Task", old, task?.record(old, ZoneId.systemDefault()))
            }
            changedProjects.clear()
            changedTasks.clear()
            Records(mapOf("projects" to projects, "tasks" to tasks)).also { attempt.input = it }
        }
        save(records) { input ->
            val saved = file.call("save_projects", input)
            for (record in saved["projects"].list) stored.projects[record.id] = record as JsonObject
            for (record in saved["tasks"].list) stored.tasks[record.id] = record as JsonObject
        }
    }
    private suspend fun saveHabits(attempt: Attempt<Records>) {
        val records = attempt.input ?: run {
            var last = stored.habits.values.mapNotNull { it["sort"].double }.maxOrNull() ?: 0.0
            val habits = changedHabits.mapNotNull { id ->
                val old = stored.habits[id]
                val habit = library.state.habit(id)
                // A delete can reach disk before an unsaved check-in. On Undo reconcile additions,
                // edits and cleared days with the rows kept under the deleted habit.
                if (habit != null && (old == null || old.isDeleted)) {
                    val days = library.state.checkIns[id].orEmpty()
                    val storedDays = if (old == null) emptyList() else stored.checkIns.keys.filter { it.habit == id }.map { it.day }
                    for (day in days.keys + storedDays) {
                        val key = CheckInKey(id, day)
                        val before = stored.checkIns[key]?.let(::checkIn) ?: CheckIn()
                        if (before != (days[day] ?: CheckIn())) changedCheckIns += key
                    }
                }
                if (old == null) last++
                outgoing(LibraryChange.OfHabit(id), habit?.name ?: "Habit", old, habit?.record(old, last, Instant.now()))
            }
            // Those of a deleted habit stay, for when it comes back.
            val checkIns = changedCheckIns.mapNotNull { key ->
                val habit = library.state.habit(key.habit) ?: return@mapNotNull null
                val new = library.state.checkIn(key.habit, key.day)
                val record = jsonOf("habitId" to key.habit, "date" to key.day.toString(), "done" to new.isDone, "note" to new.note)
                outgoing(LibraryChange.OfCheckIn(key.habit, key.day), habit.name, stored.checkIns[key], record)
            }
            changedHabits.clear()
            changedCheckIns.clear()
            Records(mapOf("habits" to habits, "checkins" to checkIns)).also { attempt.input = it }
        }
        save(records) { input ->
            val saved = file.call("save_habits", input)
            for (record in saved["habits"].list) stored.habits[record.id] = record as JsonObject
            for (record in saved["checkins"].list) {
                stored.checkIns[CheckInKey(record.text("habitId"), LocalDate.parse(record.text("date")))] = record as JsonObject
            }
        }
    }

    /** The order of tasks on a day has no field in the library yet, so it stays on this phone. */
    private suspend fun saveDayOrder() {
        val places = JsonObject(library.state.tasks.mapNotNull { task -> task.dayOrder?.let { task.id to JsonPrimitive(it) } }.toMap())
        try {
            withContext(Dispatchers.IO) {
                val target = dayOrderFile(file).toPath()
                val new = target.resolveSibling("day-order.new")
                Files.write(new, places.toString().toByteArray())
                Files.move(new, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
            }
        } catch (error: IOException) {
            throw failed(error)
        }
    }

    // Conflicts

    enum class Resolution {
        /** What was written here takes the place of the other version. */
        MINE,
        /** What was written here is dropped. */
        THEIRS,
        /** What was written here becomes a note of its own. */
        BOTH,
    }
    /** Ends the conflict of a note. Nothing is dropped unless the rest was saved. */
    suspend fun resolve(id: String, resolution: Resolution) {
        // Whatever was typed last belongs to it.
        save()
        if (id !in problems.value.conflicts) return
        var mine = library.state.note(id) ?: return
        draft(id)?.let { mine = mine.copy(title = it.title, content = it.content) }
        val record = file.call("note", jsonOf("id" to id))
        val theirs = note(record, null).withContent(Node.read(record["content"]!!))
        when (resolution) {
            Resolution.MINE -> {
                // Without the note that is stored, all of it is sent, now on top of the other version.
                stored.notes[id] = StoredNote(record.revision, null)
                changed(LibraryChange.OfNote(id))
                save()
                return
            }
            Resolution.BOTH -> {
                val content = mine.content ?: theirs.content!!
                val copy = mine.copy(id = newId(), title = "${mine.title} (conflict copy)".trim(), isTrashed = false).withContent(content)
                library.add(copy)
                save()
                if (copy.id !in library.storedNotes) return
            }
            Resolution.THEIRS -> Unit
        }
        file.call("clear_conflict", jsonOf("id" to id))
        stored.notes[id] = StoredNote(record.revision, theirs)
        library.adoptNote(id) { theirs }
        refused -= LibraryChange.OfNote(id)
        show(conflicts = problems.value.conflicts - id)
    }

    // Connecting to a server

    /** Verify the server and key before replacing a saved connection. This does not transfer notes. */
    suspend fun connect(server: String, apiKey: String) {
        val status = file.call("configure_sync", usesNetwork = true, input = {
            jsonOf("url" to server.trim(), "apiKey" to apiKey.trim())
        }, read = ::syncRecord)
        _sync.value = _sync.value.copy(problem = null, needsApiKey = false)
        showSync(status)
    }
    /** Counts again what waits for the next sync. */
    suspend fun refreshSync() {
        if (!sync.value.isConnected || sync.value.isRunning) return
        val status = syncRecord(file.call("sync_status"))
        if (!sync.value.isRunning) showSync(status)
    }
    private fun showSync(status: SyncState) {
        val now = _sync.value
        _sync.value = status.copy(
            isRunning = now.isRunning, problem = now.problem, needsApiKey = now.needsApiKey,
            minutes = stored.appearance["autoSyncMinutes"].long?.toInt() ?: 0,
        )
    }

    // Syncing by itself

    /** Kept with the settings of the current app, under the name it has there. 0 is only by hand. */
    fun setAutomaticSync(minutes: Int) {
        val settings = stored.appearance as? JsonObject ?: firstAppearance
        stored.appearance = settings.with("autoSyncMinutes" to minutes)
        _sync.value = _sync.value.copy(minutes = minutes)
        changed(LibraryChange.Notebooks)
    }
    /**
     * Syncs now and then for as long as the app is in use, beginning at once when the last sync is long ago. Waits
     * for a pause in what the user does, so that nothing changes in front of them while they work.
     */
    fun startAutomaticSync(minute: Duration = 1.minutes, pause: Duration = 30.seconds) {
        automaticSync?.cancel()
        automaticSync = scope.launch {
            var last = sync.value.lastSync?.let { TimeSource.Monotonic.markNow() - (System.currentTimeMillis() - it.toEpochMilli()).coerceAtLeast(0).milliseconds }
            sync.collectLatest { state ->
                if (state.isRunning) last = TimeSource.Monotonic.markNow()
                if (!state.isConnected || state.isRunning || state.needsApiKey || state.minutes <= 0) return@collectLatest
                last?.let { delay(minute * state.minutes - it.elapsedNow()) }
                while (lastChange.elapsedNow() < pause) delay(pause - lastChange.elapsedNow())
                last = TimeSource.Monotonic.markNow()
                // Goes on when the app is left in the middle of it.
                scope.launch { syncNow() }
            }
        }
    }
    fun stopAutomaticSync() {
        automaticSync?.cancel()
        automaticSync = null
    }

    // Syncing

    /** Sends what changed here and takes in what changed elsewhere. Editing and saving go on meanwhile. */
    suspend fun syncNow() {
        if (!sync.value.isConnected || sync.value.isRunning) return
        _sync.value = _sync.value.copy(isRunning = true, problem = null)
        try {
            if (!save()) throw StorageError(unsaved)
            val transferred = file.call("transfer_changes", usesNetwork = true) { it }
            takeChanges(transferred)
            _sync.value = _sync.value.copy(needsApiKey = false)
        } catch (stopped: CancellationException) {
            throw stopped
        } catch (error: Exception) {
            _sync.value = _sync.value.copy(
                problem = error.message ?: error.toString(),
                needsApiKey = _sync.value.needsApiKey || (error is StorageError && error.code == "signedOut"),
            )
            // What waits now. The reason above matters more than failing to count it.
            try { showSync(syncRecord(file.call("sync_status"))) } catch (second: StorageError) { System.err.println("Sync status: $second") }
        } finally {
            _sync.value = _sync.value.copy(isRunning = false)
        }
    }
    private val unsaved: String get() =
        if (problems.value.conflicts.isEmpty()) "Some changes on this phone could not be saved, so they can’t be synced yet."
        else "A note has two versions. Choose which one to keep, then sync again."

    /** Runs between two saves, so that no save is based on what the sync replaces. */
    private suspend fun takeChanges(transferred: JsonElement) {
        var result: Result<Unit>? = null
        fun add(): Unit = queue.add(Key.Synced) {
            // What was changed here goes first. The library then knows it as a change of its own and leaves it
            // alone, and the server compares it with the next sync.
            if (queue.keys.isNotEmpty()) add() else {
                result = try { Result.success(apply(transferred)) } catch (stopped: CancellationException) { throw stopped } catch (error: Exception) { Result.failure(error) }
            }
        }
        add()
        while (result == null) {
            if (queue.flush() == null) continue
            queue.remove(Key.Synced)
            throw StorageError(unsaved)
        }
        result.getOrThrow()
    }
    private suspend fun apply(transferred: JsonElement) {
        if (!problems.value.isEmpty) throw StorageError(unsaved)
        val status = syncRecord(file.call("apply_changes", transferred))
        takeStored()
        showSync(status)
    }
    /** Shows what the file holds after it was changed by more than a save. */
    private suspend fun takeStored() {
        val read = read(file, library.state.tasks.mapNotNull { task -> task.dayOrder?.let { task.id to it } }.toMap())
        val new = read.contents
        // The contents that are in use here and may have changed. More can be opened while these are read.
        val contents = HashMap<String, Node?>()
        while (true) {
            val (id, old) = stored.notes.entries.firstOrNull { (id, old) -> id !in contents && id in new.notes && old.note?.content != null } ?: break
            val shown = old.note!!.content!!
            // An unchanged note stays the same one, so an open editor keeps its place.
            contents[id] = if (old.revision == new.notes[id]!!.revision) shown else try {
                file.content(id).takeIf { it != shown } ?: shown
            } catch (error: DocumentError) {
                // A newer version of the app wrote something in it. It stays closed, and the rest still arrives.
                System.err.println("A synced note could not be read: $error")
                null
            }
        }
        // From here on nothing waits, so nothing can change in between.
        for ((id, content) in contents) if (content != null) new.notes[id]!!.let { new.notes[id] = StoredNote(it.revision, it.note!!.withContent(content)) }
        val loaded = read.state.copy(notes = read.state.notes.map { note -> if (note.id in contents) new.notes[note.id]!!.note!! else note })
        val copies = ArrayList<String>()
        val merged = merge(new, loaded, copies)
        stored = new
        _filters.value = readFilters(new.appearance["taskFilters"])
        library.load(merged, new.notes.keys.toSet())
        for (id in copies) changed(LibraryChange.OfNote(id))
        onSynced()
    }

    /** Keeps what was changed in the moment the sync took to apply. It is saved next, over the synced records. */
    private fun merge(new: Contents, loaded: LibraryState, copies: MutableList<String>): LibraryState {
        val mine = library.state
        val waiting = queue.keys
        var notebooks = loaded.notebooks
        if (Key.Notebooks in waiting) {
            val changed = mine.notebooks.filter { book -> stored.notebooks[book.id]?.let(::notebook) != book }.map { it.id }
            val deleted = stored.notebooks.keys.filter { mine.notebook(it) == null }
            notebooks = notebooks.keeping((changed + deleted).toSet(), mine.notebooks) { it.id }
            new.appearance = stored.appearance
        }
        val checkIns = loaded.checkIns.toMutableMap()
        for (key in changedCheckIns) checkIns[key.habit] = checkIns[key.habit].orEmpty() + (key.day to mine.checkIn(key.habit, key.day))

        val notes = loaded.notes.associateByTo(LinkedHashMap()) { it.id }
        for (note in mine.notes) {
            if (note.id in stored.notes && Key.OfNote(note.id) !in waiting) continue
            val draft = draft(note.id)
            val written = if (draft == null) note else note.copy(title = draft.title).withContent(draft.content)
            val before = stored.notes[note.id]?.note
            val theirs = notes[note.id]
            if (theirs == null) {
                // New here, or deleted elsewhere while it was being written in.
                if (before == null || written.content != null) notes[note.id] = written
                continue
            }
            val content = written.content
            if (content != null && theirs.content != before?.content && content != before?.content) {
                // Both wrote in it. As on the server, theirs stays and mine becomes a copy.
                val copy = written.copy(id = newId(), title = "${written.title} (conflict copy)".trim(), isPinned = false, isQuickAccess = false)
                notes[copy.id] = copy
                copies += copy.id
            } else {
                notes[note.id] = if (content == before?.content && theirs.content != null) written.withContent(theirs.content!!) else written
            }
        }
        return loaded.copy(
            notebooks = notebooks, notes = notes.values.toList(), checkIns = checkIns,
            projects = loaded.projects.keeping(changedProjects, mine.projects) { it.id }, tasks = loaded.tasks.keeping(changedTasks, mine.tasks) { it.id },
            habits = loaded.habits.keeping(changedHabits, mine.habits) { it.id },
        )
    }
    /** This list with [ids] the way they are in [mine], or without them where they were deleted. */
    private fun <Item> List<Item>.keeping(ids: Set<String>, mine: List<Item>, id: (Item) -> String): List<Item> {
        if (ids.isEmpty()) return this
        val kept = mine.filter { id(it) in ids }.associateBy(id)
        val own = map(id).toSet()
        return mapNotNull { if (id(it) in ids) kept[id(it)] else it } + kept.filterKeys { it !in own }.values
    }
}

/** This note with what a kept draft says. */
private fun Note.with(draft: JsonElement): Note {
    val changed = copy(
        title = draft.text("title"), notebookIds = draft["notebookIds"].strings, isPinned = draft["pinned"].bool,
        isQuickAccess = draft["quickAccess"].bool, isTrashed = draft["trashed"].bool,
        status = note(draft, null).status,
    )
    return draft["content"]?.let { changed.withContent(Node.read(it)) } ?: changed
}
