package local.stash.app

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import local.stash.storage.PdfFile
import local.stash.document.appendQuote
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import local.stash.document.linkAddress
import local.stash.document.taskInLink
import local.stash.editor.NoteLink
import local.stash.model.LibraryState
import local.stash.model.NoteStatus
import local.stash.model.Note
import local.stash.model.NoteFilter
import local.stash.model.NoteScope
import local.stash.model.NoteSort
import local.stash.model.Priority
import local.stash.model.TaskDraft
import local.stash.model.TaskItem
import local.stash.model.TaskStage
import local.stash.storage.Storage

internal const val UNDO_MILLIS = 6000L

/** Where the user is, and what they can do from any page. It outlives the activity, so turning the phone keeps an open note. */
class AppState(val storage: Storage, private val scope: CoroutineScope, private val saved: SharedPreferences, context: Context) {
    class Toast(val message: String, val undo: (() -> Unit)?)

    val library get() = storage.library
    internal val tabs = TabHistory()
    val tab get() = tabs.selected
    var isSearching: Boolean
        get() = tabs.current.search
        set(value) { tabs.current.search = value }
    internal var projectId: String?
        get() = tabs.current.project
        set(value) { tabs.current.project = value }
    var settings by mutableStateOf<SettingsPage?>(null)
    var note by mutableStateOf<OpenNote?>(null)
        private set
    var toast by mutableStateOf<Toast?>(null)

    internal val selectedTaskList = mutableStateOf(PhoneList.TODAY.name)
    internal var defaultNotebook by mutableStateOf(saved.getString("defaultNotebook", null))
        private set
    internal var defaultStatus by mutableStateOf(NoteStatus.entries.find { it.id == saved.getString("defaultStatus", null) } ?: NoteStatus.ACTIVE)
        private set
    internal fun chooseNotebook(id: String?) {
        defaultNotebook = id
        saved.edit().putString("defaultNotebook", id).apply()
    }
    internal fun chooseStatus(status: NoteStatus) {
        defaultStatus = status
        saved.edit().putString("defaultStatus", status.id).apply()
    }
    internal var writing by mutableStateOf(Writing.read(saved))
        private set
    internal fun writeWith(value: Writing) {
        writing = value
        value.save(saved)
        note?.editor?.markdownShortcuts = value.markdown
    }

    var smartInput by mutableStateOf(saved.getBoolean("smartInput", true))
        private set
    var taskPriority by mutableStateOf(Priority.entries.firstOrNull { it.name == saved.getString("taskPriority", null) } ?: Priority.NONE)
        private set

    fun recognizeDates(enabled: Boolean) {
        smartInput = enabled
        saved.edit().putBoolean("smartInput", enabled).apply()
    }
    fun defaultPriority(level: Priority) {
        taskPriority = level
        saved.edit().putString("taskPriority", level.name).apply()
    }

    internal var taskLength by mutableStateOf(saved.getInt("taskLength", 60))
        private set
    internal var sundayFirst by mutableStateOf(saved.getBoolean("sundayFirst", false))
        private set
    internal fun defaultLength(minutes: Int) {
        taskLength = minutes
        saved.edit().putInt("taskLength", minutes).apply()
    }
    internal fun startWeekOnSunday(value: Boolean) {
        sundayFirst = value
        saved.edit().putBoolean("sundayFirst", value).apply()
    }

    internal var calendarMode by mutableStateOf(CalendarMode.entries.firstOrNull {
        it.name == saved.getString("calendarMode", null)
    } ?: CalendarMode.MONTH)
        private set
    internal fun showCalendar(mode: CalendarMode) {
        calendarMode = mode
        saved.edit().putString("calendarMode", mode.name).apply()
    }

    internal val habits = HabitNavigation(saved)
    internal val reminders = ReminderCenter(context, storage, habits, scope)
    internal val projects = ProjectNavigation(saved)

    internal var quickTask by mutableStateOf<QuickTask?>(null)
    internal fun startTask(
        dueToday: Boolean = false, from: OpenNote? = null, projectId: String? = null, notebookId: String? = defaultNotebook,
    ) {
        val today = LocalDate.now()
        val state = library.state
        val book = when {
            projectId != null -> null
            from != null -> state.note(from.id)?.notebookIds?.firstNotNullOfOrNull(state::taskDestinationNotebook)
            else -> state.taskDestinationNotebook(notebookId)
        }
        quickTask = QuickTask(today, today.takeIf { dueToday }, from, smartInput, taskPriority).also {
            it.destination(projectId, book?.id)
        }
    }
    internal var taskId by mutableStateOf<String?>(null)

