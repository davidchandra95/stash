package local.stash.app

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import local.stash.document.EditorQuery
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.Schema
import local.stash.document.Selection
import local.stash.document.clearQuery
import local.stash.document.editorQuery
import local.stash.document.insertNoteLink
import local.stash.document.insertTaskLink
import local.stash.model.Note
import local.stash.model.TaskItem

/** A note that is being read or written, with its undo history. */
class OpenNote(note: Note, val isNew: Boolean, private val typed: () -> Unit) {
    val id = note.id
    var scrollY = 0
    internal val reading get() = Reading(id, scrollY)
    private val oldTitle = note.title
    private val oldContent = note.content!!
    val editor = NoteEditor(oldContent)
    /** Opening can already add to an old note, such as a last empty line. That alone is no reason to save it. */
    private val firstDoc = editor.state.doc
    private var lastDoc = firstDoc

    var title by mutableStateOf(note.title)
        private set
    /** Goes up with each change of the text or the selection. */
    var version by mutableIntStateOf(0)
        private set

    val content: Node get() = editor.state.doc.let { if (it === firstDoc) oldContent else it }
    val isChanged: Boolean get() = title != oldTitle || lastDoc !== firstDoc
    val isBlank: Boolean get() = title.isEmpty() && content == Schema.notes.emptyDocument

    // Keep the original selection across keyboard dismissal and rotation without editing the note.
    private var linkSelection by mutableStateOf<Selection?>(null)
    internal val choosingNoteLink get() = linkSelection != null

    internal fun beginNoteLink(command: EditorQuery? = null): Boolean {
        val state = editor.state
        val at = state.selection
        if (at.kind != Selection.Kind.TEXT || at.start.start() != at.end.start() ||
            !at.start.parent.isTextblock || at.start.parent.type.code) return false
        if (command != null && command != state.editorQuery) return false
        linkSelection = if (command == null) at else Selection.text(state.doc, command.from, command.to)
        return true
    }

    internal fun finishNoteLink(note: Note?): Boolean {
        val at = linkSelection ?: return false
        linkSelection = null
        if (note == null) return true
        if (note.id == id || note.isTrashed || at.start.node(0) !== editor.state.doc) return false
        editor.closeUndoGroup()
        val inserted = editor.perform { insertNoteLink(note.id, note.displayTitle, at.from, at.to, separateWords = true) }
        editor.closeUndoGroup()
        return inserted
    }

    fun insertTask(task: TaskItem, query: EditorQuery? = null): Boolean {
        if (query != null && query != editor.state.editorQuery) return false
        editor.closeUndoGroup()
        val inserted = editor.perform {
            if (query != null) clearQuery(query)
            insertTaskLink(task.id, task.title)
        }
        editor.closeUndoGroup()
        return inserted
    }

    fun rename(title: String) {
        if (title == this.title) return
        this.title = title
        typed()
    }
    fun updated() {
        version++
        if (editor.state.doc === lastDoc) return
        lastDoc = editor.state.doc
        typed()
    }
}
