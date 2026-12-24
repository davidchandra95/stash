package local.stash.app

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import local.stash.document.linkToNote
import local.stash.model.LibraryState
import local.stash.model.Note
import local.stash.model.NoteStatus

fun NoteStatus?.icon(): Int = when (this) {
    null, NoteStatus.ACTIVE -> R.drawable.ic_circle_play
    NoteStatus.ON_HOLD -> R.drawable.ic_circle_pause
    NoteStatus.COMPLETED -> R.drawable.ic_circle_check
    NoteStatus.DROPPED -> R.drawable.ic_circle_x
}

fun ago(time: Instant, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): String {
    val minutes = Duration.between(time, now).toMinutes()
    val day = time.atZone(zone).toLocalDate()
    val days = ChronoUnit.DAYS.between(day, now.atZone(zone).toLocalDate())
    return when {
        minutes < 1 -> "Just now"
        minutes < 60 -> "$minutes min ago"
        days < 1 -> "${minutes / 60} hr ago"
        days == 1L -> "Yesterday"
        else -> day.format(DateTimeFormatter.ofPattern(if (day.year == now.atZone(zone).year) "d MMM" else "d MMM yyyy"))
    }
}

/** Opens a note on tap, and what can be done with it when held. One in the trash only has actions. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun NoteTarget(app: AppState, note: Note, modifier: Modifier, drag: NoteDrag? = null, content: @Composable BoxScope.() -> Unit) {
    val menu = rememberHoldMenu()
    val target = modifier.then(menu.track)
    Box(if (drag != null && !note.isTrashed && !note.isLinked) target.dragNote(drag, app, note, menu::show)
        else target.combinedClickable(
            onLongClickLabel = "Note actions", onLongClick = menu::show,
            onClick = { if (note.isTrashed) menu.show() else app.open(note.id) },
        )) {
        content()
        if (menu.visible) NoteMenu(app, note.id, at = menu.at, onDismiss = menu::close)
    }
}

@Composable
internal fun NoteRow(app: AppState, state: LibraryState, note: Note, drag: NoteDrag? = null) {
    NoteTarget(app, note, Modifier.fillMaxWidth(), drag) { NotePreview(state, note) }
}

@Composable
internal fun NotePreview(state: LibraryState, note: Note, modifier: Modifier = Modifier) {
    val colors = LocalStashColors.current
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    val compact = LocalAppearance.current.value.compact
    val large = LocalDensity.current.fontScale > 1.3f
    Column(modifier.fillMaxWidth()) {
        Row(Modifier.heightIn(min = if (compact) 56.dp else 68.dp).padding(vertical = if (large) 8.dp else 4.dp),
            Arrangement.spacedBy(if (compact) 10.dp else 13.dp), Alignment.CenterVertically) {
            Thumb(notebook?.tint, note.id, if (compact) 38.dp else 44.dp, Modifier.noteCover(note.id))
            Column(Modifier.weight(1f)) {
                BasicText(note.displayTitle, Modifier.noteTitle(note.id, 16), style = StashType.button.copy(color = colors.ink),
                    maxLines = if (large) 2 else 1, overflow = TextOverflow.Ellipsis)
                val preview = note.text.take(100)
                if (preview.isNotEmpty()) {
                    BasicText(preview, style = StashType.small.copy(color = colors.secondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                if (large) Badge(notebook, Modifier.padding(top = 4.dp))
            }
            if (!large) Badge(notebook)
        }
        Line()
    }
}

@Composable
internal fun NoteCard(app: AppState, state: LibraryState, note: Note, drag: NoteDrag? = null) {
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    val large = LocalDensity.current.fontScale > 1.35f
    NoteTarget(app, note, Modifier, drag) {
        Column {
            Box(Modifier.fillMaxWidth().aspectRatio(if (large) 1.3f else 1 / 1.06f).noteCover(note.id).clip(RoundedCornerShape(18.dp)).cover(notebook?.tint, note.id)) {
                BasicText(
                    note.displayTitle, Modifier.padding(start = 15.dp, end = 15.dp, top = 14.dp, bottom = if (large) 56.dp else 44.dp).noteTitle(note.id, 19, notebook?.tint.shades.ink),
                    StashType.section.copy(color = notebook?.tint.shades.ink, fontWeight = FontWeight(720), letterSpacing = (-0.02).em), maxLines = 4, overflow = TextOverflow.Ellipsis,
                )
                Row(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(11.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) { Badge(notebook, onCover = true) }
                    if (note.isQuickAccess) Icon(R.drawable.ic_bookmark, 18.dp, Color.White)
                    if (note.isPinned) Icon(R.drawable.ic_pin, 18.dp, Color.White)
                }
            }
            BasicText(
                listOfNotNull(
                    if (note.isTrashed) "In Trash" else ago(note.updated), note.progress?.let { "${it.done} of ${it.total} done" },
                    note.status?.takeIf { it != NoteStatus.ACTIVE }?.label?.lowercase(),
                ).joinToString(", "),
                Modifier.padding(start = 3.dp, end = 3.dp, top = 8.dp), StashType.small.copy(color = LocalStashColors.current.secondary, fontSize = 13.sp),
            )
        }
    }
}

private enum class Part { MAIN, MOVE, STATUS }

@Composable
fun NoteMenu(app: AppState, id: String, onFind: (() -> Unit)? = null, onContents: (() -> Unit)? = null,
    at: IntOffset? = null, onDismiss: () -> Unit) {
    val note = app.library.state.note(id) ?: return
    var part by remember { mutableStateOf(Part.MAIN) }
    val context = LocalContext.current
    fun act(action: () -> Unit) {
        onDismiss()
        action()
    }
    Menu(onDismiss, width = 242.dp, at = at) {
        when {
            note.isTrashed -> {
                MenuItem("Restore", R.drawable.ic_undo_2) {
                    act { app.change(id, "Note restored") { it.copy(isTrashed = false) } }
                }
                if (!note.isLinked) MenuItem("Delete permanently", R.drawable.ic_trash, isDanger = true) {
                    act { app.deletePermanently(note) }
                }
            }
            part == Part.MAIN -> {
                MenuTiles {
                    MenuTile(R.drawable.ic_pin, if (note.isPinned) "Unpin" else "Pin") {
                        act { app.change(id, if (note.isPinned) "Unpinned" else "Pinned") { it.copy(isPinned = !it.isPinned) } }
                    }
                    MenuTile(
                        R.drawable.ic_bookmark, if (note.isQuickAccess) "Remove" else "Quick",
                        if (note.isQuickAccess) "Remove from Quick Access" else "Add to Quick Access",
                    ) {
                        act {
                            app.change(id, if (note.isQuickAccess) "Removed from Quick Access" else "Added to Quick Access") {
                                it.copy(isQuickAccess = !it.isQuickAccess)
                            }
                        }
                    }
                    if (onFind != null) MenuTile(R.drawable.ic_search, "Find") { act(onFind) }
                    else MenuTile(R.drawable.ic_notebook, "Move", "Move to notebook") { part = Part.MOVE }
                    MenuTile(note.status.icon(), "Status") { part = Part.STATUS }
                }
                if (onContents != null) MenuItem("About this note", R.drawable.ic_info) { act(onContents) }
                if (onContents != null) MenuItem("Text settings", R.drawable.ic_type) { act { app.settings = SettingsPage.WRITING } }
                if (!note.isLinked) MenuItem("Duplicate", R.drawable.ic_copy) { act { app.duplicate(id) } }
                MenuItem("Copy link", R.drawable.ic_link) {
                    act {
                        if (app.note?.takeIf { it.id == id && it.isNew }?.isBlank == true) {
                            app.say("Write something in the note before copying its link.")
                        } else {
                            context.copyText("Link to a note", linkToNote(id))
                            app.say("Link copied")
                        }
                    }
                }
                MenuSeparator()
                MenuItem("Move to Trash", R.drawable.ic_trash, isDanger = true) { act { app.trash(id) } }
            }
            part == Part.MOVE -> NotebookItems(app, note.notebookIds.firstOrNull()) { act { app.move(id, it) } }
            part == Part.STATUS -> for (status in NoteStatus.entries) {
                MenuItem(status.label, status.icon(), isChosen = (note.status ?: NoteStatus.ACTIVE) == status) {
                    act { app.change(id, null) { it.copy(status = status) } }
                }
            }
        }
    }
}
@Composable
fun NotebookItems(app: AppState, chosen: String?, onChoose: (String?) -> Unit) {
    MenuItem("No notebook", isChosen = chosen == null, thumb = { Thumb(null, "", 24.dp) }) { onChoose(null) }
    for ((notebook, depth) in app.library.state.notebooksInOrder) {
        MenuItem(notebook.name, isChosen = chosen == notebook.id, indent = depth, thumb = { Thumb(notebook.tint, notebook.id, 24.dp) }) {
            onChoose(notebook.id)
        }
    }
}