    internal fun addTask(draft: TaskDraft, from: OpenNote? = null, reminders: List<Int>? = null, query: local.stash.document.EditorQuery? = null): Boolean {
        if (draft.isEmpty) return false
        val task = draft.toNewTask(Instant.now()).copy(schedule = draft.schedule.withLengthIfMissing(taskLength), reminders = reminders)
        if (task.projectId != null && library.state.project(task.projectId) == null) return false
        if (task.notebookId != null && library.state.taskDestinationNotebook(task.notebookId) == null) return false
        if (from != null && !from.insertTask(task, query)) return false
        library.add(task)
        val added = library.state.task(task.id)
        val date = draft.whenLabel?.let {
            if (it.substringBefore(',') in listOf("Today", "Tomorrow", "Yesterday")) it.replaceFirstChar(Char::lowercase) else it
        }
        val message = if (date != null) "Added for $date" else "Added to ${library.state.taskDestination(task)}"
        if (from == null) say(message) {
            if (library.state.task(task.id) == added) library.deleteTask(task.id)
        } else say(message)
        return true
    }

    internal fun setTaskStage(task: TaskItem, stage: TaskStage) {
        val before = library.state.task(task.id) ?: return
        if (before.stage == stage) return
        if (stage == TaskStage.DONE) return completeTask(before, LocalDate.now())
        library.updateTask(task.id) { it.at(stage, Instant.now()) }
        if (before.isCancelled || stage == TaskStage.CANCELLED) {
            say("Moved to ${stage.label}") {
                library.updateTask(task.id) {
                    if (it.stage != stage) it else it.copy(completed = before.completed,
                        isStarted = before.isStarted, isCancelled = before.isCancelled)
                }
            }
        }
    }

    internal fun toggleTask(task: TaskItem, today: LocalDate) {
        if (task.isCancelled) return setTaskStage(task, TaskStage.TO_DO)
        if (task.isDone) library.updateTask(task.id) { it.copy(completed = null) }
        else completeTask(task, today)
    }

    private fun completeTask(task: TaskItem, today: LocalDate) {
        val copy = library.complete(task.id, today, Instant.now())
        val after = library.state.task(task.id)
        say(if (copy == null) "Completed" else "Done. It repeats.") {
            if (library.state.task(task.id) == after && (copy == null || library.state.task(copy.id) == copy)) {
                if (copy != null) library.deleteTask(copy.id)
                library.restore(task)
            }
        }
    }

    internal fun deleteTask(id: String) {
        val removed = library.deleteTask(id) ?: return
        if (taskId == id) taskId = null
        say("Task deleted") {
            if (library.state.task(id) == null) library.add(removed)
        }
    }

    // The Notes page
    var pdfList: Boolean
        get() = tabs.current.pdfs
        set(value) { tabs.current.pdfs = value }
    var reader by mutableStateOf<PdfFile?>(null)
    private var returnPdf: PdfFile? = null

    fun saveReading(book: PdfFile) {
        if (reader?.id != book.id) return
        reader = book
        if (returnPdf?.id == book.id) returnPdf = book
        scope.launch {
            try { storage.pdfs.save(book) }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { say("Couldn’t save the PDF reading position.") }
        }
    }

    suspend fun companion(book: PdfFile, quote: String?, sourcePage: Int = book.page) {
        val id = storage.companionNote(book)
        storage.load(id)
        if (reader?.id != book.id) return
        val target = library.state.readableNote(id) ?: return say("Restore the PDF note from Trash first.")
        if (note == null) returnPdf = book
        if (note?.id != id) {
            val path = trail + listOfNotNull(note?.reading)
            show(target, scrollY = 0)
            trail = path
        }
        reader = null
        rememberNote()
        if (!quote.isNullOrBlank()) {
            val open = note ?: return
            val href = "upnote2://pdf/v1/${book.id}?fingerprint=${book.fingerprint}&page=$sourcePage"
            open.editor.closeUndoGroup()
            open.editor.perform { appendQuote(quote, "Page $sourcePage", href) }
            open.editor.closeUndoGroup()
            open.updated()
            open.scrollY = Int.MAX_VALUE
            say("Quote added")
        }
    }

