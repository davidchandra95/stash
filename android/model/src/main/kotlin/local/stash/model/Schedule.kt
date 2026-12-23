package local.stash.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.format.TextStyle
import java.time.temporal.ChronoUnit
import java.util.Locale

/** How a task comes back once it is completed. */
data class TaskRepeat(
    val unit: Unit,
    val interval: Int = 1,
    /** Only for weeks that don't count from completion. */
    val weekdays: Set<DayOfWeek> = emptySet(),
    /** The day a shorter month cut off, so a task on the 31st returns to the 31st after February. */
    val monthDay: Int? = null,
    /** Counts from the day it was done instead of the day it was due. */
    val afterCompletion: Boolean = false,
) {
    enum class Unit { DAY, WEEK, MONTH, YEAR }
    data class Next(val day: LocalDate, val rule: TaskRepeat)

    init {
        require(interval in 1..99) { "A repeat interval is 1 to 99, not $interval" }
    }

    /**
     * The day a task due on [day] returns to, and the rule from then on. It skips days that have passed.
     * Null past the year 9999.
     */
    fun next(day: LocalDate, today: LocalDate): Next? {
        if (afterCompletion) return step(today, 1)?.let { Next(it, copy(monthDay = null)) }
        val floor = maxOf(day, today)
        if (unit == Unit.WEEK && weekdays.isNotEmpty()) {
            val week = day.startOfWeek(DayOfWeek.MONDAY)
            return generateSequence(day.plusDays(1)) { it.plusDays(1) }
                .takeWhile { it.year <= LAST_YEAR }
                .firstOrNull {
                    ChronoUnit.WEEKS.between(week, it) % interval == 0L && it.dayOfWeek in weekdays && it > floor
                }?.let { Next(it, this) }
        }
        val monthly = unit == Unit.MONTH || unit == Unit.YEAR
        // The remembered day counts only while the date is still its cut-off form. A date moved by hand sets a new one.
        val wanted = monthDay?.takeIf { minOf(it, day.lengthOfMonth()) == day.dayOfMonth } ?: day.dayOfMonth
        val rule = if (monthly) copy(monthDay = wanted.takeIf { it > 28 }) else this
        return generateSequence(1) { it + 1 }
            .map { count -> step(day, count) }
            .takeWhile { it != null }
            .filterNotNull()
            .map { if (monthly) it.withDayOfMonth(minOf(wanted, YearMonth.from(it).lengthOfMonth())) else it }
            .firstOrNull { it > floor }
            ?.let { Next(it, rule) }
    }

    private fun step(day: LocalDate, count: Int): LocalDate? {
        val amount = interval.toLong() * count
        return when (unit) {
            Unit.DAY -> day.plusDays(amount)
            Unit.WEEK -> day.plusWeeks(amount)
            Unit.MONTH -> day.plusMonths(amount)
            Unit.YEAR -> day.plusYears(amount)
        }.takeIf { it.year <= LAST_YEAR }
    }

    /** "Every 2 weeks on Mon, Fri" or "1 month after completion". */
    val label: String
        get() {
            val name = unit.name.lowercase() + if (interval == 1) "" else "s"
            if (afterCompletion) return "$interval $name after completion"
            val every = if (interval == 1) "Every $name" else "Every $interval $name"
            if (weekdays.isEmpty()) return every
            return "$every on ${weekdays.shortNames}"
        }
}

/** "Mon, Wed". */
internal val Set<DayOfWeek>.shortNames: String
    get() = sorted().joinToString { it.getDisplayName(TextStyle.SHORT, Locale.US) }

/** When a task is due, and how it comes back. Build it with [Schedule.of], which drops parts that need a missing one. */
@ConsistentCopyVisibility
data class Schedule private constructor(
    val day: LocalDate?,
    /** Only with a day. */
    val time: LocalTime?,
    /** Only with a time. Up to a day after it, so the same time means the next day. */
    val endTime: LocalTime?,
    /** Only with a day. */
    val repeats: TaskRepeat?,
) {
    /** A task that repeats weekly on its own day moves to the new weekday. */
    fun onDay(day: LocalDate): Schedule {
        val moved = repeats?.takeIf { this.day != null && it.weekdays == setOf(this.day.dayOfWeek) }
            ?.copy(weekdays = setOf(day.dayOfWeek))
        return of(day, time, endTime, moved ?: repeats)
    }

    /** The end moves along with the start. */
    fun atTime(time: LocalTime?, today: LocalDate): Schedule {
        val end = if (time != null && this.time != null && endTime != null) {
            time.plusMinutes(ChronoUnit.MINUTES.between(this.time, endTime))
        } else null
        return of(day ?: today, time, end, repeats)
    }

    /** Ending when it starts is no end. */
    fun endingAt(endTime: LocalTime?) = of(day, time, endTime.takeIf { it != time }, repeats)

    fun repeating(repeats: TaskRepeat?, today: LocalDate) =
        of(if (repeats == null) day else day ?: today, time, endTime, repeats)

    /** Minutes until the end, which can be past midnight. Null without an end. */
    val minutes: Int?
        get() = if (time == null || endTime == null) null else (endTime.minutes - time.minutes).let { if (it > 0) it else it + DAY_MINUTES }

    /** "Today, 9:30 to 10:00" or "Fri 25 Dec". Null without a day. */
    fun label(today: LocalDate): String? = day?.let { day ->
        day.name(today) + (time?.let { ", ${it.label}" } ?: "") + (endTime?.let { " to ${it.label}" } ?: "")
    }

    companion object {
        fun of(day: LocalDate? = null, time: LocalTime? = null, endTime: LocalTime? = null, repeats: TaskRepeat? = null): Schedule {
            val start = time.takeIf { day != null }
            return Schedule(day, start, endTime.takeIf { start != null }, repeats.takeIf { day != null })
        }
    }
}
