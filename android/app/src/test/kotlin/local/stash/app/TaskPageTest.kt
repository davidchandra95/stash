package local.stash.app

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import local.stash.document.linkAddress
import local.stash.document.linkToTask
import local.stash.document.taskInLink
import local.stash.model.*
import org.junit.Assert.*
import org.junit.Test

class TaskPageTest {
    private val today = LocalDate.of(2026, 12, 23)
    private val now = Instant.parse("2026-12-23T08:00:00Z")

    @Test fun presetsUseTheNextSaturdayAndMondayEvenOnThoseDays() {
        val saturday = today.plusDays(3)
        val monday = today.plusDays(5)
        assertEquals(listOf(today, today.plusDays(1), saturday, monday), datePresets(today).map { it.second })
        assertEquals(saturday.plusWeeks(1), datePresets(saturday)[2].second)
        assertEquals(monday.plusWeeks(1), datePresets(monday)[3].second)
    }

    @Test fun calendarUsesWholeWeeksWithNoExtraRows() {
        for (first in listOf(DayOfWeek.MONDAY, DayOfWeek.SUNDAY)) {
            for (index in 0L..47L) {
                val month = YearMonth.of(2024, 1).plusMonths(index)
                val weeks = monthWeeks(month, first)
                assertTrue(weeks.size in 4..6)
                assertTrue(weeks.all { it.size == 7 && it.first().dayOfWeek == first && it.any { date -> date.month == month.month } })
                assertEquals((1..month.lengthOfMonth()).map(month::atDay), weeks.flatten().filter { it.month == month.month })
            }
        }
    }

    @Test fun newTimesUseDefaultsAndPreserveTypedMinutesAndRanges() {
        val first = Schedule.of().startTime(today, 90)
        assertEquals("Today, 9:00 to 10:30", first.label(today))
        val exact = Schedule.of(today, LocalTime.of(23, 17))
        assertEquals(exact, exact.startTime(today, 60))
        val overnight = exact.withLengthIfMissing(45)
        assertEquals(LocalTime.of(0, 2), overnight.endTime)
        assertEquals(overnight, overnight.withLengthIfMissing(60))
        assertEquals(45, overnight.atTime(LocalTime.of(9, 30), today).minutes)
    }

    @Test fun repeatAndReminderChoicesKeepUnusualExistingValues() {
        val after = repeatChoices.single { it.second == "After completion" }.first!!
        assertEquals(today.plusDays(1), after.next(today.minusDays(7), today)!!.day)
        assertEquals("Every 2 weeks on Mon", TaskRepeat(TaskRepeat.Unit.WEEK, 2, setOf(DayOfWeek.MONDAY)).display)
        assertEquals("Default", null.reminderLabel)
        assertEquals("None", emptyList<Int>().reminderLabel)
        assertEquals("When it starts, 17 min before", listOf(0, 17).reminderLabel)
    }

    @Test fun duplicateKeepsPropertiesButHasIndependentIdsAndOrdering() {
        val original = TaskItem(title = "Water", created = now, dayOrder = 2, sort = 3.0, reminders = listOf(10),
            steps = listOf(TaskItem.Step(title = "Fill can", isDone = true)))
        val copy = original.duplicate(now.plusSeconds(5))
        assertNotEquals(original.id, copy.id)
        assertNotEquals(original.steps.single().id, copy.steps.single().id)
        assertTrue(copy.steps.single().isDone)
        assertEquals(original.reminders, copy.reminders)
        assertNull(copy.sort)
        assertNull(copy.dayOrder)
    }

    @Test fun taskLinksAndTagsUseTheSharedFormat() {
        assertEquals("family-trip", normalizedTag(" #Family  Trip "))
        assertEquals("abc-1", taskInLink(linkAddress(linkToTask("abc-1"))!!))
        assertNull(linkAddress("stash://task/../other"))
        assertNull(taskInLink("stash://task/"))
    }
}
