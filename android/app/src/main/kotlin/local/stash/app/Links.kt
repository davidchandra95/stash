package local.stash.app

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import local.stash.document.linkToNote
import local.stash.document.linkToTask
import local.stash.document.Selection
import local.stash.editor.NoteLink
import local.stash.editor.string
import local.stash.document.LinkQuery
import local.stash.document.LinkTarget
import local.stash.document.linkAddress
import local.stash.model.LibraryState
import local.stash.model.Note

/** The notes with these letters in their title: those that start with them first, then the last edited. */
fun LibraryState.linkOptions(typed: String, from: String): List<Note> {
    val text = typed.trim()
    return notes.filter { !it.isTrashed && it.id != from && it.title.contains(text, ignoreCase = true) }
        .sortedWith(compareByDescending<Note> { it.title.startsWith(text, ignoreCase = true) }.thenByDescending { it.updated })
        .take(20)
}

/** The menu lists all other notes. Typing [[ still narrows the list above the keyboard. */
@Composable
internal fun NoteLinkPicker(state: LibraryState, from: String, close: () -> Unit, choose: (Note) -> Unit) {
    val choices = remember(state.notes, from) { state.recentNotes.filter { it.id != from } }
    TaskSheet("Link to a note", close, form = true, scrollBody = false) {
        NoteChoices(state, choices, Modifier.fillMaxWidth(), choose)
    }
}

