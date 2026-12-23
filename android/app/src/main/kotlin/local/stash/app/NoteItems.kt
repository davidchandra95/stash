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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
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
private fun NoteTarget(app: AppState, note: Note, modifier: Modifier, content: @Composable BoxScope.() -> Unit) {
    var hasMenu by remember { mutableStateOf(false) }
    Box(
        modifier.combinedClickable(
            onLongClickLabel = "Note actions", onLongClick = { hasMenu = true },
            onClick = { if (note.isTrashed) hasMenu = true else app.open(note.id) },
        ),
    ) {
        content()
        if (hasMenu) NoteMenu(app, note.id) { hasMenu = false }
    }
}

@Composable
fun NoteRow(app: AppState, state: LibraryState, note: Note) {
    val colors = LocalStashColors.current
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    NoteTarget(app, note, Modifier.fillMaxWidth()) {
        Row(Modifier.heightIn(min = 68.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
            Thumb(notebook?.tint, note.id, 44.dp)
            Column(Modifier.weight(1f)) {
                BasicText(note.displayTitle, style = StashType.button.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
                val preview = note.text.take(100)
                if (preview.isNotEmpty()) {
                    BasicText(preview, style = StashType.small.copy(color = colors.secondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Badge(notebook)
        }
        Line(Modifier.align(Alignment.BottomCenter))
    }
}

@Composable
fun NoteCard(app: AppState, state: LibraryState, note: Note) {
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    NoteTarget(app, note, Modifier) {
        Column {
            Box(Modifier.fillMaxWidth().aspectRatio(1 / 1.06f).clip(RoundedCornerShape(18.dp)).cover(notebook?.tint, note.id)) {
                BasicText(
                    note.displayTitle, Modifier.padding(start = 15.dp, end = 15.dp, top = 14.dp, bottom = 44.dp),
                    StashType.section.copy(color = notebook?.tint.shades.ink, letterSpacing = (-0.02).em), maxLines = 4, overflow = TextOverflow.Ellipsis,
                )
                Badge(notebook, Modifier.align(Alignment.BottomStart).padding(11.dp), onCover = true)
                Row(Modifier.align(Alignment.BottomEnd).padding(end = 11.dp, bottom = 13.dp), Arrangement.spacedBy(4.dp)) {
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
fun NoteMenu(app: AppState, id: String, onDismiss: () -> Unit) {
    val note = app.library.state.note(id) ?: return
    var part by remember { mutableStateOf(Part.MAIN) }
    fun act(action: () -> Unit) {
        onDismiss()
        action()
    }
    Menu(onDismiss) {
        when {
            note.isTrashed -> MenuItem("Restore", R.drawable.ic_undo_2) {
                act { app.change(id, "Note restored") { it.copy(isTrashed = false) } }
            }
            part == Part.MAIN -> {
                MenuItem(if (note.isPinned) "Unpin" else "Pin", R.drawable.ic_pin) {
                    act { app.change(id, if (note.isPinned) "Unpinned" else "Pinned") { it.copy(isPinned = !it.isPinned) } }
                }
                MenuItem(if (note.isQuickAccess) "Remove from Quick Access" else "Add to Quick Access", R.drawable.ic_bookmark) {
                    act {
                        app.change(id, if (note.isQuickAccess) "Removed from Quick Access" else "Added to Quick Access") {
                            it.copy(isQuickAccess = !it.isQuickAccess)
                        }
                    }
                }
                MenuItem("Move to notebook", R.drawable.ic_notebook) { part = Part.MOVE }
                MenuItem("Status", note.status.icon()) { part = Part.STATUS }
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
