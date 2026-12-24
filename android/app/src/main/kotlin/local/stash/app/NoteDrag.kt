package local.stash.app

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import local.stash.model.Note

/** A hold opens the menu on release. Moving instead reveals the notebook strip, even on a scrolled page. */
internal class NoteDrag {
    var moving by mutableStateOf<Note?>(null)
    var point by mutableStateOf(Offset.Zero)
    var target by mutableStateOf<String?>(null)
    private val targets = mutableMapOf<Pair<String, Boolean>, LayoutCoordinates>()

    fun track(id: String, child: Boolean, coordinates: LayoutCoordinates) {
        targets[id to child] = coordinates
    }

    fun locate() {
        target = targets.entries.firstOrNull { (_, item) ->
            item.isAttached && item.boundsInWindow().contains(point)
        }?.key?.first
    }

    fun reset() {
        moving = null
        target = null
        targets.clear()
    }
}

@Composable
internal fun Modifier.dragNote(drag: NoteDrag, app: AppState, note: Note, menu: () -> Unit): Modifier {
    val haptics = LocalHapticFeedback.current
    var bounds by remember { mutableStateOf<LayoutCoordinates?>(null) }
    return onGloballyPositioned { bounds = it }
        .clickable { app.open(note.id) }
        .semantics { onLongClick("Note actions") { menu(); true } }
        .pointerInput(drag, note.id) {
            try {
                var start = Offset.Zero
                detectDragGesturesAfterLongPress(
                    onDragStart = {
                        start = it
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    },
                    onDragCancel = drag::reset,
                    onDragEnd = {
                        val book = drag.target
                        if (drag.moving == null) menu()
                        else if (book != null && app.library.state.notebook(book) != null) {
                            val current = app.library.state.readableNote(note.id)
                            if (current != null && book !in current.notebookIds) app.move(note.id, book)
                        }
                        drag.reset()
                    },
                ) { change, _ ->
                    if (drag.moving == null && (change.position - start).getDistance() <= viewConfiguration.touchSlop) {
                        return@detectDragGesturesAfterLongPress
                    }
                    val item = bounds?.takeIf { it.isAttached } ?: return@detectDragGesturesAfterLongPress
                    drag.moving = note
                    drag.point = item.localToWindow(change.position)
                    drag.locate()
                }
            } finally {
                if (drag.moving?.id == note.id) drag.reset()
            }
        }
}

@Composable
internal fun Modifier.notebookTarget(drag: NoteDrag?, id: String, child: Boolean = false): Modifier {
    if (drag == null) return this
    val fill = LocalStashColors.current.accent.copy(alpha = .2f)
    return onGloballyPositioned { drag.track(id, child, it) }
        .then(if (drag.target == id) Modifier.background(fill, RoundedCornerShape(12.dp)) else Modifier)
}

@Composable
internal fun Modifier.scrollOnDrag(drag: NoteDrag?, scroll: ScrollState): Modifier {
    if (drag == null) return this
    val edge = with(LocalDensity.current) { 32.dp.toPx() }
    var row by remember { mutableStateOf<LayoutCoordinates?>(null) }
    LaunchedEffect(drag, scroll, edge) {
        while (drag.moving != null) withFrameNanos {
            val rect = row?.takeIf { it.isAttached }?.boundsInWindow() ?: return@withFrameNanos
            val (x, y) = drag.point
            if (y in rect.top..rect.bottom) {
                val step = when {
                    x < rect.left + edge -> x - rect.left - edge
                    x > rect.right - edge -> x - rect.right + edge
                    else -> 0f
                }
                if (step != 0f) scroll.dispatchRawDelta(step * .25f)
            }
            drag.locate()
        }
    }
    return onGloballyPositioned { row = it }
}

@Composable
internal fun MovingNote(drag: NoteDrag) {
    val note = drag.moving ?: return
    val colors = LocalStashColors.current
    var page by remember { mutableStateOf<LayoutCoordinates?>(null) }
    Box(Modifier.fillMaxSize().onGloballyPositioned { page = it }) {
        BasicText(note.displayTitle, Modifier.offset {
            val at = page?.takeIf { it.isAttached }?.windowToLocal(drag.point) ?: Offset.Zero
            val width = 172.dp.roundToPx()
            val right = ((page?.size?.width ?: 0) - width).coerceAtLeast(0)
            IntOffset((at.x.roundToInt() - width / 2).coerceIn(0, right), at.y.roundToInt() + 16.dp.roundToPx())
        }.width(172.dp).shadow(10.dp, RoundedCornerShape(14.dp)).background(colors.raised).padding(12.dp),
            style = StashType.button.copy(color = colors.ink), maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}
