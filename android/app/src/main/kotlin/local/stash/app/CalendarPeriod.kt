package local.stash.app

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import local.stash.model.*

internal enum class CalendarMode(val label: String, val icon: Int) {
    DAY("Day", R.drawable.ic_square), THREE("3 days", R.drawable.ic_columns_2), WEEK("Week", R.drawable.ic_calendar),
    MONTH("Month", R.drawable.ic_layout_grid), YEAR("Year", R.drawable.ic_table), AGENDA("Agenda", R.drawable.ic_list);

    fun shift(day: LocalDate, step: Int, expanded: Boolean = false): LocalDate = when (this) {
        YEAR -> day.plusYears(step.toLong())
        MONTH -> if (expanded) day.plusWeeks(step.toLong()) else day.withDayOfMonth(1).plusMonths(step.toLong())
        WEEK -> day.plusWeeks(step.toLong())
        DAY -> day.plusDays(step.toLong())
        THREE -> day.plusDays(3L * step)
        AGENDA -> day.plusDays(14L * step)
    }.takeIf { it.year in 1..9999 } ?: day

    fun dates(day: LocalDate, first: DayOfWeek): List<LocalDate> = when (this) {
        DAY -> listOf(day)
        THREE -> List(3) { day.plusDays(it.toLong()) }
        WEEK -> CalendarView.WEEK.days(day, first)
        MONTH -> CalendarView.MONTH.days(day, first)
        AGENDA -> List(14) { day.plusDays(it.toLong()) }
        YEAR -> emptyList()
    }

    fun title(day: LocalDate, today: LocalDate): String = when (this) {
        DAY -> day.name(today)
        AGENDA -> if (day == today) "Agenda" else "Agenda · ${day.format(DateTimeFormatter.ofPattern("d MMM", Locale.US))}"
        YEAR -> day.year.toString()
        else -> day.format(DateTimeFormatter.ofPattern(if (today.year == day.year) "MMMM" else "MMMM yyyy", Locale.US))
    }
}

private val spokenDay = DateTimeFormatter.ofPattern("EEEE, MMMM d, yyyy", Locale.US)

internal fun LocalDate.calendarLabel(today: LocalDate, count: Int? = null): String {
    val date = if (this == today) "Today, ${format(spokenDay)}" else format(spokenDay)
    return when (count) {
        null -> date
        0 -> "$date, no tasks"
        1 -> "$date, 1 task"
        else -> "$date, $count tasks"
    }
}

internal class CalendarTasks(state: LibraryState, val today: LocalDate) {
    private val dated = state.calendarTasks()
    private val days = dated.groupBy { it.due }
    fun on(date: LocalDate) = days[date].orEmpty()
    val arrange = state.unplanned(today)
    fun agenda(start: LocalDate) = buildList {
        if (start == today) {
            val late = dated.filter { it.isOverdue(today) }
            if (late.isNotEmpty()) add(TaskSection("Overdue", late))
        }
        for (day in CalendarMode.AGENDA.dates(start, DayOfWeek.MONDAY)) {
            if (on(day).isNotEmpty()) add(TaskSection(day.name(today), on(day)))
        }
    }
}

internal fun AppState.calendarAdd(day: LocalDate?, schedule: Schedule? = null) {
    if (day != null && day.year !in 1..9999) return
    quickTask = QuickTask(LocalDate.now(), day, smart = smartInput, priority = taskPriority).also {
        it.destination(null, library.state.taskDestinationNotebook(defaultNotebook)?.id)
        if (schedule != null) it.schedule(schedule)
    }
}

internal fun slot(day: LocalDate, minute: Int, length: Int): Schedule {
    val start = LocalTime.MIDNIGHT.plusMinutes(minute.toLong())
    return Schedule.of(day, start, start.plusMinutes(length.toLong()))
}

/** A drag in either direction selects a range, even when the finger ends on midnight. */
internal fun drawnRange(day: LocalDate, anchor: Int, pointer: Double): Schedule {
    val end = CalendarLayout.snapped(pointer).coerceIn(0, 1440)
    val length = kotlin.math.abs(end - anchor).coerceIn(CalendarLayout.SNAP, 1440 - CalendarLayout.SNAP)
    return slot(day, minOf(anchor, end), length)
}

internal fun TaskItem.rescheduled(drop: CalendarDrop, defaultLength: Int): Schedule {
    val next = moved(drop).schedule
    // Keep the date sheet's rule for weekly tasks that repeat on just their own weekday.
    val repeat = next.day?.let { schedule.onDay(it).repeats }
    val result = Schedule.of(next.day, next.time, next.endTime, repeat)
    return if (drop is CalendarDrop.Time && time == null) result.withLengthIfMissing(defaultLength) else result
}

internal fun AppState.calendarChange(task: TaskItem, next: Schedule) {
    if (task.schedule == next || next.day?.year !in 1..9999) return
    if (library.state.task(task.id) != task) return say("This task changed. Try again.")
    if (storage.hasExtraSchedule(task.id) && (task.time != next.time || task.endTime != next.endTime || task.due == null)) {
        return say("Open Date and time to replace this task’s separate schedule.")
    }
    library.updateTask(task.id) { it.copy(schedule = next) }
    val changed = library.state.task(task.id)
    say(if (next.time == task.time && next.day == task.due) "Length updated" else "Moved to ${next.label(LocalDate.now())}") {
        if (library.state.task(task.id) == changed) library.updateTask(task.id) { it.copy(schedule = task.schedule) }
    }
}