    private fun followPdf(address: Uri, from: String) {
        scope.launch {
            try {
                val fingerprint = address.getQueryParameter("fingerprint")
                val pdf = storage.pdfs.list().find {
                    it.available && (if (fingerprint != null) it.fingerprint == fingerprint else it.id == address.lastPathSegment)
                }
                if (note?.id != from) return@launch
                if (pdf == null) return@launch say("Import this PDF on this device first.")
                val page = address.getQueryParameter("page")?.toIntOrNull()?.takeIf { it > 0 }
                reader = if (page == null) pdf else pdf.copy(page = page, x = 0f, y = 0f)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { say("Couldn’t open this PDF.") }
        }
    }

    var place by mutableStateOf<NoteScope>(NoteScope.All)
    var filter by mutableStateOf(NoteFilter())
    private var shownSort by mutableStateOf(NoteSort.entries.firstOrNull { it.name == saved.getString("sort", null) } ?: NoteSort.PINNED)
    var sort: NoteSort
        get() = shownSort
        set(value) {
            shownSort = value
            saved.edit().putString("sort", value.name).apply()
        }
    private var shownCovers by mutableStateOf(saved.getBoolean("covers", true))
    var hasCovers: Boolean
        get() = shownCovers
        set(value) {
            shownCovers = value
            saved.edit().putBoolean("covers", value).apply()
        }

    init {
        storage.draft = { id -> note?.takeIf { it.id == id && it.isChanged }?.let { Storage.Draft(it.title, it.content) } }
        storage.onSynced = { takeSyncedChanges(); reminders.refresh() }
    }

    fun say(message: String, undo: (() -> Unit)? = null) {
        toast = Toast(message, undo)
    }

    // Opening and leaving a note

    /** The notes that links were followed from, which Back returns to. */
    private var trail = emptyList<Reading>()
    internal val noteDepth get() = trail.size

    /** Save the position when the activity pauses, without writing preferences on every scroll. */
    fun rememberNote() {
        val session = note?.let { NoteSession(tab, place, isSearching, trail + it.reading, projectId) }
        saved.edit().putString("noteSession", session?.encode()).apply()
    }

    /** Finish before showing the first page or starting sync, so Home never flashes over a note. */
    suspend fun restoreNote() {
        val raw = saved.all["noteSession"] as? String ?: return
        val session = NoteSession.read(raw, library.state)
        if (session != null) {
            val last = session.path.last()
            try {
                storage.load(last.id)
                val restored = library.state.note(last.id)
                if (restored?.content != null && !restored.isBlank) {
                    show(restored, scrollY = last.scrollY)
                    tabs.select(session.tab, root = true)
                    place = session.place
                    isSearching = session.searching
                    projectId = session.projectId
                    trail = session.path.dropLast(1)
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                say("The last note could not be reopened. ${error.message.orEmpty()}")
            }
        }
        // Drop stale entries so a missing or unsupported note cannot block future launches.
        rememberNote()
    }

    // Projects opened from About belong to that particular visit to a note.
    private var noteProjects by mutableStateOf(emptyMap<Int, String>())
    internal val linkedProject get() = note?.let { noteProjects[trail.size] }
    internal fun openLinkedProject(id: String) {
        if (note != null) noteProjects = noteProjects + (trail.size to id)
    }
    internal fun closeProject(id: String) {
        noteProjects = noteProjects.filterValues { it != id }
        tabs.closeProject(id)
        parked.entries.removeAll { it.value.projects[it.value.path.lastIndex] == id }
    }

    // When a task opens a mentioning note, Back goes through the task on the way out.
    private var returnTasks = emptyMap<Int, String>()
    fun open(id: String) {
        val task = taskId
        if (task == null && linkedProject != null) {
            if (note?.id == id) goBack()
            else open(Reading(id), trail + listOfNotNull(note?.reading))
        } else if (task == null) {
            returnTasks = emptyMap()
            open(Reading(id), emptyList())
        } else if (note?.id == id) {
            taskId = null
        } else {
            val path = trail + listOfNotNull(note?.reading)
            open(Reading(id), path) {
                returnTasks = returnTasks + (path.size to task)
                taskId = null
            }
        }
    }
    private fun open(reading: Reading, trail: List<Reading>, arrived: () -> Unit = {}) {
        val id = reading.id
        if (library.state.note(id)?.isLinked == true) return say("Notes in linked folders can’t be opened on this phone yet.")
        scope.launch {
            try {
                storage.load(id)
                val target = library.state.readableNote(id) ?: return@launch
                val projectsOnPath = noteProjects.filterKeys { it <= trail.size }
                show(target, scrollY = reading.scrollY)
                noteProjects = projectsOnPath
                this@AppState.trail = trail
                arrived()
                rememberNote()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                say("This note could not be opened. ${error.message ?: error}")
            }
        }
    }
    private fun show(note: Note, isNew: Boolean = false, scrollY: Int = this.note?.scrollY ?: 0) {
        if (this.note?.id != note.id) leaveNote()
        this.note = OpenNote(note, isNew) { storage.typed(note.id) }.also { open ->
            open.scrollY = scrollY
            open.editor.markdownShortcuts = writing.markdown
            val key = "headingFolds:${note.id}"
            open.editor.folds.restore(open.editor.state.doc, saved.getStringSet(key, null).orEmpty()) { folded ->
                saved.edit().putStringSet(key, folded.takeIf { it.isNotEmpty() }).apply()
            }
        }
    }
    fun newNote(title: String = "") {
        leaveNote()
        val current = (place as? NoteScope.InNotebook)?.id.takeIf { tab == Tab.Notes }
        show(createNote(title, current), isNew = true)
        // Only the ID. An untouched draft has no record in the library to reopen.
        rememberNote()
    }
    private fun createNote(title: String, notebookId: String?): Note {
        val book = library.state.notebook(notebookId ?: defaultNotebook)
        return library.addNote(title, book?.id, Instant.now(), defaultStatus.takeUnless { it == NoteStatus.ACTIVE })
    }

    private fun clearNote() {
        note = null
        noteProjects = emptyMap()
        trail = emptyList()
        rememberNote()
    }
    /** Puts what was typed into the lists, and saves it. */
    fun leaveNote() {
        val open = note ?: return
        if (open.isChanged) {
            library.updateNote(open.id) { it.copy(title = open.title, updated = Instant.now()).withContent(open.content) }
        }
        clearNote()
        val left = library.state.note(open.id)
        if (left != null && left.title.isEmpty() && left.text.isEmpty() && open.isBlank) library.discardNote(open.id)
        scope.launch { storage.save() }
    }
    /** Opens what a link in a note leads to. */
    fun follow(link: NoteLink, from: String, context: Context) {
        when (link) {
            is NoteLink.Note -> {
                val current = note?.takeIf { it.id == from } ?: return
                val linked = library.state.note(link.id)
                when {
                    linked == null -> say("That note was deleted")
                    linked.isTrashed -> say("“${linked.displayTitle}” is in the Trash")
                    linked.id != from -> open(Reading(linked.id), trail + current.reading)
                }
            }
            is NoteLink.Task -> if (library.state.task(link.id) == null) say("That task was deleted") else taskId = link.id
            is NoteLink.Address -> {
                if (link.href.startsWith("upnote2://pdf/v1/")) return followPdf(Uri.parse(link.href), from)
                taskInLink(link.href)?.let { return follow(NoteLink.Task(it), from, context) }
                val address = linkAddress(link.href) ?: return say("This link can’t be opened: ${link.href}")
                try {
                    context.startActivity(Intent(if (address.startsWith("mailto:")) Intent.ACTION_SENDTO else Intent.ACTION_VIEW, Uri.parse(address)))
                } catch (_: ActivityNotFoundException) {
                    say("No app on this phone opens $address")
                }
            }
        }
    }
    /** Makes a note that another one links to, in the same notebook. */
    fun addLinkedNote(title: String, from: String): String {
        val note = createNote(title, library.state.note(from)?.notebookIds?.firstOrNull())
        say("Created “$title”")
        return note.id
    }
    suspend fun resolve(id: String, resolution: Storage.Resolution) {
        storage.resolve(id, resolution)
        val open = note
        // The open note still shows what was typed, which is no longer what the library has.
        if (open?.id == id && resolution != Storage.Resolution.MINE && id !in storage.problems.value.conflicts) {
            library.state.note(id)?.let { show(it) }
        }
    }

    // Syncing

    fun sync() {
        scope.launch {
            storage.syncNow()
            val sync = storage.sync.value
            when {
                sync.isRunning -> Unit
                sync.problem != null -> say(sync.problem!!)
                sync.warnings.isNotEmpty() -> say("Synced. Something needs a look on the Sync page.")
                else -> say("Everything is up to date")
            }
        }
    }
    /** The library was changed by other devices. Whatever is open follows. */
    private fun takeSyncedChanges() {
        val state = library.state
        (place as? NoteScope.InNotebook)?.let { if (state.notebook(it.id) == null) place = NoteScope.All }
        val open = note ?: return
        val new = state.note(open.id)
        val name = "“${open.title.ifEmpty { "Untitled" }.let { if (it.length > 40) it.take(38) + "…" else it }}”"
        when {
            new == null || new.isTrashed -> {
                clearNote()
                say("$name was deleted on another device")
            }
            new.content == null -> {
                clearNote()
                say("$name was changed on another device in a way that this version can’t show")
            }
            new.title != open.title || new.content != open.content -> show(new)
        }
    }

    // What can be done with a note

    fun change(id: String, message: String?, edit: (Note) -> Note) {
        library.updateNote(id, edit)
        if (message != null) say(message)
    }
    fun move(id: String, notebook: String?) {
        val old = library.state.note(id)?.notebookIds ?: return
        library.updateNote(id) { it.copy(notebookIds = listOfNotNull(notebook)) }
        say("Moved to ${library.state.notebook(notebook)?.name ?: "no notebook"}") { library.updateNote(id) { it.copy(notebookIds = old) } }
    }
    fun duplicate(id: String) {
        scope.launch {
            try {
                storage.duplicate(id)
                say("Duplicated")
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                say("Could not duplicate this note. ${error.message.orEmpty()}")
            }
        }
    }

    // Hide it immediately, but keep the note and its versions intact until Undo expires.
    var deleting by mutableStateOf(emptySet<String>())
        private set

    fun deletePermanently(target: Note) {
        val id = target.id
        if (!target.isTrashed || target.isLinked || id in deleting) return
        deleting += id
        var undone = false
        val message = Toast("Deleted permanently") {
            undone = true
            deleting -= id
        }
        toast = message
        scope.launch {
            delay(UNDO_MILLIS)
            if (undone) return@launch
            if (toast === message) toast = null
            try {
                storage.deleteTrashed(target)
                saved.edit().remove("headingFolds:$id").apply()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                say("Could not delete this note. ${error.message.orEmpty()}")
            } finally {
                deleting -= id
            }
        }
    }

    fun trash(id: String) {
        if (note?.id == id) leaveNote()
        library.updateNote(id) { it.copy(isTrashed = true) }
        say("Moved to Trash") { library.updateNote(id) { it.copy(isTrashed = false) } }
    }

    /** Goes one step back. False on the first page, where Android closes the app. */
    val canGoBack: Boolean get() = pdfList || reader != null || habits.openId != null || projectId != null || taskId != null || note != null || isSearching || settings != null || tab != Tab.Home
    fun goBack() {
        when {
            taskId != null -> taskId = null
            reader != null -> reader = null
            settings == SettingsPage.WRITING && note != null -> settings = null
            linkedProject != null -> noteProjects = noteProjects - trail.size
            note != null -> {
                val index = trail.indexOfLast { library.state.readableNote(it.id) != null }
                val returning = returnTasks[trail.size]
                fun arrived() {
                    returnTasks = returnTasks.filterKeys { it <= index }
                    taskId = returning?.takeIf { library.state.task(it) != null }
                }
                if (index >= 0) open(trail[index], trail.take(index), ::arrived) else {
                    leaveNote()
                    reader = returnPdf
                    returnPdf = null
                    arrived()
                }
            }
            habits.openId != null -> habits.openId = null
            projectId != null -> projectId = null
            isSearching -> isSearching = false
            settings != null -> settings = if (settings == SettingsPage.MAIN) null else SettingsPage.MAIN
            pdfList -> pdfList = false
            tab == Tab.Notes && place != NoteScope.All -> place = NoteScope.All
            else -> select(Tab.Home)
        }
    }

    // A project opened from About can sit above a chain of notes. Keep only the path
    // while away. Closing the editor saves its edits and avoids two live copies of a note.
    private data class ParkedNote(
        val path: List<Reading>, val projects: Map<Int, String>, val tasks: Map<Int, String>, val pdf: PdfFile?,
    )
    private val parked = mutableMapOf<Tab, ParkedNote>()

    fun select(new: Tab, root: Boolean = false) {
        habits.openId = null
        val linked = linkedProject != null
        if (linked) {
            if (new != tab) parked[tab] = ParkedNote(trail + note!!.reading, noteProjects, returnTasks, returnPdf)
            leaveNote()
            returnTasks = emptyMap()
            returnPdf = null
        }
        tabs.select(new, root || (linked && new == tab))
        val previous = parked.remove(new) ?: return
        if (root) return
        val last = previous.path.last()
        val original = library.state.readableNote(last.id) ?: return
        if (original.content == null) return
        show(original, scrollY = last.scrollY)
        trail = previous.path.dropLast(1)
        noteProjects = previous.projects
        returnTasks = previous.tasks
        returnPdf = previous.pdf
        rememberNote()
    }
}

/** The name of a notebook or list. */
fun LibraryState.title(place: NoteScope): String = when (place) {
    NoteScope.All -> "Notes"
    NoteScope.QuickAccess -> "Quick Access"
    NoteScope.Trash -> "Trash"
    is NoteScope.InNotebook -> notebook(place.id)?.name ?: "Notebook"
}
