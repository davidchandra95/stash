package local.stash.app

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import java.time.Instant
import java.time.LocalDate
import local.stash.document.Schema
import local.stash.model.*
import org.junit.Assert.*
import org.junit.Test

class QuickTaskTest {
    private val today = LocalDate.of(2026, 12, 23)
    private val now = Instant.parse("2026-12-23T08:00:00Z")
    private fun QuickTask.enter(text: String, cursor: Int = text.length) = type(TextFieldValue(text, TextRange(cursor)))

    @Test fun homeShowsTimedTasksFirstAndKeepsFinishedOnesAtTheEnd() {
        fun item(name: String, hour: Int? = null) = TaskItem(title = name, created = now,
            schedule = Schedule.of(today, hour?.let { java.time.LocalTime.of(it, 0) }))
        val tasks = listOf(item("Whenever"), item("Done", 7).copy(completed = now), item("Later", 14),
            item("Tomorrow").copy(schedule = Schedule.of(today.plusDays(1))), item("Earlier", 9),
            item("Overdue").copy(schedule = Schedule.of(today.minusDays(1))), item("Inbox").copy(schedule = Schedule.of()))
        assertEquals(listOf("Earlier", "Later", "Whenever", "Done"), tasks.homeToday(today).map { it.title })
    }

    @Test fun mentionSuggestionsPreferOpenTasksThenPrefixes() {
        val list = listOf(
            TaskItem(title = "Plan launch", created = now),
            TaskItem(title = "Launch party", created = now, completed = now),
            TaskItem(title = "Launch plan", created = now.minusSeconds(120)),
            TaskItem(title = "Report", created = now),
        )
        assertEquals(listOf("Launch plan", "Plan launch", "Launch party"), list.suggestions(" lau ").map { it.title })
    }

    @Test fun homeOnlyPutsTaskFirstForClearDatesAndTimes() {
        assertFalse(homeTask("Watch the sun", today).suggestFirst)
        assertFalse(homeTask("We sat here", today).suggestFirst)
        assertFalse(homeTask("tomorrow", today).suggestFirst)
        assertFalse(homeTask("Plan p1 #travel", today).suggestFirst)
        assertTrue(homeTask("Ride on Sat", today).suggestFirst)
        val draft = homeTask("lunch fri 12:30-13:45 p1 #Travel", today)
        assertTrue(draft.suggestFirst)
        val task = draft.toNewTask(now)
        assertEquals("Lunch", task.title)
        assertEquals(75, task.schedule.minutes)
        assertEquals(today.plusDays(2), task.due)
        assertEquals(Priority.HIGH, task.priority)
        assertEquals(listOf("travel"), task.tags)
    }

    @Test fun dismissBeforeDeletingOnEitherSideOfAWord() {
        val form = QuickTask(today)
        form.enter("Watch Sunday")
        form.enter("Watch Sunda")
        assertEquals("Watch Sunday", form.field.text)
        assertNull(form.draft.schedule.day)
        form.enter("Watch Sunda")
        assertEquals("Watch Sunda", form.draft.title)
        form.enter("Next fri 3pm", 9)
        form.enter("Next fri pm", 9)
        assertEquals("Next fri 3pm", form.field.text)
        assertNull(form.draft.schedule.time)
        assertNotNull(form.draft.schedule.day)
    }

    @Test fun nestedNotebookAndProjectChoicesReplaceEachOtherWithoutChangingTheTitle() {
        val project = Project(name = "Tickets", tint = Tint.BLUE)
        val parent = Notebook(name = "Travel", tint = Tint.BLUE)
        val child = Notebook(name = "Tickets", tint = Tint.LIME, parentId = parent.id)
        val linked = Notebook(name = "Tickets folder", tint = Tint.BLUE, isLinked = true)
        val state = LibraryState(notebooks = listOf(parent, child, linked), projects = listOf(project))
        val form = QuickTask(today)
        form.destination(project.id, null)
        form.enter("Buy rail tomorrow #trip @tic")
        val choices = form.suggestions(state)
        assertEquals(listOf("Tickets", "Travel / Tickets"), choices.map { it.label })
        form.choose(choices.last())
        val direct = form.draft.toNewTask(now)
        assertEquals("Buy rail", direct.title)
        assertEquals(today.plusDays(1), direct.due)
        assertEquals(listOf("trip"), direct.tags)
        assertNull(direct.projectId)
        assertEquals(child.id, direct.notebookId)
        assertEquals(child.id, direct.duplicate(now).notebookId)
        assertEquals(child.id, TaskDraft.editing(direct, today).applyTo(direct).notebookId)
        form.enter("Buy rail @tic")
        form.choose(choices.first())
        assertEquals(project.id, form.draft.projectId)
        assertNull(form.draft.notebookId)
        form.destination(null, null)
        assertNull(form.draft.projectId)
        assertNull(form.draft.notebookId)
    }

