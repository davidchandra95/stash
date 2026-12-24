package local.stash.app

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import local.stash.model.*
import org.junit.Assert.*
import org.junit.Test

class CalendarTest {
    private val today = LocalDate.of(2026, 12, 23)
    private val now = Instant.parse("2026-12-23T10:00:00Z")
    private fun task(id: String, day: LocalDate? = today, hour: Int? = null) = TaskItem(
        id = id, title = id, created = now, schedule = Schedule.of(day, hour?.let { LocalTime.of(it, 0) }),
    )

    @Test fun spokenDatesIdentifyTodayAndUseTheActualTaskCount() {
        assertEquals("Today, Wednesday, December 23, 2026", today.calendarLabel(today))
        val tomorrow = today.plusDays(1)
        assertEquals("Thursday, December 24, 2026, no tasks", tomorrow.calendarLabel(today, 0))
        assertEquals("Thursday, December 24, 2026, 1 task", tomorrow.calendarLabel(today, 1))
        assertEquals("Thursday, December 24, 2026, 2 tasks", tomorrow.calendarLabel(today, 2))
    }

    @Test fun shiftsKeepTheSelectedWeekdayAndRespectTheWeekStart() {
        val week = CalendarMode.WEEK
        assertEquals(today.minusDays(3), week.dates(today, DayOfWeek.SUNDAY).first())
        assertEquals(today.minusDays(2), week.dates(today, DayOfWeek.MONDAY).first())
        assertEquals(today.plusDays(7), week.shift(today, 1))
        assertEquals(today.minusDays(7), CalendarMode.MONTH.shift(today, -1, expanded = true))
        assertEquals(LocalDate.of(2027, 1, 1), CalendarMode.MONTH.shift(today, 1))
        assertEquals(today.plusDays(3), CalendarMode.THREE.shift(today, 1))
        assertEquals(LocalDate.of(2025, 2, 28), CalendarMode.YEAR.shift(LocalDate.of(2024, 2, 29), 1))
        assertEquals(LocalDate.of(9999, 12, 31), CalendarMode.DAY.shift(LocalDate.of(9999, 12, 31), 1))
    }

    @Test fun agendaIncludesOverdueAndTwoWeeksWithoutDuplicatingEarlierDates() {
        val late = task("late", today.minusDays(1))
        val done = task("done").copy(completed = now)
        val last = task("last", today.plusDays(13))
        val later = task("later", today.plusDays(14))
        val tasks = CalendarTasks(LibraryState(tasks = listOf(last, later, done, late, task("old", today.minusDays(1)).copy(completed = now))), today)
        assertEquals(listOf(late, done, last), tasks.agenda(today).flatMap { it.tasks })
        assertEquals(listOf(later), tasks.agenda(CalendarMode.AGENDA.shift(today, 1)).flatMap { it.tasks })
        assertEquals(1, tasks.agenda(today.minusDays(3)).flatMap { it.tasks }.count { it.id == "late" })
    }

    @Test fun arrangeAndCalendarHaveDifferentRulesForUnscheduledAndCompletedTasks() {
        val inbox = task("inbox", null)
        val all = task("all")
        val later = task("later", hour = 14)
        val early = task("early", hour = 10).copy(completed = now)
        val tasks = CalendarTasks(LibraryState(tasks = listOf(inbox, later, early, all, task("future", today.plusDays(1)))), today)
        assertEquals(listOf(all, early, later), tasks.on(today))
        assertEquals(listOf(all, inbox), tasks.arrange)
    }

    @Test fun emptyGridSupportsDrawingEitherWayAndEndingAtMidnight() {
        assertEquals(slot(today, 600, 90), drawnRange(today, 600, 688.0))
        assertEquals(slot(today, 600, 90), drawnRange(today, 690, 604.0))
        assertEquals(15, drawnRange(today, 555, 555.0).minutes)
        assertEquals(LocalTime.MIDNIGHT, drawnRange(today, 1380, 1437.0).endTime)
        assertEquals(1425, drawnRange(today, 0, 1440.0).minutes)
    }

    @Test fun movingToAGridUsesDefaultsOnceAndFollowsWeeklyRepeatRules() {
        val rule = TaskRepeat(TaskRepeat.Unit.WEEK, weekdays = setOf(today.dayOfWeek))
        val item = task("session").copy(schedule = Schedule.of(today, repeats = rule))
        val next = today.plusDays(1)
        val scheduled = item.rescheduled(CalendarDrop.Time(next, 615), 45)
        assertEquals(setOf(next.dayOfWeek), scheduled.repeats!!.weekdays)
        assertEquals(45, scheduled.minutes)
        val changed = item.copy(schedule = scheduled).rescheduled(CalendarDrop.Time(today, 705), 60)
        assertEquals(45, changed.minutes)
        assertEquals(LocalTime.of(11, 45), changed.time)
        assertEquals(rule, changed.repeats)
        assertEquals(changed.time, item.copy(schedule = changed).rescheduled(CalendarDrop.Day(next), 60).time)
    }

    @Test fun droppingOnTheWeekStripChangesOnlyTheDayAndRepeatWeekday() {
        val next = today.plusDays(2)
        val drop = CalendarDrop.Day(next)
        val rule = TaskRepeat(TaskRepeat.Unit.WEEK, weekdays = setOf(today.dayOfWeek))
        val session = task("session").copy(schedule = Schedule.of(today, LocalTime.of(10, 0), LocalTime.of(10, 45), rule))
        assertEquals(session.schedule.onDay(next), session.rescheduled(drop, 90))
        assertEquals(Schedule.of(next), task("all day").rescheduled(drop, 90))
        assertEquals(session.schedule, session.rescheduled(CalendarDrop.Day(today), 90))
    }

    @Test fun grabbingTheOvernightPartKeepsTheRealStartAndLength() {
        val trip = task("trip").copy(schedule = slot(today, 1395, 120))
        val tomorrow = today.plusDays(1)
        val part = CalendarLayout.blocks(listOf(trip), tomorrow).single()
        assertTrue(part.isContinued)
        assertEquals(trip.schedule, trip.rescheduled(CalendarLayout.start(part, tomorrow, 0), 30))
        assertEquals(slot(tomorrow, 75, 120), trip.rescheduled(CalendarLayout.start(part, tomorrow, 120), 30))
        assertEquals(slot(today, 1395, 150), trip.rescheduled(CalendarDrop.Length(150), 30))
    }
}
