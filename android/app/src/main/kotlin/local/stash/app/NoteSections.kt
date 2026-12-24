package local.stash.app

import androidx.core.view.doOnLayout
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import local.stash.document.headings
import local.stash.document.numberOptions
import local.stash.document.setNumberStart
import local.stash.editor.NoteView

@Composable
internal fun NoteContents(app: AppState, state: local.stash.model.LibraryState, page: NoteScroll, words: Int?, close: () -> Unit) {
    val editor = page.note.editor
    val id = app.note?.id ?: return
    val context = androidx.compose.ui.platform.LocalContext.current
    var backlinks by remember(id) { mutableStateOf<List<String>?>(null) }
    var error by remember(id) { mutableStateOf(false) }
    LaunchedEffect(id) {
        try {
            backlinks = app.storage.backlinks(id)
        } catch (cancel: kotlinx.coroutines.CancellationException) {
            throw cancel
        } catch (_: Exception) {
            error = true
        }
    }
    val headings = remember(editor.state.doc) { editor.state.doc.headings() }
    val colors = LocalStashColors.current
    TaskSheet("About this note", close) {
        if (words != null) {
            val minutes = maxOf(1, (words + 100) / 200)
            BasicText("$words ${if (words == 1) "word" else "words"}, about $minutes min to read",
                Modifier.padding(vertical = 8.dp), StashType.small.copy(color = colors.secondary))
        }
        BasicText("Contents", Modifier.padding(vertical = 10.dp), StashType.panelHeading.copy(color = colors.ink))
        if (headings.isEmpty()) BasicText("Headings are listed here.", style = StashType.message.copy(color = colors.secondary))
        val firstLevel = headings.minOfOrNull { it.level } ?: 1
        for (heading in headings) {
            Line()
            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) {
                close()
                page.hideKeyboard()
                editor.reveal(heading.pos)
                page.note.doOnLayout {
                    val field = page.note.text
                    val layout = field.layout ?: return@doOnLayout
                    val line = layout.getLineForOffset(field.projection.text(heading.pos + 1))
                    page.scrollTo(0, page.note.top + layout.getLineTop(line) - (24 * page.note.look.density).toInt())
                }
            }.heightIn(min = 48.dp).padding(start = (14 * (heading.level - firstLevel)).dp, top = 8.dp, bottom = 8.dp),
                Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                heading.number?.let { BasicText("$it.", style = StashType.button.copy(color = colors.accent)) }
                BasicText(heading.title.ifBlank { "Untitled heading" }, Modifier.weight(1f), StashType.button.copy(color = colors.ink))
                Icon(R.drawable.ic_chevron_right, StashSize.disclosure, colors.secondary)
            }
        }
        BasicText("Linked from", Modifier.padding(vertical = 10.dp), StashType.panelHeading.copy(color = colors.ink))
        val sources = backlinks.orEmpty().mapNotNull { state.readableNote(it) }.sortedByDescending { it.updated }
        if (sources.isEmpty()) BasicText(when {
            error -> "Couldn’t load links."
            backlinks == null -> "Looking for links…"
            else -> "No other note links here."
        }, style = StashType.message.copy(color = colors.secondary))
        for (source in sources) {
            NotePreview(state, source, Modifier.clickable(role = Role.Button) {
                close()
                app.follow(local.stash.editor.NoteLink.Note(source.id), id, context)
            })
        }
        val projects = state.projects.filter { id in app.projects.notes(it.id) }
        if (projects.isNotEmpty()) {
            BasicText("Projects", Modifier.padding(vertical = 10.dp), StashType.panelHeading.copy(color = colors.ink))
            for (project in projects) {
                val tint = state.notebook(project.notebookId)?.tint ?: project.tint
                Row(Modifier.fillMaxWidth().heightIn(min = StashSize.resultRow).clickable(role = Role.Button) {
                    close()
                    app.openLinkedProject(project.id)
                }, Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
                    Thumb(tint, project.id + "x", StashSize.resultThumb)
                    BasicText(project.name, style = StashType.resultTitle.copy(color = colors.ink))
                }
                Line()
            }
        }
    }
}

@Composable
internal fun Numbering(note: NoteView, position: Int, close: () -> Unit) {
    val options = note.editor.state.doc.numberOptions(position) ?: return
    var custom by rememberSaveable { mutableStateOf(false) }
    var value by rememberSaveable { mutableStateOf("") }
    val start = value.toIntOrNull()?.takeIf { it > 0 }
    fun apply(number: Int?) {
        close()
        note.editor.closeUndoGroup()
        note.perform { setNumberStart(position, number) }
        note.editor.closeUndoGroup()
    }
    TaskSheet(if (custom) "Start numbering at" else "Numbering", close,
        back = if (custom) ({ custom = false }) else null, form = custom) {
        if (custom) {
            val focus = remember { FocusRequester() }
            LaunchedEffect(Unit) { focus.requestFocus() }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Field(value, "Current number ${options.current}", Modifier.weight(1f).focusRequester(focus), type = KeyboardType.Number,
                    onDone = { if (start != null) apply(start) }) {
                    if (it.all(Char::isDigit) && it.length <= 9) value = it
                }
                if (start != null) Pill("Apply", true) { apply(start) }
            }
        } else {
            MenuItem("Continue numbering", enabled = options.canContinue) { apply(null) }
            MenuItem("Restart numbering", enabled = options.current != 1) { apply(1) }
            MenuItem("Start numbering at", detail = options.current.toString()) { custom = true }
        }
    }
}
