package local.stash.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import java.util.Locale

/** The library stores dates as YYYY-MM-DD, so there is no room for later years. */
internal const val LAST_YEAR = 9999
internal const val DAY_MINUTES = 1440

/** Null when there is no such date. */
internal fun dayOf(year: Int, month: Int, day: Int): LocalDate? =
    if (year in 1..LAST_YEAR && month in 1..12 && day in 1..YearMonth.of(year, month).lengthOfMonth()) {
        LocalDate.of(year, month, day)
    } else null

internal fun LocalDate.daysUntil(other: LocalDate): Int = ChronoUnit.DAYS.between(this, other).toInt()
fun LocalDate.startOfWeek(firstDay: DayOfWeek): LocalDate = with(TemporalAdjusters.previousOrSame(firstDay))
internal fun LocalDate.following(count: Int): List<LocalDate> = (0L until count).map(::plusDays)

private fun format(pattern: String) = DateTimeFormatter.ofPattern(pattern, Locale.US)
private val thisYear = format("EEE d MMM")
private val otherYear = format("d MMM yyyy")

/** "Today", "Tomorrow", "Yesterday" or "Fri 25 Dec". */
fun LocalDate.name(today: LocalDate): String = when (today.daysUntil(this)) {
    0 -> "Today"
    1 -> "Tomorrow"
    -1 -> "Yesterday"
    else -> format(if (year == today.year) thisYear else otherYear)
}

val LocalTime.minutes: Int get() = hour * 60 + minute
/** The time this many minutes after midnight, going around the clock. */
internal fun timeAt(minutes: Int): LocalTime = LocalTime.MIDNIGHT.plusMinutes(minutes.toLong())

private val time = format("H:mm")
/** As shown in lists: "9:30". */
val LocalTime.label: String get() = format(time)
