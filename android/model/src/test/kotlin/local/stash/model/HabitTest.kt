package local.stash.model

import java.time.DayOfWeek
import java.time.DayOfWeek.FRIDAY
import java.time.DayOfWeek.MONDAY
import java.time.DayOfWeek.SATURDAY
import java.time.DayOfWeek.SUNDAY
import java.time.DayOfWeek.THURSDAY
import java.time.DayOfWeek.WEDNESDAY
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as `habits/model.test.ts` and `activity/model.test.ts` in the current app. */
class HabitTest {
    private fun habit(frequency: HabitFrequency = HabitFrequency.Daily, from: String = "2026-10-01") =
        Habit("h", "Read", Tint.TEAL, frequency, day(from))
    private fun stats(habit: Habit, days: List<String>, today: String) =
        HabitStats.of(habit, days.associate { day(it) to CheckIn(true) }, day(today))

    @Test fun describesFrequencies() {
        fun on(vararg days: DayOfWeek) = HabitFrequency.Weekdays(days.toSet()).label
        assertEquals("Every day", HabitFrequency.Daily.label)
        assertEquals("Weekdays", on(FRIDAY, MONDAY, DayOfWeek.TUESDAY, WEDNESDAY, THURSDAY))
        assertEquals("Weekends", on(SUNDAY, SATURDAY))
        assertEquals("Mon, Wed", on(WEDNESDAY, MONDAY))
        assertEquals(listOf("Once a week", "3 times a week"), listOf(1, 3).map { HabitFrequency.Weekly(it).label })
    }
    @Test fun isDueOnItsDays() {
        val some = habit(HabitFrequency.Weekdays(setOf(MONDAY, WEDNESDAY)))
        assertEquals(listOf(true, false, true), listOf("2026-11-02", "2026-11-03", "2026-11-04").map { some.isDue(day(it)) })
        assertTrue(!habit(from = "2026-11-05").isDue(day("2026-11-04")))
    }
    @Test fun countsDaysInARow() {
        val days = listOf("2026-11-01", "2026-11-02", "2026-11-04", "2026-11-05", "2026-11-06")
        assertEquals("Today isn't over yet", HabitStats(current = 3, best = 3, total = 5, thisWeek = 4), stats(habit(), days, "2026-11-07"))
        assertEquals(4, stats(habit(), days + "2026-11-07", "2026-11-07").current)
        assertEquals("A missed day breaks it", 0, stats(habit(), days, "2026-11-08").current)
        val later = stats(habit(from = "2026-11-05"), days, "2026-11-07")
        assertEquals("Days before the start don't count", 2 to 2, later.current to later.total)
        assertEquals(0, stats(habit(), listOf("2026-11-09"), "2026-11-07").total)
        assertEquals(HabitStats(), stats(habit(from = "2026-12-01"), emptyList(), "2026-11-07"))
    }
    @Test fun skipsDaysThatAreNotDue() {
        val some = habit(HabitFrequency.Weekdays(setOf(MONDAY, WEDNESDAY, FRIDAY)), "2026-10-30")
        val days = listOf("2026-10-30", "2026-11-02", "2026-11-04", "2026-11-06")
        assertEquals(listOf(4, 4, 0), listOf("2026-11-08", "2026-11-09", "2026-11-12").map { stats(some, days, it).current })
        assertEquals(4, stats(some, days, "2026-11-12").best)
    }
    @Test fun countsWeeksThatHadEnough() {
        val twice = habit(HabitFrequency.Weekly(2), "2026-10-19")
        val days = listOf("2026-10-20", "2026-10-22", "2026-10-27", "2026-10-30", "2026-11-03")
        assertEquals(HabitStats(HabitStats.Unit.WEEK, current = 2, best = 2, total = 5, thisWeek = 1), stats(twice, days, "2026-11-05"))
        val met = stats(twice, days + "2026-11-05", "2026-11-05")
        assertEquals(HabitStats(HabitStats.Unit.WEEK, current = 3, best = 3, total = 6, thisWeek = 2), met)
        assertEquals("3 weeks", met.label(met.best))
        assertEquals(0, stats(twice, days, "2026-11-10").current)
    }
    @Test fun logLimitPreservesCompleteUnicodeCharacters() {
        val item = habit(from = "2026-11-01")
        val library = Library(LibraryState(habits = listOf(item)))
        val text = "a".repeat(Habit.MAX_NOTE - 1) + "🌱"
        library.setCheckIn(item.id, item.start, item.start) { CheckIn(true, text + "more") }
        assertEquals(text, library.state.checkIn(item.id, item.start).note)
    }

