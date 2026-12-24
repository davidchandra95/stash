package local.stash.app

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.TextStyle
import java.util.Locale
import local.stash.model.*

internal fun LibraryState.calendarShades(task: TaskItem): Shades {
    val project = project(task.projectId)
    return (taskNotebook(task)?.tint ?: project?.tint ?: Tint.GREY).shades
}

internal fun Shades.calendarFill(colors: StashColors) =
    if (colors.isDark) lerp(colors.background, dark, .60f) else lerp(Color.White, light, .62f)

internal fun Modifier.periodSwipe(key: Any, shift: (Int) -> Unit) = pointerInput(key) {
    var distance = 0f
    detectHorizontalDragGestures(onDragStart = { distance = 0f }, onDragEnd = {
        if (kotlin.math.abs(distance) > 48.dp.toPx()) shift(if (distance < 0) 1 else -1)
    }) { change, delta -> change.consume(); distance += delta }
}

@Composable
internal fun CalendarChip(task: TaskItem, shades: Shades, modifier: Modifier, past: Boolean = false, small: Boolean = false) {
    val colors = LocalStashColors.current
    val ink = if (colors.isDark) colors.ink else shades.ink
    BasicText(task.title, modifier.background(shades.calendarFill(colors), RoundedCornerShape(5.dp))
        .padding(horizontal = 4.dp, vertical = if (small) 1.dp else 3.dp),
        StashType.label.copy(color = ink.copy(alpha = if (past || task.isDone) .60f else 1f),
            fontSize = if (small) 12.sp else 13.sp, textDecoration = if (task.isDone) TextDecoration.LineThrough else null),
        maxLines = 1, overflow = if (small) TextOverflow.Clip else TextOverflow.Ellipsis)
}

