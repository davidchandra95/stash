package local.stash.model

import java.time.DayOfWeek
import java.time.LocalDate

/** How often a habit is meant to happen. */
sealed interface HabitFrequency {
    data object Daily : HabitFrequency
    data class Weekdays(val days: Set<DayOfWeek>) : HabitFrequency {
        init { require(days.isNotEmpty()) { "A habit needs at least one day" } }
    }
    /** On any days of the week. */
    data class Weekly(val times: Int) : HabitFrequency {
        init { require(times in 1..7) { "A week has room for 1 to 7 times, not $times" } }
    }

    val label: String get() = when (this) {
        Daily -> "Every day"
        is Weekdays -> when (days) {
            weekend -> "Weekends"
            DayOfWeek.entries.toSet() - weekend -> "Weekdays"
            else -> days.shortNames
        }
        is Weekly -> if (times == 1) "Once a week" else "$times times a week"
    }
    private companion object {
        val weekend = setOf(DayOfWeek.SATURDAY, DayOfWeek.SUNDAY)
    }
}

data class Habit(
    val id: String = newId(),
    val name: String,
    val tint: Tint,
    val frequency: HabitFrequency = HabitFrequency.Daily,
    /** Days before it can't be checked off and don't count. */
    val start: LocalDate,
    val isArchived: Boolean = false,
) {
    /** Whether a day expects it. One for a number of times a week can be done on any day. */
    fun isDue(day: LocalDate): Boolean =
        day >= start && (frequency !is HabitFrequency.Weekdays || day.dayOfWeek in frequency.days)

    companion object {
        const val MAX_NAME = 200
        const val MAX_NOTE = 2000
    }
}

/** What happened with a habit on one day. */
data class CheckIn(val isDone: Boolean = false, val note: String = "")

/**
 * Streaks count the due days in a row, or the weeks that had enough. Today, or this week, adds to a streak
 * once it is done and doesn't break it before it is over.
 */
data class HabitStats(
    val unit: Unit = Unit.DAY,
    val current: Int = 0,
    val best: Int = 0,
    /** Every check-in so far. */
    val total: Int = 0,
    val thisWeek: Int = 0,
) {
    enum class Unit { DAY, WEEK }

    /** "3 weeks". */
    fun label(count: Int): String = "$count ${unit.name.lowercase()}${if (count == 1) "" else "s"}"

    companion object {
        fun of(habit: Habit, checkIns: Map<LocalDate, CheckIn>, today: LocalDate): HabitStats {
            val done = checkIns.filter { (day, checkIn) -> checkIn.isDone && day in habit.start..today }.keys
            val monday = today.startOfWeek(DayOfWeek.MONDAY)
            val frequency = habit.frequency
            // Whether each due day or week had enough, oldest first. The last may still be going on.
            val periods: Sequence<Pair<LocalDate, Boolean>>
            val open: LocalDate
            if (frequency is HabitFrequency.Weekly) {
                val weeks = done.groupingBy { it.startOfWeek(DayOfWeek.MONDAY) }.eachCount()
                open = monday
                periods = generateSequence(habit.start.startOfWeek(DayOfWeek.MONDAY)) { it.plusWeeks(1) }
                    .takeWhile { habit.start <= today && it <= monday }.map { it to ((weeks[it] ?: 0) >= frequency.times) }
            } else {
                open = today
                periods = generateSequence(habit.start) { it.plusDays(1) }
                    .takeWhile { it <= today }.filter(habit::isDue).map { it to (it in done) }
            }
            var run = 0
            var best = 0
            for ((period, isDone) in periods) {
                if (isDone) run++ else if (period != open) run = 0
                best = maxOf(best, run)
            }
            return HabitStats(
                if (frequency is HabitFrequency.Weekly && habit.start <= today) Unit.WEEK else Unit.DAY,
                run, best, done.size, done.count { it >= monday },
            )
        }
    }
}
