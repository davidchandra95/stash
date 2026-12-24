package local.stash.app

import java.time.*
import local.stash.model.*
import org.junit.Assert.*
import org.junit.Test

class ReminderPlanTest {
    private val now = Instant.parse("2026-12-23T08:00:00Z")
    private val day = LocalDate.parse("2026-12-23")
    private val task = RemindedTask("a", "Prints", true, ReminderMoment(now, ReminderMoment.Kind.START), listOf(0))
    private val habit = Habit("b", "Walk", Tint.BLUE, start = day.minusDays(2))
    private fun plan(at: Instant = now, pending: Set<String> = emptySet(), tasks: List<RemindedTask> = listOf(task),
        state: LibraryState = LibraryState(), change: SnoozeChange? = null, posted: Set<String> = emptySet()) =
        reminderPlan(tasks, ReminderDefaults(10), state, mapOf("b" to LocalTime.of(8, 0)), at, ZoneOffset.UTC, pending, posted, change)

    @Test fun onlyPreviouslyScheduledRemindersFireEvenAfterRestart() {
        val id = plan(now.minusSeconds(1)).waiting.single().id
        assertEquals(id, plan().recent.single().id)
        assertTrue(plan().ready.isEmpty())
        assertEquals(id, plan(now.plusSeconds(30), setOf(id)).ready.single().id)
        assertTrue(plan(now, setOf(id), listOf(task.copy(isOpen = false))).ready.isEmpty())
        assertTrue(plan(now, setOf(id), listOf(task.copy(reminders = emptyList()))).ready.isEmpty())
    }

    @Test fun defaultsAreDistinctFromExplicitAndDisabledReminders() {
        val tasks = listOf(task.copy(reminders = null), task.copy(id = "b", reminders = emptyList()),
            task.copy(id = "c", reminders = listOf(0, 30)))
        val before = plan(now.minusSeconds(3600), tasks = tasks)
        assertEquals(listOf(1800L, 600L, 0L), before.waiting.map { now.epochSecond - it.at.epochSecond })
        assertEquals(setOf("a", "c"), before.ahead)
    }

    @Test fun snoozeDoesNotMoveWorkAndCanBeCancelledReplacedOrRetired() {
        val original = plan().recent.single()
        val snooze = plan(change = SnoozeChange(original.id, 10)).waiting.single()
        assertEquals(now.plusSeconds(600), snooze.at)
        assertEquals(now, snooze.moment)
        val ids = setOf(snooze.id)
        assertTrue(plan(pending = ids, change = SnoozeChange(snooze.id, null)).waiting.isEmpty())
        assertTrue(plan(pending = ids, tasks = listOf(task.copy(reminders = emptyList()))).waiting.isEmpty())
        val moved = task.copy(moment = ReminderMoment(now.plusSeconds(3600), ReminderMoment.Kind.START))
        assertTrue(plan(pending = ids, tasks = listOf(moved)).snoozes.isEmpty())
        assertEquals(snooze, plan(snooze.at, ids).ready.single())
        val again = plan(snooze.at, posted = ids, change = SnoozeChange(snooze.id, 60))
        assertEquals(snooze.at.plusSeconds(3600), again.waiting.single().at)
    }

    @Test fun snoozingBeforeTheAlertDefersOnlyThatOffsetEvenAfterRestart() {
        val time = now.minusSeconds(1200)
        val tasks = listOf(task.copy(reminders = listOf(0, 10)))
        val first = plan(time, tasks = tasks).waiting.first()
        val postponed = plan(time, tasks = tasks, change = SnoozeChange(first.id, 10))
        assertEquals(setOf(first.id), postponed.deferred)
        assertEquals(now, postponed.snoozes.single().at)
        fun reopen(action: SnoozeChange?) = reminderPlan(tasks, ReminderDefaults(), LibraryState(), emptyMap(),
            time, ZoneOffset.UTC, postponed.waiting.map { it.id }.toSet(), emptySet(), action, postponed.deferred)
        assertEquals(postponed.waiting, reopen(null).waiting)
        assertEquals(1, plan(now, postponed.waiting.map { it.id }.toSet(), tasks).ready.size)
        assertEquals(first, reopen(SnoozeChange(postponed.snoozes.single().id, null)).waiting.first())
    }

    @Test fun habitRollsForwardWithoutOpeningAndCheckInRetiresItsSnooze() {
        val state = LibraryState(habits = listOf(habit))
        val first = plan(now.minusSeconds(1), tasks = emptyList(), state = state).waiting.single()
        val after = plan(now, setOf(first.id), emptyList(), state)
        assertEquals(first, after.ready.single())
        assertEquals(now.plusSeconds(86400), after.waiting.single().at)
        val snooze = plan(state = state, change = SnoozeChange(first.id, 1440)).snoozes.single()
        val tomorrow = plan(now.plusSeconds(86400), setOf(snooze.id, after.waiting.single().id), emptyList(), state)
        assertEquals(after.waiting.single(), tomorrow.ready.single())
        val done = state.copy(checkIns = mapOf("b" to mapOf(day to CheckIn(true))))
        assertTrue(plan(pending = setOf(snooze.id), state = done).snoozes.isEmpty())
    }

    @Test fun weeklyTargetsAndWeekdaysSkipDaysAndArchivedHabitsStayOff() {
        fun next(rule: HabitFrequency) = plan(state = LibraryState(habits = listOf(habit.copy(frequency = rule)),
            checkIns = mapOf("b" to mapOf(day.minusDays(1) to CheckIn(true))))).waiting.single().at
        assertEquals(now.plusSeconds(5 * 86400L), next(HabitFrequency.Weekly(1)))
        assertEquals(now.plusSeconds(2 * 86400L), next(HabitFrequency.Weekdays(setOf(DayOfWeek.FRIDAY))))
        assertTrue(plan(state = LibraryState(habits = listOf(habit.copy(isArchived = true)))).waiting.isEmpty())
    }
}