@Composable
internal fun MonthDays(
    state: LibraryState, tasks: CalendarTasks, day: LocalDate, first: DayOfWeek, expanded: Boolean, short: Boolean,
    drag: CalendarDrag, shift: (Int) -> Unit, pick: (LocalDate) -> Unit,
) {
    val colors = LocalStashColors.current
    val weeks = remember(day, first, expanded) {
        if (expanded) listOf(CalendarView.WEEK.days(day, first)) else monthWeeks(YearMonth.from(day), first)
    }
    val scale = LocalDensity.current.fontScale
    Column(Modifier.fillMaxWidth().padding(horizontal = 6.dp).padding(bottom = 6.dp).periodSwipe(drag, shift)) {
        Row(Modifier.padding(bottom = 4.dp)) {
            for (date in weeks.first()) BasicText(date.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.US),
                Modifier.weight(1f), StashType.calendarWeekday.copy(color = colors.secondary, textAlign = TextAlign.Center), maxLines = 1)
        }
        val space = if (expanded) Modifier.height(if (short) 46.dp else 62.dp) else Modifier.weight(1f)
        BoxWithConstraints(space.fillMaxWidth()) {
            val height = (maxHeight.value - 2 * (weeks.size - 1)) / weeks.size
            val compact = short && height < 56
            val number = minOf(27 * scale, if (compact) height - 6 else if (expanded) height - 21 else height - 3).coerceAtLeast(12f)
            val capacity = if (expanded) 0 else ((height - number - 6) / (16 * scale + 4)).toInt().coerceIn(0, 3)
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                for (week in weeks) Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    for (date in week) key(date) {
                        val today = date == tasks.today
                        val selectedDay = expanded && day == date
                        val outside = !expanded && day.month != date.month
                        val entries = tasks.on(date)
                        val shape = RoundedCornerShape(12.dp)
                        val outline = when {
                            drag.over == date -> colors.accent
                            selectedDay -> colors.ink
                            else -> Color.Transparent
                        }
                        Box(Modifier.weight(1f).fillMaxHeight().clip(shape)
                            .background(if (outside) Color.Transparent else colors.fill)
                            .border(2.dp, outline, shape).calendarDay(drag, date)
                            .clickable(enabled = date.year in 1..9999, role = Role.Button) { pick(date) }
                            .clearAndSetSemantics {
                                contentDescription = date.calendarLabel(tasks.today, entries.size)
                                selected = selectedDay
                                role = Role.Button
                                onClick { pick(date); true }
                            }.padding(horizontal = 2.dp, vertical = if (height < 44) 1.dp else 3.dp), Alignment.TopCenter) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Box(Modifier.size(number.dp).background(if (today) colors.ink else Color.Transparent, CircleShape),
                                    Alignment.Center) {
                                    BasicText(date.dayOfMonth.toString(), style = StashType.calendarDay(today || selectedDay).copy(
                                        color = if (today) colors.background else if (outside) colors.secondary else colors.ink,
                                        fontSize = minOf(15f, number * .64f / scale).sp), maxLines = 1)
                                }
                                if (capacity > 0) {
                                    val count = if (entries.size <= capacity) entries.size else (capacity - 1).coerceAtLeast(0)
                                    for (task in entries.take(count)) CalendarChip(task, state.calendarShades(task),
                                        Modifier.fillMaxWidth().calendarSource(drag, task), date < tasks.today, small = true)
                                    if (entries.size > count) BasicText("+${entries.size - count}", style = StashType.label.copy(
                                        color = colors.secondary, fontSize = 12.sp), maxLines = 1)
                                }
                            }
                            if (capacity == 0 && entries.isNotEmpty()) {
                                val dots = if (compact) Modifier.align(Alignment.CenterEnd).padding(end = 5.dp)
                                    else Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp)
                                Row(dots, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                                    for (task in entries.take(3)) Spacer(Modifier.size(if (compact) 5.dp else 7.dp)
                                        .background(state.calendarShades(task).middle, CircleShape))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun CalendarYear(tasks: CalendarTasks, day: LocalDate, first: DayOfWeek, pick: (LocalDate) -> Unit) {
    val colors = LocalStashColors.current
    val scale = LocalDensity.current.fontScale
    val scroll = rememberTabGrid(day.monthValue - 1)
    LazyVerticalGrid(GridCells.Adaptive((154 * scale).dp), Modifier.fillMaxSize(), state = scroll,
        horizontalArrangement = Arrangement.spacedBy(18.dp), verticalArrangement = Arrangement.spacedBy(20.dp),
        contentPadding = PaddingValues(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 100.dp)) {
        items(12) { index ->
            val month = YearMonth.of(day.year, index + 1)
            val weeks = remember(month, first) { monthWeeks(month, first) }
            Column(Modifier.clip(RoundedCornerShape(9.dp)).clickable(role = Role.Button) { pick(month.atDay(1)) }
                .clearAndSetSemantics {
                    contentDescription = month.month.getDisplayName(TextStyle.FULL, Locale.US)
                    role = Role.Button
                    onClick { pick(month.atDay(1)); true }
                }) {
                BasicText(month.month.getDisplayName(TextStyle.FULL, Locale.US), Modifier.padding(bottom = 5.dp),
                    StashType.button.copy(color = colors.ink, fontWeight = FontWeight.Bold))
                for (week in weeks) Row {
                    for (date in week) {
                        val today = date == tasks.today
                        val busy = tasks.on(date).isNotEmpty()
                        Box(Modifier.weight(1f).height((21 * scale).dp), Alignment.Center) {
                            if (date.month == month.month) BasicText(date.dayOfMonth.toString(), Modifier.fillMaxSize()
                                .background(if (today) colors.ink else Color.Transparent, RoundedCornerShape(9.dp)),
                                StashType.small.copy(fontSize = 12.sp, lineHeight = 21.sp, textAlign = TextAlign.Center,
                                    fontWeight = if (busy || today) FontWeight.ExtraBold else FontWeight.Normal,
                                    color = if (today) colors.background else if (busy) colors.accent else colors.ink))
                        }
                    }
                }
            }
        }
    }
}
