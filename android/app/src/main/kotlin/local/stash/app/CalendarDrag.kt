package local.stash.app

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.round
import java.time.LocalDate
import kotlin.math.roundToInt
import local.stash.model.*

/** One gesture surface for the grid, day headers and tray. Coordinates follow both scrollers. */
internal class CalendarDrag(val app: AppState) {
    data class Source(val task: TaskItem, val block: TimeBlock?, val resize: Boolean, val bounds: LayoutCoordinates)
    data class Target(val day: LocalDate, val hours: Boolean, val bounds: LayoutCoordinates)
    val sources = mutableMapOf<Any, Source>()
    val targets = mutableMapOf<Any, Target>()
    lateinit var page: LayoutCoordinates
    var grid: LayoutCoordinates? = null
    var horizontal: ScrollState? = null
    var vertical: ScrollState? = null
    var menu by mutableStateOf<String?>(null)
    var point by mutableStateOf(Offset.Zero)
    var preview by mutableStateOf<Schedule?>(null)
    var over by mutableStateOf<LocalDate?>(null)
    var active by mutableStateOf(false)
    var moving by mutableStateOf(false)
    var source: Source? = null
    var origin: Target? = null
    var grab = 0.0

    fun rect(item: LayoutCoordinates, clip: Boolean = true) = if (item.isAttached && page.isAttached)
        page.localBoundingBoxOf(item, clipBounds = clip) else Rect.Zero

    private fun Target.minute(y: Float): Double {
        val box = rect(bounds, false)
        return (y - box.top) * 1440.0 / box.height.coerceAtLeast(1f)
    }

    fun begin(card: Source?, area: Target?, down: Offset) {
        source = card
        origin = area
        point = down
        val at = area?.minute(down.y) ?: 0.0
        grab = when {
            card == null -> CalendarLayout.snapped(at).coerceIn(0, 1425).toDouble()
            card.resize -> at - card.block!!.end
            card.block != null -> at - card.block.start
            else -> 0.0
        }
        active = true
        if (card == null) locate()
    }

    fun locate() {
        val card = source
        val block = card?.block
        val target = if (card == null || card.resize) origin else targets.values.find { rect(it.bounds).contains(point) }
        over = target?.day
        preview = when {
            target == null || target.day.year !in 1..9999 -> null
            card == null -> {
                if (moving) drawnRange(target.day, grab.toInt(), target.minute(point.y))
                else slot(target.day, grab.toInt(), app.taskLength)
            }
            card.resize && block != null -> {
                val delta = target.minute(point.y) - grab - block.end
                val current = card.task.schedule.minutes ?: 30
                val length = CalendarLayout.snapped(current + delta).coerceIn(15, 1425)
                card.task.rescheduled(CalendarDrop.Length(length), app.taskLength)
            }
            !target.hours -> card.task.rescheduled(CalendarDrop.Day(target.day), app.taskLength)
            else -> {
                val minute = target.minute(point.y)
                val drop = if (block == null) CalendarDrop.Time(target.day, CalendarLayout.snapped(minute).coerceIn(0, 1425))
                    else CalendarLayout.start(block, target.day, CalendarLayout.snappedTop(block, grab, minute))
                card.task.rescheduled(drop, app.taskLength)
            }
        }
    }

    fun release() {
        val task = source?.task
        val next = preview
        when {
            !moving && task != null -> menu = task.id
            next == null -> Unit
            task == null -> app.calendarAdd(next.day, next)
            else -> app.calendarChange(task, next)
        }
    }
}

@Composable
internal fun Modifier.calendarSource(drag: CalendarDrag, task: TaskItem, block: TimeBlock? = null, resize: Boolean = false): Modifier {
    val key = remember { Any() }
    DisposableEffect(drag) { onDispose { drag.sources.remove(key) } }
    return onGloballyPositioned { drag.sources[key] = CalendarDrag.Source(task, block, resize, it) }
}

@Composable
internal fun Modifier.calendarDay(drag: CalendarDrag, day: LocalDate, hours: Boolean = false): Modifier {
    val key = remember { Any() }
    DisposableEffect(drag) { onDispose { drag.targets.remove(key) } }
    return onGloballyPositioned { drag.targets[key] = CalendarDrag.Target(day, hours, it) }
}

