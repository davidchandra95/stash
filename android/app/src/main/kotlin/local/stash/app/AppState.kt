package local.stash.app

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import local.stash.model.LibraryState
import local.stash.model.Note
import local.stash.model.NoteFilter
import local.stash.model.NoteScope
import local.stash.model.NoteSort
import local.stash.storage.Storage

/** Where the user is, and what they can do from any page. It outlives the activity, so turning the phone keeps an open note. */
class AppState(val storage: Storage, private val scope: CoroutineScope, private val saved: SharedPreferences) {
    class Toast(val message: String, val undo: (() -> Unit)?)

    val library get() = storage.library
    var tab by mutableStateOf(Tab.Home)
    var isSearching by mutableStateOf(false)
    var note by mutableStateOf<OpenNote?>(null)
        private set
    var toast by mutableStateOf<Toast?>(null)

    // The Notes page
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
    }

    fun say(message: String, undo: (() -> Unit)? = null) {
        toast = Toast(message, undo)
    }

    // Opening and leaving a note

    fun open(id: String) {
        if (library.state.note(id)?.isLinked == true) return say("Notes in linked folders can’t be opened on this phone yet.")
        scope.launch {
            try {
                storage.load(id)
                show(library.state.note(id) ?: return@launch)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                say("This note could not be opened. ${error.message ?: error}")
            }
        }
    }
    private fun show(note: Note, isNew: Boolean = false) {
        if (this.note?.id != note.id) leaveNote()
        this.note = OpenNote(note, isNew) { storage.typed(note.id) }
    }
    fun newNote(title: String = "") {
        leaveNote()
        show(library.addNote(title, (place as? NoteScope.InNotebook)?.id.takeIf { tab == Tab.Notes }, Instant.now()), isNew = true)
    }
    /** Puts what was typed into the lists, and saves it. */
    fun leaveNote() {
        val open = note ?: return
        if (open.isChanged) {
            library.updateNote(open.id) { it.copy(title = open.title, updated = Instant.now()).withContent(open.content) }
        }
        note = null
        val left = library.state.note(open.id)
        if (left != null && left.title.isEmpty() && left.text.isEmpty() && open.isBlank) library.discardNote(open.id)
        scope.launch { storage.save() }
    }
    suspend fun resolve(id: String, resolution: Storage.Resolution) {
        storage.resolve(id, resolution)
        val open = note
        // The open note still shows what was typed, which is no longer what the library has.
        if (open?.id == id && resolution != Storage.Resolution.MINE && id !in storage.problems.value.conflicts) {
            library.state.note(id)?.let { show(it) }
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
    fun trash(id: String) {
        if (note?.id == id) leaveNote()
        library.updateNote(id) { it.copy(isTrashed = true) }
        say("Moved to Trash") { library.updateNote(id) { it.copy(isTrashed = false) } }
    }

    /** Goes one step back. False on the first page, where Android closes the app. */
    val canGoBack: Boolean get() = note != null || isSearching || tab != Tab.Home || place != NoteScope.All
    fun goBack() {
        when {
            note != null -> leaveNote()
            isSearching -> isSearching = false
            tab == Tab.Notes && place != NoteScope.All -> place = NoteScope.All
            else -> tab = Tab.Home
        }
    }
    fun select(new: Tab) {
        if (new == tab && new == Tab.Notes) {
            place = NoteScope.All
            filter = NoteFilter()
        }
        tab = new
    }
}

/** The name of a notebook or list. */
fun LibraryState.title(place: NoteScope): String = when (place) {
    NoteScope.All -> "Notes"
    NoteScope.QuickAccess -> "Quick Access"
    NoteScope.Trash -> "Trash"
    is NoteScope.InNotebook -> notebook(place.id)?.name ?: "Notebook"
}
