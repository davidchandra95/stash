package local.stash.model

import local.stash.document.Span
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as `LibraryTests.swift` in the Mac app. */
class TaskDraftTest {
    private val tomorrow = today.plusDays(1)
    private val empty = TaskDraft.new(today)

    @Test fun understandsTaskText() {
        val form = empty.withText("Submit travel form by next Wed p1 #work")
        assertEquals("Submit travel form", form.title)
        assertEquals("Wed 30 Dec", form.whenLabel)
        assertEquals(Priority.HIGH to listOf("work"), form.priority to form.tags)
        assertEquals("A time alone means today", "Today, 15:00", empty.withText("Call the plumber 3pm").whenLabel)
        assertEquals("Tomorrow, 12:30 to 13:45", empty.withText("Lunch tomorrow 12:30-13:45").whenLabel)
        assertEquals("A task always has a title", "tomorrow", empty.withText("tomorrow").title)
        assertEquals("The last one counts", listOf("!!2"), empty.withText("p4 !!2").words.map { it.text })
        assertEquals("Emoji stay whole", "🙂".repeat(50), empty.withText("#" + "🙂".repeat(60)).tags.single())
    }

    @Test fun keepsDismissedWordsAsText() {
        var draft = empty.withText("Watch Sunday today")
        assertEquals(today, draft.schedule.day)
        draft = draft.dismiss(draft.words.last())
        assertEquals("The date before it counts instead", day("2026-12-27"), draft.schedule.day)
        draft = draft.dismiss(draft.words.last())
        assertEquals(null to "Watch Sunday today", draft.schedule.day to draft.title)
        // One change at a time, as when typing.
        draft = draft.withText("Please Watch Sunday today").withText("Please Watch Sunday today at noon")
        assertNull("It stays text when words around it change", draft.schedule.day)
        assertEquals(tomorrow, draft.withText("Please Watch Sunday today at noon tomorrow").schedule.day)
    }

    @Test fun combinesMenusAndText() {
        var draft = TaskDraft.new(today, due = today).withText("Pay rent on friday 9am")
            .withSchedule(Schedule.of(day("2027-01-02"), time("08:00")))
        assertEquals("Pay rent ", draft.text)
        assertEquals("2 Jan 2027, 8:00", draft.whenLabel)
        draft = draft.withText("Pay rent tomorrow")
        assertEquals("Words typed later win", tomorrow, draft.schedule.day)
        assertEquals(Schedule.of(), draft.withSchedule(Schedule.of()).schedule)
        draft = draft.withText("Pay rent p2").withPriority(Priority.NONE)
        assertEquals(Priority.NONE to "Pay rent", draft.priority to draft.title)
        val edit = draft.withText("Pay @wor now").replace(Span(4, 8))
        assertEquals(4 to "Pay now", edit.cursor to edit.draft.text)
    }

    @Test fun editsATaskAsText() {
        val task = TaskItem(
            "x", "Read p1 of the Sunday paper #news today", "Twice", "beds", Priority.LOW,
            Schedule.of(today, time("09:00"), time("10:30")), listOf("home"), created = now,
        )
        var draft = TaskDraft.editing(task, today)
        assertEquals("Opening and saving changes nothing", task, draft.applyTo(task))
        draft = draft.withText(task.title + " tomorrow p2 #errands")
        assertEquals(
            task.copy(priority = Priority.MEDIUM, schedule = Schedule.of(tomorrow, time("09:00"), time("10:30")), tags = listOf("home", "errands")),
            draft.applyTo(task),
        )
        draft = draft.withTag("home", false).withTag("errands", false)
        assertTrue(draft.tags.isEmpty() && "#errands" !in draft.text && "#news" in draft.text)
        draft = draft.withTag("garden", true).withSchedule(draft.schedule.onDay(today))
        assertEquals(listOf("garden"), draft.tags)
        assertEquals("Today, 9:00 to 10:30", draft.whenLabel)
        draft = draft.withSchedule(draft.schedule.atTime(time("11:00"), today))
        assertEquals("The end moves along", "Today, 11:00 to 12:30", draft.whenLabel)
        assertNull(draft.withSchedule(Schedule.of()).whenLabel)
    }
}
