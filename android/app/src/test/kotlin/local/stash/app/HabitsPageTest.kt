package local.stash.app

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import local.stash.model.*
import org.junit.Assert.*
import org.junit.Test

class HabitsPageTest {
    private val today = LocalDate.of(2026, 1, 1)
    private val habit = Habit(name = "Walk", tint = Tint.TEAL, start = today.minusDays(2))
    private val now = Instant.parse("2025-12-31T18:00:00Z")
    private val zone = ZoneId.of("Asia/Jakarta")

    @Test fun sevenDayStripEndsTodayAndRespectsStartAndArchive() {
        val strip = habitWeek(today)
        assertEquals(LocalDate.of(2025, 12, 26), strip.first())
        assertEquals(today, strip.last())
        assertEquals(3, strip.count { habit.canCheck(it, today) })
        assertFalse(habit.copy(isArchived = true).canCheck(today, today))
        assertFalse(habit.canCheck(today.plusDays(1), today))
    }

    @Test fun phoneRepeatOptionsMatchSharedFrequencies() {
        assertEquals(listOf("Every day", "Weekdays", "3 times a week"), habitRepeats.map { it.label })
        val weekdays = habit.copy(frequency = habitRepeats[1])
        val weekend = today.plusDays(2)
        assertFalse(weekdays.isDue(weekend))
        assertTrue(weekdays.canCheck(weekend, weekend))
        assertEquals(HabitFrequency.Weekly(3), habitRepeats[2])
    }

    @Test fun heatMapReadsMondaysAndStopsAtTodayEvenInAPartialWeek() {
        val summary = PhoneActivity(LibraryState(), today, zone)
        val grid = summary.grid
        assertEquals(today.startOfWeek(DayOfWeek.MONDAY).minusWeeks(17), grid.at(0f, 0f))
        assertEquals(today, grid.at(.99f, .5f))
        assertNull(grid.at(.99f, .8f))
        assertNull(grid.at(-.1f, .1f))
        assertNull(grid.at(.3f, 1f))
    }

    @Test fun activityCountsRealCheckInsCompletionsAndEditsInLocalTime() {
        val task = TaskItem(title = "Coffee", created = now, completed = now)
        val note = Note(title = "Walk", updated = now)
        val state = LibraryState(
            habits = listOf(habit), checkIns = mapOf(habit.id to mapOf(
                today to CheckIn(true, "Park"), today.minusDays(1) to CheckIn(false, "Rain"))),
            tasks = listOf(task.copy(id = "open", completed = null), task),
            notes = listOf(note, note.copy(id = "trash", isTrashed = true), note.copy(id = "old", updated = now.minusSeconds(7 * 86400))),
            noteDays = mapOf(today to 1),
        )
        val summary = PhoneActivity(state, today, zone)
        assertEquals(1, summary.notesThisWeek)
        assertEquals(listOf(task), summary.finished)
        assertEquals(note, summary.written.first())
        assertEquals(Activity.Counts(1, 1, 1), summary.activity.days[today])
        assertEquals(0, summary.activity.count(today.minusDays(1), ActivitySource.ALL))
        assertEquals(4, summary.grid.levels.last())
    }

    @Test fun backFromAReopenedActivityNoteReturnsToHabits() {
        val note = Note(title = "Morning", updated = now)
        val state = LibraryState(notes = listOf(note))
        val path = NoteSession(Tab.Habits, NoteScope.All, false, listOf(Reading(note.id)))
        assertEquals(path, NoteSession.read(path.encode(), state))
        val list = Page(Tab.Habits)
        val detail = list.copy(habitId = habit.id)
        assertEquals(Motion.Forward, detail.motionFrom(list, false))
        assertEquals(Motion.Back, list.motionFrom(detail, false))
    }
}
