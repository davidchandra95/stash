package local.stash.app

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.coroutines.delay
import local.stash.model.*

private val hour = 58.dp
private val minuteHeight = hour / 60

@Composable
internal fun CalendarHours(
    app: AppState, state: LibraryState, tasks: CalendarTasks, mode: CalendarMode, day: LocalDate,
    first: DayOfWeek, drag: CalendarDrag, shift: (Int) -> Unit, select: (LocalDate) -> Unit,
) {
    val colors = LocalStashColors.current
    val days = remember(mode, day, first) { mode.dates(day, first) }
    val today = tasks.today
    val now by produceState(LocalTime.now().minutes) {
        while (true) {
            value = LocalTime.now().minutes
            delay(30_000)
        }
    }
    val week = mode == CalendarMode.WEEK
    val single = mode == CalendarMode.DAY
    val density = LocalDensity.current
    val scale = density.fontScale
    val x = rememberScrollState()
    val y = rememberTabScroll(with(density) { (minuteHeight * now - 150.dp).roundToPx().coerceAtLeast(0) })
    val allDay = remember(tasks, days) { days.map { day -> tasks.on(day).filter { it.time == null } } }
    val rowCount = allDay.maxOf { it.size }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val short = maxHeight < 345.dp
        val gutter = (46 * scale.coerceAtMost(1.5f)).dp
        val width = maxOf((maxWidth - gutter) / days.size, if (week) 94.dp else 0.dp)
        val columnPx = with(density) { width.roundToPx() }
        val pagePx = with(density) { (maxWidth - gutter).roundToPx() }
        LaunchedEffect(day, columnPx, pagePx) {
            val left = days.indexOf(day) * columnPx
            if (left < x.value || left + columnPx > x.value + pagePx) x.scrollTo((left - (pagePx - columnPx) / 2).coerceAtLeast(0))
        }
        SideEffect {
            drag.horizontal = x
            drag.vertical = y
        }
        Column {
            val strip = if (single) CalendarView.WEEK.days(day, first) else days
            Row(Modifier.fillMaxWidth().padding(start = if (single) 6.dp else gutter, end = if (single) 6.dp else 0.dp)
                .then(if (week) Modifier.horizontalScroll(x) else Modifier.periodSwipe(drag, shift))) {
                for (date in strip) {
                    val chosen = day == date
                    val current = date == today
                    val size = if (short) 29.dp else 32.dp
                    val tab = if (single) Modifier.weight(1f) else Modifier.width(width)
                    Column(tab.height(if (short) 38.dp else if (single) 64.dp else 58.dp)
                        .calendarDay(drag, date).clickable(role = Role.Button) { select(date) }
                        .semantics { selected = chosen; contentDescription = date.calendarLabel(today) },
                        Arrangement.Center, Alignment.CenterHorizontally) {
                        if (!short) BasicText(date.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.US),
                            Modifier.clearAndSetSemantics {}, StashType.label.copy(color = colors.secondary), maxLines = 1)
                        Box(Modifier.size(size).background(if (current) colors.ink else Color.Transparent, CircleShape)
                            .then(if (chosen && !current) Modifier.border(1.5.dp, colors.accent, CircleShape) else Modifier),
                            Alignment.Center) {
                            BasicText(date.dayOfMonth.toString(), Modifier.clearAndSetSemantics {}, StashType.button.copy(
                                fontSize = minOf(17f, 21f / scale).sp, color = if (current) colors.background else colors.ink), maxLines = 1)
                        }
                    }
                }
            }
            if (rowCount > 0) {
                val rowHeight = (17 * scale + 9).dp
                val rows = minOf(rowCount, ((this@BoxWithConstraints.maxHeight - 160.dp) / rowHeight).toInt().coerceIn(1, 4))
                Row(Modifier.padding(bottom = 4.dp)) {
                    Box(Modifier.width(gutter).height(rowHeight), Alignment.Center) {
                        BasicText("All day", style = StashType.small.copy(color = colors.secondary, fontSize = minOf(12f, 17f / scale).sp), maxLines = 1)
                    }
                    key(days) {
                        Row(Modifier.height(rowHeight * rows).horizontalScroll(x).verticalScroll(rememberScrollState())) {
                            for ((index, entries) in allDay.withIndex()) {
                                Column(Modifier.width(width).heightIn(min = rowHeight * rowCount)
                                    .calendarDay(drag, days[index]).padding(horizontal = 2.dp)) {
                                    for (task in entries) key(task.id) {
                                        CalendarChip(task, state.calendarShades(task), Modifier.fillMaxWidth()
                                            .height(rowHeight).padding(bottom = 2.dp).calendarTask(drag, task))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Line()
            Row(Modifier.weight(1f).fillMaxWidth().onGloballyPositioned { drag.grid = it }
                .verticalScroll(y).padding(bottom = 82.dp).height(hour * 24)) {
                Box(Modifier.width(gutter).fillMaxHeight()) {
                    for (h in 1..23) BasicText("$h:00", Modifier.align(Alignment.TopEnd)
                        .offset(x = (-6).dp, y = hour * h - (8 * scale).dp),
                        StashType.small.copy(color = colors.secondary, fontSize = minOf(12f, 17f / scale).sp))
                }
                Row(Modifier.horizontalScroll(x)) {
                    for (date in days) key(date) {
                        HourColumn(app, state, tasks, date, now, width, drag)
                    }
                }
            }
        }
    }
}

@Composable
private fun HourColumn(
    app: AppState, state: LibraryState, tasks: CalendarTasks, day: LocalDate, now: Int, width: Dp, drag: CalendarDrag,
) {
    val colors = LocalStashColors.current
    val blocks = remember(tasks, day) {
        CalendarLayout.blocks(tasks.on(day.minusDays(1)) + tasks.on(day), day, minimumMinutes = 30)
    }
    Box(Modifier.width(width).fillMaxHeight().clipToBounds().calendarDay(drag, day, hours = true)
        .drawBehind {
            drawLine(colors.line, Offset.Zero, Offset(0f, size.height), 1.dp.toPx())
            for (h in 1..23) {
                val y = hour.toPx() * h
                drawLine(colors.line, Offset(0f, y), Offset(size.width, y), 1.dp.toPx())
            }
        }.pointerInput(day) {
            detectTapGestures { point ->
                val minute = (point.y * 48 / size.height).toInt().coerceIn(0, 47) * 30
                app.calendarAdd(day, slot(day, minute, app.taskLength))
            }
        }.semantics {
            onClick("Add task on ${day.name(tasks.today)}") { app.calendarAdd(day); true }
        }) {
        for (block in blocks) key(block.task.id) {
            val lane = width / block.lanes
            val height = maxOf(28.dp, minuteHeight * (block.end - block.start) - 2.dp)
            val top = minOf(minuteHeight * block.start, hour * 24 - height)
            TimedCard(app, state, block, drag, lane, height, block.isPast(tasks.today, now),
                Modifier.offset(x = lane * block.lane, y = top).width(lane).height(height).padding(horizontal = 2.dp))
        }
        if (day == tasks.today) {
            Box(Modifier.offset(y = minuteHeight * now - 4.dp).fillMaxWidth().height(9.dp), Alignment.CenterStart) {
                Spacer(Modifier.fillMaxWidth().height(2.dp).background(colors.accent))
                Spacer(Modifier.size(9.dp).background(colors.accent, CircleShape))
            }
        }
        val preview = drag.preview
        if (preview?.day == day && preview.time != null) {
            Box(Modifier.fillMaxWidth().offset(y = minuteHeight * preview.time!!.minutes)
                .height(minuteHeight * (preview.minutes ?: 30)).background(colors.accent.copy(alpha = .13f))
                .border(2.dp, colors.accent, RoundedCornerShape(8.dp)))
        }
    }
}

@Composable
private fun TimedCard(
    app: AppState, state: LibraryState, block: TimeBlock, drag: CalendarDrag, width: Dp, height: Dp,
    past: Boolean, modifier: Modifier,
) {
    val task = block.task
    val shades = state.calendarShades(task)
    val colors = LocalStashColors.current
    val ink = (if (colors.isDark) colors.ink else shades.ink).copy(alpha = if (task.isDone || past) .65f else 1f)
    val left = LocalAppearance.current.value.checkboxLeft
    val check = height >= 48.dp && width >= 154.dp
    val length = task.schedule.minutes ?: 30
    val last = block.isContinued || task.time!!.minutes + length <= 1440
    val scale = LocalDensity.current.fontScale
    Box(modifier.clip(RoundedCornerShape(10.dp)).background(shades.calendarFill(colors))
        .calendarTask(drag, task, block).semantics {
            if (last) customActions = listOfNotNull(
                if (length > 15) CustomAccessibilityAction("Shorten by 15 minutes") {
                    app.calendarChange(task, task.rescheduled(CalendarDrop.Length(length - 15), app.taskLength))
                    true
                } else null,
                if (length <= 1410) CustomAccessibilityAction("Extend by 15 minutes") {
                    app.calendarChange(task, task.rescheduled(CalendarDrop.Length(length + 15), app.taskLength))
                    true
                } else null,
            )
            contentDescription = "${task.title}, ${task.schedule.label(LocalDate.now())}"
        }) {
        Row(Modifier.fillMaxSize(), verticalAlignment = Alignment.Top) {
            @Composable fun checkbox() = TaskCheck(task.title, task.isDone, task.priority) { app.toggleTask(task, LocalDate.now()) }
            if (check && left) checkbox()
            Column(Modifier.weight(1f).clearAndSetSemantics {}.padding(horizontal = if (width > 70.dp) 7.dp else 3.dp, vertical = 4.dp)) {
                BasicText(task.title, style = StashType.label.copy(color = ink,
                    textDecoration = if (task.isDone) TextDecoration.LineThrough else null),
                    maxLines = if (height.value >= 62 * scale) 2 else 1, overflow = TextOverflow.Ellipsis)
                if (height.value >= 44 * scale) BasicText(if (block.isContinued) "0:00" else task.time!!.label,
                    style = StashType.small.copy(color = ink, fontSize = 12.sp), maxLines = 1)
            }
            if (check && !left) checkbox()
        }
        if (last) Box(Modifier.align(Alignment.BottomCenter).widthIn(max = 52.dp).fillMaxWidth()
            .height(if (height < 40.dp) 10.dp else 17.dp).calendarSource(drag, task, block, resize = true), Alignment.BottomCenter) {
            Spacer(Modifier.padding(bottom = 3.dp).height(3.dp).width(23.dp).background(ink.copy(alpha = .5f), CircleShape))
        }
    }
}
