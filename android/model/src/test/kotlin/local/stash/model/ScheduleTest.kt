package local.stash.model

import java.time.DayOfWeek.FRIDAY
import java.time.DayOfWeek.MONDAY
import java.time.DayOfWeek.SUNDAY
import java.time.DayOfWeek.THURSDAY
import java.time.LocalDate
import java.time.LocalTime
import local.stash.model.TaskRepeat.Unit.DAY
import local.stash.model.TaskRepeat.Unit.MONTH
import local.stash.model.TaskRepeat.Unit.WEEK
import local.stash.model.TaskRepeat.Unit.YEAR
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same cases as `repeat.test.ts` in the current app and `RepeatTests.swift` in the Mac app. */
class ScheduleTest {
    private fun day(text: String) = LocalDate.parse(text)
    private fun time(text: String) = LocalTime.parse(text)
    private fun next(rule: TaskRepeat, day: String, today: String = day) = rule.next(day(day), day(today))?.day?.toString()

    @Test fun followsTheSchedule() {
        assertEquals("2026-11-05", next(TaskRepeat(DAY), "2026-11-04"))
        assertEquals("2026-11-07", next(TaskRepeat(DAY, 3), "2026-11-04"))
        assertEquals("2026-11-11", next(TaskRepeat(WEEK), "2026-11-04"))
        assertEquals("Done early", "2026-11-23", next(TaskRepeat(WEEK), "2026-11-16", "2026-11-04"))
        assertEquals("Skips days that have passed", "2026-11-09", next(TaskRepeat(WEEK), "2026-10-05", "2026-11-04"))
        assertEquals("2026-11-15", next(TaskRepeat(MONTH), "2026-08-15", "2026-11-04"))
    }

    @Test fun usesTheChosenWeekdays() {
        // 2 November 2026 is a Monday.
        assertEquals("2026-11-06", next(TaskRepeat(WEEK, 1, setOf(MONDAY, FRIDAY)), "2026-11-02"))
        assertEquals("2026-11-09", next(TaskRepeat(WEEK, 1, setOf(MONDAY, FRIDAY)), "2026-11-06"))
        assertEquals("2026-11-16", next(TaskRepeat(WEEK, 2, setOf(MONDAY, FRIDAY)), "2026-11-06"))
        assertEquals("2026-11-08", next(TaskRepeat(WEEK, 2, setOf(SUNDAY)), "2026-11-02"))
    }

    @Test fun remembersTheEndOfTheMonth() {
        val first = TaskRepeat(MONTH).next(day("2027-01-31"), day("2027-01-31"))!!
        assertEquals(TaskRepeat.Next(day("2027-02-28"), TaskRepeat(MONTH, monthDay = 31)), first)
        assertEquals("2027-03-31", first.rule.next(first.day, first.day)?.day.toString())
        val moved = TaskRepeat(MONTH, monthDay = 31).next(day("2027-02-15"), day("2027-02-15"))
        assertEquals(TaskRepeat.Next(day("2027-03-15"), TaskRepeat(MONTH)), moved)
        assertEquals("2029-02-28", next(TaskRepeat(YEAR), "2028-02-29"))
        assertEquals("2032-02-29", next(TaskRepeat(YEAR, 3, monthDay = 29), "2029-02-28"))
    }

    @Test fun countsFromCompletion() {
        assertEquals("2026-11-07", next(TaskRepeat(DAY, 3, afterCompletion = true), "2026-11-01", "2026-11-04"))
        assertEquals("2026-11-11", next(TaskRepeat(WEEK, afterCompletion = true), "2026-12-25", "2026-11-04"))
        assertEquals("2027-02-28", next(TaskRepeat(MONTH, afterCompletion = true), "2026-01-01", "2027-01-31"))
    }

    @Test fun endsWithTheYear9999() {
        assertNull(next(TaskRepeat(DAY), "9999-12-31"))
        assertNull(next(TaskRepeat(WEEK, 1, setOf(MONDAY)), "9999-12-31"))
        assertNull(next(TaskRepeat(MONTH, afterCompletion = true), "9999-12-31"))
    }

    @Test fun saysWhatItDoes() {
        assertEquals("Every day", TaskRepeat(DAY).label)
        assertEquals("Every 2 weeks on Mon, Fri", TaskRepeat(WEEK, 2, setOf(FRIDAY, MONDAY)).label)
        assertEquals("1 month after completion", TaskRepeat(MONTH, afterCompletion = true).label)
    }

    @Test fun changesASchedule() {
        val monday = day("2026-11-02")
        val moved = Schedule.of(monday, time("10:00"), time("11:30"), TaskRepeat(WEEK, 1, setOf(MONDAY))).onDay(day("2026-11-05"))
        assertEquals(setOf(THURSDAY), moved.repeats?.weekdays)
        assertEquals(time("11:30"), moved.endTime)
        val late = moved.atTime(time("23:00"), monday)
        assertEquals("The length stays", time("00:30"), late.endTime)
        val untimed = late.atTime(null, monday)
        assertNull(untimed.endTime)
        assertEquals(moved.repeats, untimed.repeats)
        assertEquals(Schedule.of(), Schedule.of(null, time("10:00"), repeats = TaskRepeat(DAY)))
        assertEquals("It needs a day to come back to", monday, Schedule.of().repeating(TaskRepeat(DAY), monday).day)
    }
}
