package local.stash.app

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.Schema
import local.stash.model.Note

/** A note that is being read or written, with its undo history. */
class OpenNote(note: Note, val isNew: Boolean, private val typed: () -> Unit) {
    val id = note.id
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
