package local.stash.app

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.background
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.text.style.TextOverflow
import kotlin.math.roundToInt
import local.stash.model.TaskItem
import local.stash.model.TaskStage

/** Track the pointer on the page so dragging survives recycling the row it started on. */
internal class ProjectDrag(val board: Boolean, val list: LazyListState, val columns: LazyListState) {
    data class Place(val stage: TaskStage, val index: Int)
    data class Card(val task: TaskItem, val index: Int, val bounds: LayoutCoordinates)
    val cards = mutableMapOf<String, Card>()
    val lanes = mutableMapOf<TaskStage, LayoutCoordinates>()
    lateinit var page: LayoutCoordinates
    var menu by mutableStateOf<String?>(null)
    var held by mutableStateOf<Card?>(null)
    var target by mutableStateOf<Place?>(null)
    var point by mutableStateOf(Offset.Zero)
    var grab = Offset.Zero
    var width = 0

    fun rect(item: LayoutCoordinates): Rect? = if (item.isAttached && page.isAttached)
        page.localBoundingBoxOf(item, clipBounds = false) else null

    fun locate() {
        val original = held ?: return
        val lane = if (!board) original.task.stage.column else lanes.entries.mapNotNull { (stage, item) ->
            rect(item)?.let { stage to it }
        }.minByOrNull { kotlin.math.abs(point.x - it.second.center.x) }?.first ?: return
        val visible = cards.values.filter { it.task.stage.column == lane && it.task.id != original.task.id }
            .mapNotNull { card -> rect(card.bounds)?.let { card.index to it.center.y } }.sortedBy { it.first }
        val gap = visible.firstOrNull { it.second > point.y }?.first ?: visible.lastOrNull()?.first?.plus(1) ?: 0
        target = Place(lane, if (lane == original.task.stage.column && gap > original.index) gap - 1 else gap)
    }

    fun gap(stage: TaskStage): Int? {
        val origin = held ?: return null
        val place = target?.takeIf { it.stage == stage } ?: return null
        return if (stage == origin.task.stage.column && place.index > origin.index) place.index + 1 else place.index
    }
}

@Composable
internal fun Modifier.projectGestures(drag: ProjectDrag, app: AppState): Modifier {
    val haptics = LocalHapticFeedback.current
    val edge = with(LocalDensity.current) { 46.dp.toPx() }
    LaunchedEffect(drag, drag.held) {
        if (drag.held == null) return@LaunchedEffect
        fun step(px: Float, size: Int): Float = when {
            px < edge -> px - edge
            px > size - edge -> px - size + edge
            else -> 0f
        }.coerceIn(-edge, edge) * .32f
        while (drag.held != null) {
            withFrameNanos {
                if (drag.target != null && drag.page.isAttached) {
                    val size = drag.page.size
                    drag.list.dispatchRawDelta(step(drag.point.y, size.height))
                    if (drag.board) drag.columns.dispatchRawDelta(step(drag.point.x, size.width))
                    drag.locate()
                }
            }
        }
    }
    return onGloballyPositioned { drag.page = it }.pointerInput(drag) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            val card = drag.cards.values.find { drag.rect(it.bounds)?.contains(down.position) == true } ?: return@awaitEachGesture
            // A tap, another finger, or scrolling before the hold belongs to the regular controls.
            val cancelled = withTimeoutOrNull(350) {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Final)
                    val change = event.changes.singleOrNull() ?: break
                    if (!change.pressed || change.isConsumed && change.position != down.position ||
                        (change.position - down.position).getDistance() > viewConfiguration.touchSlop) break
                }
                true
            }
            if (cancelled != null) return@awaitEachGesture
            val bounds = drag.rect(card.bounds) ?: return@awaitEachGesture
            drag.held = card
            drag.point = down.position
            drag.grab = down.position - bounds.topLeft
            drag.width = bounds.width.roundToInt()
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            try {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val change = event.changes.singleOrNull() ?: break
                    if (change.id != down.id || change.isConsumed) break
                    change.consume()
                    drag.point = change.position
                    if (drag.target != null || (change.position - down.position).getDistance() > viewConfiguration.touchSlop) drag.locate()
                    if (!change.pressed) {
                        val destination = drag.target
                        if (destination == null) drag.menu = card.task.id
                        else if (app.library.state.task(card.task.id)?.projectId == card.task.projectId) {
                            app.moveInProject(card.task.id, destination.stage, destination.index)
                        }
                        break
                    }
                }
            } finally {
                drag.held = null
                drag.target = null
            }
        }
    }
}

@Composable
internal fun DragPreview(drag: ProjectDrag) {
    val task = drag.held?.task ?: return
    val colors = LocalStashColors.current
    val width = with(LocalDensity.current) { drag.width.toDp() }
    Box(Modifier.offset {
        val at = drag.point - drag.grab
        IntOffset(at.x.roundToInt(), at.y.roundToInt())
    }.width(width).shadow(14.dp, RoundedCornerShape(14.dp)).background(colors.raised)
        .heightIn(min = 56.dp).padding(12.dp), Alignment.CenterStart) {
        BasicText(task.title, style = StashType.button.copy(color = colors.ink), maxLines = 3, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
internal fun ProjectTask(drag: ProjectDrag, task: TaskItem, index: Int, last: Boolean, content: @Composable () -> Unit) {
    val colors = LocalStashColors.current
    val gap = drag.gap(task.stage.column)
    DisposableEffect(drag, task.id) { onDispose { drag.cards.remove(task.id) } }
    Box(Modifier.fillMaxWidth().onGloballyPositioned { drag.cards[task.id] = ProjectDrag.Card(task, index, it) }) {
        val shape = RoundedCornerShape(14.dp)
        Box(Modifier.fillMaxWidth().graphicsLayer { alpha = if (drag.held?.task?.id == task.id) .3f else 1f }
            .then(if (drag.board) Modifier.shadow(2.dp, shape).background(if (colors.isDark) colors.pressed else colors.raised)
                .padding(start = 14.dp, end = 2.dp, top = 2.dp, bottom = 2.dp) else Modifier)) { content() }
        if (gap == index || last && gap == index + 1) {
            Spacer(Modifier.align(if (gap == index) Alignment.TopCenter else Alignment.BottomCenter)
                .fillMaxWidth().height(2.dp).background(colors.accent))
        }
    }
}