@Composable
internal fun Modifier.calendarTask(drag: CalendarDrag, task: TaskItem, block: TimeBlock? = null): Modifier =
    calendarSource(drag, task, block).clickable(role = Role.Button) { drag.app.taskId = task.id }
        .semantics {
            onLongClick("Task actions") {
                val source = drag.sources.values.firstOrNull { it.task.id == task.id && !it.resize && it.block == block }
                if (source != null) drag.point = drag.rect(source.bounds).center
                drag.menu = task.id
                true
            }
        }

@Composable
internal fun Modifier.calendarGestures(drag: CalendarDrag): Modifier {
    val haptic = LocalHapticFeedback.current
    val edge = with(LocalDensity.current) { 32.dp.toPx() }
    LaunchedEffect(drag, drag.moving) {
        if (!drag.moving) return@LaunchedEffect
        fun step(p: Float, low: Float, high: Float): Float = when {
            p < low - edge || p > high + edge -> 0f
            p < low + edge -> p - low - edge
            p > high - edge -> p - high + edge
            else -> 0f
        }.coerceIn(-edge, edge) * .20f
        while (drag.moving) {
            withFrameNanos {
                val viewport = drag.grid?.let { drag.rect(it) } ?: return@withFrameNanos
                if (drag.source != null && drag.source?.resize == false) {
                    drag.horizontal?.dispatchRawDelta(step(drag.point.x, viewport.left, viewport.right))
                }
                drag.vertical?.dispatchRawDelta(step(drag.point.y, viewport.top, viewport.bottom))
                drag.locate()
            }
        }
    }
    return onGloballyPositioned { drag.page = it }.pointerInput(drag) {
        awaitEachGesture {
            val down = awaitFirstDown(false, PointerEventPass.Initial)
            val card = drag.sources.values.filter { drag.rect(it.bounds).contains(down.position) }.maxByOrNull { it.resize }
            val area = drag.targets.values.find { it.hours && drag.rect(it.bounds).contains(down.position) }
            if (card == null && area == null) return@awaitEachGesture
            val slop = viewConfiguration.touchSlop
            if (card?.resize != true) {
                val cancelled = withTimeoutOrNull(350) {
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Final)
                        val change = event.changes.singleOrNull() ?: break
                        if (!change.pressed || (change.position - down.position).getDistance() > slop) break
                    }
                    true
                }
                if (cancelled != null) return@awaitEachGesture
                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
            }
            drag.begin(card, area, down.position)
            try {
                while (true) {
                    val change = awaitPointerEvent(PointerEventPass.Initial).changes.singleOrNull() ?: break
                    if (change.id != down.id || change.isConsumed) break
                    if ((change.position - down.position).getDistance() > slop) drag.moving = true
                    if (card?.resize == true && !drag.moving) {
                        if (!change.pressed) break
                        continue
                    }
                    change.consume()
                    drag.point = change.position
                    if (drag.moving) drag.locate()
                    if (!change.pressed) {
                        drag.release()
                        break
                    }
                }
            } finally {
                drag.active = false
                drag.moving = false
                drag.preview = null
                drag.over = null
                drag.source = null
                drag.origin = null
            }
        }
    }
}

@Composable
internal fun BoxScope.CalendarOverlay(drag: CalendarDrag, state: LibraryState, date: (String) -> Unit) {
    val colors = LocalStashColors.current
    val at = drag.point
    val task = drag.menu?.let(state::task)
    if (task != null) {
        TaskActions(drag.app, state, task, at = drag.page.localToWindow(at).round(), onDate = { date(task.id) }) { drag.menu = null }
    }
    if (!drag.active || drag.source?.resize == true && !drag.moving) return
    val width = 204.dp
    val title = drag.source?.task?.title ?: "New task"
    val label = drag.preview?.label(LocalDate.now())
    Column(Modifier.offset {
        val x = (at.x - width.toPx() / 2).roundToInt().coerceIn(0, (drag.page.size.width - width.roundToPx()).coerceAtLeast(0))
        IntOffset(x, (at.y - 94.dp.toPx()).roundToInt().coerceAtLeast(0))
    }.width(width).shadow(12.dp, RoundedCornerShape(14.dp)).background(colors.raised).padding(12.dp)) {
        BasicText(title, style = StashType.button.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (label != null) BasicText(label, style = StashType.label.copy(color = colors.accent), maxLines = 2)
    }
}