    @Test fun keepsCheckIns() {
        val library = Library(LibraryState(habits = listOf(habit(from = "2026-11-01"))))
        val today = day("2026-11-05")
        fun set(text: String, edit: (CheckIn) -> CheckIn) = library.setCheckIn("h", day(text), today, edit)
        set("2026-11-04") { it.copy(isDone = true) }
        set("2026-11-04") { it.copy(note = "Chapter 3") }
        assertEquals(CheckIn(true, "Chapter 3"), library.state.checkIn("h", day("2026-11-04")))
        for (text in listOf("2026-11-06", "2026-10-31", "2026-11-03")) set(text) { it.copy(isDone = true) }
        set("2026-11-03") { it.copy(isDone = false) }
        assertEquals("Not after today, before the start, or once nothing is left", 1, library.state.checkIns["h"]?.size)
        val before = library.state
        val restore = library.deleteHabit("h")!!
        assertTrue(library.state.habits.isEmpty() && library.state.checkIns.isEmpty())
        restore()
        assertEquals(before, library.state)
        library.updateHabit("h") { it.copy(isArchived = true) }
        set("2026-11-05") { it.copy(isDone = true) }
        assertTrue("Archived habits rest", !library.state.checkIn("h", today).isDone && library.state.habitsOn(today).isEmpty())
    }
    @Test fun readsTheActivity() {
        val today = day("2026-11-05")
        val activity = Activity(
            mapOf("2026-11-05" to 1, "2026-11-04" to 2, "2026-11-03" to 9, "2026-11-01" to 3, "2025-01-01" to 20)
                .map { (text, count) -> day(text) to Activity.Counts(tasks = 1, habits = count - 1) }.toMap(),
        )
        assertEquals(
            ActivityStats(3, 3, 4, ActivityStats.Busiest(day("2026-11-03"), 9)), ActivityStats.of(activity, ActivitySource.ALL, today),
        )
        assertEquals("Yesterday still counts", 2, ActivityStats.of(activity, ActivitySource.HABITS, today).current)
        assertEquals(ActivityStats(), ActivityStats.of(activity, ActivitySource.NOTES, today))
        val grid = ActivityGrid(activity, ActivitySource.ALL, weeks = 53, today)
        assertEquals(MONDAY, grid.first.dayOfWeek)
        assertEquals(52 * 7 + 4, grid.levels.size)
        assertEquals(listOf(0, 4, 2, 1), grid.levels.takeLast(4).let { listOf(it[0], it[1], it[2], it[3]) })
        assertEquals(today, grid.day(52, THURSDAY))
        assertNull(grid.day(52, FRIDAY))
        assertTrue(grid.months.size >= 12)
        assertEquals("1 task completed, 1 habit checked off", activity.describe(day("2026-11-04"), ActivitySource.ALL))
        assertEquals("Nothing yet", activity.describe(day("2026-11-02"), ActivitySource.ALL))
    }
    @Test fun countsWhatTheLibraryHolds() {
        val library = sample()
        val activity = library.activity()
        assertEquals(5 to 1, library.habits.size to library.habits.count { it.isArchived })
        assertEquals(library.habits.count { library.checkIn(it.id, today).isDone }, activity.count(today, ActivitySource.HABITS))
        assertTrue(ActivityStats.of(activity, ActivitySource.ALL, today).activeDays > 60)
    }
}
