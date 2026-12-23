package local.stash.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.abs
import kotlin.math.roundToInt

enum class CalendarView(val label: String) {
    DAY("Day"), WEEK("Week"), MONTH("Month");

    /** Every day shown. Months keep whole weeks, so they can start and end in other months. */
    fun days(date: LocalDate, firstDay: DayOfWeek): List<LocalDate> = when (this) {
        DAY -> listOf(date)
        WEEK -> date.startOfWeek(firstDay).following(7)
        MONTH -> {
            val month = YearMonth.from(date)
            val first = month.atDay(1).startOfWeek(firstDay)
            first.following(first.daysUntil(month.atEndOfMonth().startOfWeek(firstDay)) + 7)
        }
    }
    fun shifted(date: LocalDate, amount: Int, firstDay: DayOfWeek): LocalDate = when (this) {
        DAY -> date.plusDays(amount.toLong())
        WEEK -> date.startOfWeek(firstDay).plusWeeks(amount.toLong())
        MONTH -> date.withDayOfMonth(1).plusMonths(amount.toLong())
    }
}

/** The part of a task with a time that falls on one day. */
data class TimeBlock(
    val task: TaskItem,
    val day: LocalDate,
    /** Minutes from midnight. Short tasks get enough room to read. */
    val start: Int,
    val end: Int,
    /** Tasks at the same time stand next to each other in lanes. */
    val lane: Int = 0,
    val lanes: Int = 1,
) {
    /** Whether the task began the day before. */
    val isContinued: Boolean get() = day != task.due
    fun isPast(today: LocalDate, minute: Int): Boolean = day < today || (day == today && end <= minute)
}

object CalendarLayout {
    const val SNAP = 15

    fun blocks(tasks: List<TaskItem>, day: LocalDate, minimumMinutes: Int = 15): List<TimeBlock> {
        val yesterday = day.minusDays(1)
        val blocks = tasks.mapNotNull { task ->
            val time = task.time?.minutes
            if (time == null || (task.due != day && task.due != yesterday)) return@mapNotNull null
            val length = task.schedule.minutes
            val start = if (task.due == day) time else 0
            val end = time + (length ?: 1) - if (task.due == day) 0 else DAY_MINUTES
            if (end <= 0) return@mapNotNull null
            // Without an end a task fills half an hour.
            val shown = if (length == null && task.due == day) start + 30 else end
            TimeBlock(task, day, start, minOf(DAY_MINUTES, maxOf(start + minimumMinutes, shown)))
        }.sortedWith(compareBy<TimeBlock> { it.start }.thenByDescending { it.end }.thenBy { it.task.id })

        // Tasks that touch each other, directly or through others, share the width.
        val result = ArrayList<TimeBlock>()
        val group = ArrayList<TimeBlock>()
        val ends = ArrayList<Int>()
        fun finish() {
            group.mapTo(result) { it.copy(lanes = ends.size) }
            group.clear()
            ends.clear()
        }
        for (block in blocks) {
            if (ends.all { it <= block.start }) finish()
            var lane = ends.indexOfFirst { it <= block.start }
            if (lane < 0) {
                lane = ends.size
                ends += 0
            }
            ends[lane] = block.end
            group += block.copy(lane = lane)
        }
        finish()
        return result
    }

    /**
     * Where a dragged block's top lands. A move of less than half a step keeps the exact time, so changing
     * only the day never changes the time.
     */
    fun snappedTop(block: TimeBlock, grab: Double, pointer: Double): Int {
        val next = pointer - grab
        if (abs(next - block.start) < SNAP / 2.0) return block.start
        return snapped(next).coerceIn(0, DAY_MINUTES - SNAP)
    }
    fun snapped(minute: Double): Int = (minute / SNAP).roundToInt() * SNAP

    /** The start of a task whose block moves to another place, also when it is held by its part after midnight. */
    fun start(block: TimeBlock, day: LocalDate, top: Int): CalendarDrop.Time {
        val minute = block.task.time!!.minutes + top - block.start - if (block.isContinued) DAY_MINUTES else 0
        return CalendarDrop.Time(day.plusDays(Math.floorDiv(minute, DAY_MINUTES).toLong()), Math.floorMod(minute, DAY_MINUTES))
    }
}

/** Where a task lands on the calendar. */
sealed interface CalendarDrop {
    /** Another day, at the same time. */
    data class Day(val day: LocalDate) : CalendarDrop
    data class AllDay(val day: LocalDate) : CalendarDrop
    data class Time(val day: LocalDate, val minute: Int) : CalendarDrop
    /** Ends this many minutes after it starts. */
    data class Length(val minutes: Int) : CalendarDrop
}

fun TaskItem.moved(drop: CalendarDrop): TaskItem {
    fun Schedule.lasting(minutes: Int?) = Schedule.of(
        day, time,
        if (minutes == null || time == null) null else timeAt(time.minutes + minutes.coerceIn(CalendarLayout.SNAP, DAY_MINUTES)),
        repeats,
    )
    return copy(
        schedule = when (drop) {
            is CalendarDrop.Day -> Schedule.of(drop.day, time, endTime, repeats)
            is CalendarDrop.AllDay -> Schedule.of(drop.day, repeats = repeats)
            is CalendarDrop.Time -> Schedule.of(drop.day, timeAt(drop.minute), repeats = repeats).lasting(schedule.minutes)
            is CalendarDrop.Length -> schedule.lasting(drop.minutes)
        },
    )
}