@Composable
internal fun NoteChoices(state: LibraryState, choices: List<Note>, modifier: Modifier, choose: (Note) -> Unit) {
    val colors = LocalStashColors.current
    if (choices.isEmpty()) {
        BasicText("No notes available.", Modifier.padding(vertical = 12.dp), StashType.message.copy(color = colors.secondary))
        return
    }
    LazyColumn(modifier) {
        items(choices, key = { it.id }) { note ->
            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { choose(note) }.heightIn(min = StashSize.resultRow),
                Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
                val book = state.notebook(note.notebookIds.firstOrNull())
                Thumb(book?.tint, note.id, StashSize.resultThumb)
                Column(Modifier.weight(1f).padding(vertical = 6.dp)) {
                    BasicText(note.displayTitle, style = StashType.resultTitle.copy(color = colors.ink),
                        maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (book != null) BasicText(book.name, style = StashType.supporting.copy(color = colors.secondary),
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Line()
        }
    }
}

/** The notes offered while `[[` and a part of a title are typed. */
@Composable
fun LinkOptions(app: AppState, state: LibraryState, open: OpenNote, query: LinkQuery, onChoose: (id: String, title: String) -> Unit) {
    val colors = LocalStashColors.current
    val options = remember(state.notes, query.text) { state.linkOptions(query.text, open.id) }
    val title = query.text.trim()
    val shape = StashShape.menu
    Column(
        Modifier.padding(horizontal = 8.dp).fillMaxWidth().clip(shape).background(colors.raised).border(1.dp, colors.line, shape)
            .heightIn(max = 196.dp).verticalScroll(rememberScrollState()).padding(StashSize.menuInset),
    ) {
        for (note in options) Option({ onChoose(note.id, note.displayTitle) }) {
            val notebook = state.notebook(note.notebookIds.firstOrNull())
            Thumb(notebook?.tint, note.id, StashSize.menuThumb)
            BasicText(note.displayTitle, Modifier.weight(1f), StashType.menuLabel(false).copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (notebook != null) BasicText(notebook.name, Modifier.widthIn(max = 108.dp),
                StashType.supporting.copy(color = colors.secondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (title.isNotEmpty() && options.none { it.title.trim().equals(title, ignoreCase = true) }) {
            Option({ onChoose(app.addLinkedNote(title, open.id), title) }) {
                Icon(R.drawable.ic_plus, StashSize.menuIcon, modifier = Modifier.padding(horizontal = 2.dp))
                BasicText("Create “$title”", Modifier.weight(1f), StashType.menuLabel(false).copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        } else if (options.isEmpty()) {
            BasicText("No other notes yet.", Modifier.padding(12.dp), StashType.message.copy(color = colors.secondary))
        }
    }
}
@Composable
internal fun Option(onClick: () -> Unit, content: @Composable RowScope.() -> Unit) {
    // The caret stays in the note.
    MenuRow(onClick, Modifier.focusProperties { canFocus = false }, content = content)
}

/** Adds a link, or changes the one that the caret is in. */
@Composable
fun LinkForm(target: LinkTarget, onOpen: (String) -> Unit, onSave: (text: String, href: String) -> Unit, onRemove: () -> Unit, onClose: () -> Unit) {
    val colors = LocalStashColors.current
    var text by remember { mutableStateOf(target.text) }
    // An address that was selected only needs to be confirmed.
    var address by remember { mutableStateOf(target.href ?: linkAddress(target.text).orEmpty()) }
    var isWrong by remember { mutableStateOf(false) }
    fun save() {
        val href = if (address == target.href) address else linkAddress(address)
        if (href == null) isWrong = true else onSave(text, href)
    }
    Dialog(onClose) {
        Column(
            Modifier.widthIn(max = 420.dp).fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(colors.raised).padding(20.dp), Arrangement.spacedBy(16.dp),
        ) {
            BasicText(if (target.href == null) "Add link" else "Link", Modifier.semantics { heading() }, StashType.section.copy(color = colors.ink))
            val box = Modifier.fieldSurface(colors)
            if (target.isText) Field(text, "Text", box, ImeAction.Next) { text = it }
            Field(address, "https://example.com", box, onDone = ::save, type = KeyboardType.Uri) {
                address = it
                isWrong = false
            }
            if (isWrong) BasicText(
                "Use a web or mail address.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, StashType.message.copy(color = colors.danger),
            )
            FlowRow(Modifier.align(Alignment.End), Arrangement.spacedBy(8.dp, Alignment.End), Arrangement.spacedBy(8.dp)) {
                if (target.href != null) {
                    NoticeButton("Remove", onClick = onRemove)
                    NoticeButton("Open") { onOpen(target.href!!) }
                } else {
                    NoticeButton("Cancel", onClick = onClose)
                }
                NoticeButton(if (target.href == null) "Add" else "Save", enabled = address.isNotBlank(), isPrimary = true, onClick = ::save)
            }
        }
    }
}

fun Context.copyText(label: String, text: String) =
    getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData(label, arrayOf(ClipDescription.MIMETYPE_TEXT_PLAIN), ClipData.Item(text)))

@Composable
internal fun ReferenceMenu(app: AppState, open: OpenNote, page: NoteScroll, pos: Int, close: () -> Unit) {
    val node = open.editor.state.doc.nodeAt(pos) ?: return
    val task = node.type.name == "taskReference"
    val id = node.string(if (task) "taskId" else "noteId") ?: return
    val context = page.context
    val name = (if (task) app.library.state.task(id)?.title else app.library.state.note(id)?.displayTitle)
        ?: node.string("fallbackTitle").orEmpty()
    fun replace(text: String) {
        close()
        open.editor.closeUndoGroup()
        page.note.perform {
            if (doc.nodeAt(pos) != node) return@perform false
            selection = Selection.text(doc, pos, pos + node.nodeSize)
            insertText(text)
            true
        }
        open.editor.closeUndoGroup()
    }
    TaskSheet(if (task) "Task reference" else "Note reference", close) {
        MenuItem("Open", R.drawable.ic_arrow_right) {
            close()
            app.follow(if (task) NoteLink.Task(id) else NoteLink.Note(id), open.id, context)
        }
        MenuItem("Copy link", R.drawable.ic_link) {
            context.copyText(name, if (task) linkToTask(id) else linkToNote(id))
            close()
        }
        MenuItem("Turn into text", R.drawable.ic_type) { replace(name) }
        MenuItem("Remove reference", R.drawable.ic_trash) { replace("") }
    }
}
