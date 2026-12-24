package local.stash.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.ceil

enum class ActivitySource(val label: String) { ALL("All"), NOTES("Notes"), TASKS("Tasks"), HABITS("Habits") }

/** What was done on each day: notes edited, tasks completed and habits checked off. */
data class Activity(val days: Map<LocalDate, Counts> = emptyMap()) {
    data class Counts(val notes: Int = 0, val tasks: Int = 0, val habits: Int = 0) {
        fun count(source: ActivitySource): Int = when (source) {
            ActivitySource.ALL -> notes + tasks + habits
            ActivitySource.NOTES -> notes
            ActivitySource.TASKS -> tasks
            ActivitySource.HABITS -> habits
        }
    }
    fun count(day: LocalDate, source: ActivitySource): Int = days[day]?.count(source) ?: 0

    /** "3 notes edited, 2 tasks completed". */
    fun describe(day: LocalDate, source: ActivitySource): String {
        fun part(kind: ActivitySource, thing: String, verb: String): String? {
            val count = count(day, kind)
            if (count == 0 || (source != ActivitySource.ALL && source != kind)) return null
            return "$count $thing${if (count == 1) "" else "s"} $verb"
        }
        return listOfNotNull(
            part(ActivitySource.NOTES, "note", "edited"), part(ActivitySource.TASKS, "task", "completed"),
            part(ActivitySource.HABITS, "habit", "checked off"),
        ).joinToString().ifEmpty { "Nothing yet" }
    }
}

/** The last weeks as a grid, each a column that starts on Monday. */
class ActivityGrid(activity: Activity, source: ActivitySource, weeks: Int, today: LocalDate) {
    class Month(val week: Int, val name: String)

    val first: LocalDate = today.startOfWeek(DayOfWeek.MONDAY).minusWeeks(weeks - 1L)
    /** One for every day up to today: 0 for nothing, then 1 to 4 from light to dark. */
    val levels: List<Int>
    /** Where each month starts. */
    val months: List<Month>

    init {
        require(weeks > 0) { "The grid needs at least one week" }
        val counts = first.following(first.daysUntil(today) + 1).map { activity.count(it, source) }
        // Quarters of the busy days, so one heavy day doesn't wash out the rest. The busiest is always the darkest.
        val busy = counts.filter { it > 0 }.sorted()
        val cuts = if (busy.isEmpty()) emptyList() else listOf(0.25, 0.5, 0.75).map { busy[maxOf(0, ceil(busy.size * it).toInt() - 1)] }
        levels = counts.map { count ->
            when (count) {
                0 -> 0
                busy.last() -> 4
                else -> 1 + cuts.count { count > it }
            }
        }
        val starts = (0 until weeks).map { first.plusWeeks(it.toLong()) }.withIndex()
            .filter { (week, day) -> week == 0 || day.month != day.minusWeeks(1).month }
            .map { (week, day) -> Month(week, day.month.getDisplayName(TextStyle.SHORT, Locale.US)) }
        // The first month may have no room for its name.
        months = if (starts.size > 1 && starts[1].week < 3) starts.drop(1) else starts
    }
    fun day(week: Int, weekday: DayOfWeek): LocalDate? {
        val index = week * 7 + weekday.ordinal
        return if (index in levels.indices) first.plusDays(index.toLong()) else null
    }
}

data class ActivityStats(
    /** Active days in a row, up to today or yesterday. */
    val current: Int = 0,
    val longest: Int = 0,
    /** In the last year. */
    val activeDays: Int = 0,
    val busiest: Busiest? = null,
) {
    data class Busiest(val day: LocalDate, val count: Int)

    companion object {
        fun of(activity: Activity, source: ActivitySource, today: LocalDate): ActivityStats {
            val active = activity.days.keys.filter { it <= today && activity.count(it, source) > 0 }.sorted()
            var run = 0
            var longest = 0
            for ((index, day) in active.withIndex()) {
                run = if (index > 0 && active[index - 1].plusDays(1) == day) run + 1 else 1
                longest = maxOf(longest, run)
            }
            val lastYear = active.filter { it >= today.minusDays(364) }
            return ActivityStats(
                current = if (active.isNotEmpty() && active.last().daysUntil(today) <= 1) run else 0,
                longest, lastYear.size,
                lastYear.map { Busiest(it, activity.count(it, source)) }.maxByOrNull { it.count },
            )
        }
    }
}