    @Test fun filtersIncludeDirectAndInheritedAssignmentsAndFollowMoves() {
        val parent = Notebook(name = "Travel", tint = Tint.BLUE)
        val child = Notebook(name = "Tickets", tint = Tint.LIME, parentId = parent.id)
        val project = Project(name = "Flights", tint = Tint.PINK, notebookId = child.id)
        val direct = TaskItem(title = "Rail", notebookId = child.id, created = now)
        val inherited = TaskItem(title = "Air", projectId = project.id, created = now)
        val inbox = TaskItem(title = "Bag", created = now)
        val library = Library(LibraryState(notebooks = listOf(parent, child), projects = listOf(project),
            tasks = listOf(direct, inherited, inbox)))
        val filter = TaskFilter(name = "Trips", notebookId = parent.id)
        fun titles() = filter.matching(library.state, today).map { it.title }.toSet()
        assertEquals(setOf("Rail", "Air"), titles())
        assertEquals(setOf("Rail", "Air"), library.state.search("tickets").tasks.map { it.title }.toSet())
        assertEquals(parent.id, filter.newTask(today).notebookId)
        assertEquals("Tickets", library.state.taskDestination(direct))
        assertEquals("Flights", library.state.taskDestination(inherited))
        library.updateProject(project.id) { it.copy(notebookId = null) }
        assertEquals(setOf("Rail"), titles())
        library.updateTask(direct.id) { it.copy(notebookId = null) }
        assertTrue(titles().isEmpty())
        val restore = library.deleteProject(project.id, withTasks = false)!!
        library.updateTask(inherited.id) { it.copy(notebookId = parent.id) }
        restore()
        assertEquals(setOf("Air"), titles())
        assertNull(library.state.task(inherited.id)!!.projectId)
    }

    @Test fun choicesReplaceOnlyTheSuffixAndKeepDismissals() {
        val project = Project(name = "Garden", tint = Tint.TEAL)
        val state = LibraryState(projects = listOf(project), tasks = listOf(TaskItem(title = "Seeds", tags = listOf("work"), created = now)))
        val form = QuickTask(today)
        form.enter("Read #wo")
        form.choose(form.suggestions(state).single())
        assertEquals("Read #work ", form.field.text)
        form.enter("Read #work @ard")
        form.choose(form.suggestions(state).single())
        assertEquals("Read #work ", form.field.text)
        assertEquals(project.id, form.draft.projectId)
        assertEquals(listOf("work"), form.draft.tags)
        assertEquals(form.field.text.length, form.field.selection.start)
    }

    @Test fun smartOffLeavesTextAloneAndMenusStillWork() {
        val form = QuickTask(today, today, smart = false, priority = Priority.LOW)
        form.enter("Prepare tomorrow 2pm #work p1")
        assertTrue(form.draft.words.isEmpty())
        assertEquals(form.field.text, form.draft.title)
        assertEquals(Priority.LOW, form.draft.priority)
        assertEquals(today, form.draft.schedule.day)
        form.schedule(Schedule.of())
        form.priority(Priority.MEDIUM)
        assertNull(form.draft.schedule.day)
        assertEquals(Priority.MEDIUM, form.draft.priority)
        assertFalse(homeTask(form.field.text, today, smart = false).suggestFirst)
    }

    @Test fun phoneInboxAndAllReachTheRightTasks() {
        val inbox = TaskItem(title = "Inbox", created = now)
        val dated = inbox.copy(id = "dated", schedule = Schedule.of(today.plusDays(14)))
        val assigned = inbox.copy(id = "project", projectId = "garden")
        val done = inbox.copy(id = "done", completed = now)
        val state = LibraryState(tasks = listOf(inbox, dated, assigned, done))
        fun inList(list: PhoneList) = list.sections(state, today).flatMap { it.tasks }
        assertEquals(listOf(inbox), inList(PhoneList.INBOX))
        assertEquals(listOf(done), inList(PhoneList.DONE))
        assertEquals(listOf(inbox, dated, assigned), inList(PhoneList.ALL))
        assertTrue(inList(PhoneList.NEXT).isEmpty())
    }

    @Test fun referenceIsOneUndoableEdit() {
        val note = OpenNote(Note(title = "Test", updated = now, content = Schema.notes.emptyDocument), false) {}
        val before = note.content
        val task = TaskItem(title = "Water", created = now)
        assertTrue(note.insertTask(task))
        val content = note.content.toString()
        assertTrue(content.contains("taskReference"))
        note.editor.undo()
        assertEquals(before, note.content)
    }

    @Test fun changingTheDateKeepsTheDescriptionAndItsSelection() {
        val form = QuickTask(today)
        form.enter("Water")
        val details = TextFieldValue("Window boxes", TextRange(7, 12))
        form.details(details)
        form.schedule(Schedule.of(day = today.plusDays(1)))
        assertEquals(details, form.description)
        assertEquals(details.text, form.draft.details)
    }

    @Test fun limitsMatchStorage() {
        val form = QuickTask(today)
        form.enter("Water " + (1..21).joinToString(" ") { "#tag$it" })
        assertNotNull(form.draft.inputProblem)
        form.enter("Water")
        form.details(TextFieldValue("x".repeat(10001)))
        assertNotNull(form.draft.inputProblem)
        form.details(TextFieldValue("x".repeat(10000)))
        assertNull(form.draft.inputProblem)
    }
}
