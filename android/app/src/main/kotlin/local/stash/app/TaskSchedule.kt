package local.stash.app

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.temporal.TemporalAdjusters
import local.stash.model.Schedule
import local.stash.model.TaskRepeat

internal enum class WhenPage(val title: String) {
    DATE("Date and time"), TIME("Time"), REPEAT("Repeat"), REMINDER("Reminder")
}

internal fun datePresets(today: LocalDate) = listOf(
    "Today" to today, "Tomorrow" to today.plusDays(1),
    "Weekend" to today.with(TemporalAdjusters.next(DayOfWeek.SATURDAY)),
    "Next week" to today.with(TemporalAdjusters.next(DayOfWeek.MONDAY)),
)

internal fun monthWeeks(month: YearMonth, first: DayOfWeek): List<List<LocalDate>> {
    val start = month.atDay(1).with(TemporalAdjusters.previousOrSame(first))
    return generateSequence(start) { it.plusWeeks(1) }.takeWhile { it <= month.atEndOfMonth() }
        .map { week -> (0L..6L).map(week::plusDays) }.toList()
}

internal fun Schedule.withLengthIfMissing(minutes: Int): Schedule =
    if (endTime != null || time == null) this else endingAt(time?.plusMinutes(minutes.toLong()))

internal fun Schedule.startTime(today: LocalDate, length: Int): Schedule =
    if (time == null) atTime(LocalTime.of(9, 0), today).withLengthIfMissing(length) else this

internal fun lengthLabel(minutes: Int) = when {
    minutes % 60 == 0 -> "${minutes / 60} hr"
    minutes == 90 -> "1.5 hr"
    else -> "$minutes min"
}

internal val repeatChoices = listOf(
    null to "Never", TaskRepeat(TaskRepeat.Unit.DAY) to "Every day",
    TaskRepeat(TaskRepeat.Unit.WEEK) to "Every week", TaskRepeat(TaskRepeat.Unit.MONTH) to "Every month",
    TaskRepeat(TaskRepeat.Unit.DAY, afterCompletion = true) to "After completion",
)
internal val TaskRepeat?.display: String get() = repeatChoices.firstOrNull { it.first == this }?.second ?: this?.label.orEmpty()

internal val reminderChoices = listOf(
    emptyList<Int>() to "None", listOf(0) to "When it starts", listOf(10) to "10 min before",
    listOf(30) to "30 min before", listOf(1440) to "1 day before",
)
internal val List<Int>?.reminderLabel: String get() = when {
    this == null -> "Default"
    isEmpty() -> "None"
    else -> joinToString { minutes -> reminderChoices.firstOrNull { it.first.singleOrNull() == minutes }?.second ?: "$minutes min before" }
}
