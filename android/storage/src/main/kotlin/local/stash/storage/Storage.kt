package local.stash.storage

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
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
        data object Projects : Key
        data object Habits : Key
        data object DayOrder : Key
    }
    private data class CheckInKey(val habit: String, val day: LocalDate)
    /** What the library file holds of a note. */
    private class StoredNote(val revision: Long, val note: Note?)
    /** What the library file holds, to build on it and to send only what changed. */
    private class Contents(
        val notes: MutableMap<String, StoredNote>, val notebooks: MutableMap<String, JsonObject>,
        var preferences: Long, val appearance: JsonElement,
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

    private val _shown = MutableStateFlow(library.state)
    /** Everything the app shows. */
    val shown: StateFlow<LibraryState> = _shown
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
                return Storage(file, library, read.contents, scope, read.conflicts)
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
        private suspend fun read(file: LibraryFile): Read {
            val main = file.call("library")
            val projects = file.call("projects")
            val habits = file.call("habits")
            val lists = file.call("checklists")
            val activity = file.call("activity")
            val places = dayOrder(file)
            return withContext(Dispatchers.Default) { read(main, projects, habits, lists, activity, places) }
        }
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
                activity.list.associate { LocalDate.parse(it.text("date")) to it["notes"].long!!.toInt() },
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
        if (library.state.note(id)?.content != null) return
        val content = file.content(id)
        if (library.state.note(id)?.content != null) return
        library.adoptNote(id) { it.withContent(content) }
        val old = stored.notes[id] ?: return
        stored.notes[id] = StoredNote(old.revision, old.note?.withContent(content))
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
        save()
        withContext(Dispatchers.IO) { file.close() }
    }

    private fun changed(change: LibraryChange) {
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
