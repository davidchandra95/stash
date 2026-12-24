package local.stash.app

import java.time.Instant
import java.time.LocalDate
import local.stash.model.*
import org.junit.Assert.*
import org.junit.Test

class ProjectsTest {
    private val today = LocalDate.of(2026, 12, 23)
    private val now = Instant.parse("2026-12-23T08:00:00Z")
    private val project = Project(name = "Garden", tint = Tint.TEAL)
    private fun task(id: String, index: Int, started: Boolean = false) =
        TaskItem(id = id, title = id, projectId = project.id, created = now, sort = index.toDouble(), isStarted = started)
    private fun library(vararg tasks: TaskItem) = Library(LibraryState(projects = listOf(project), tasks = tasks.toList()))
    private fun Library.ids(stage: TaskStage) = state.tasksIn(project.id).filter { it.stage == stage }.map { it.id }

    @Test fun shortProjectRangesCanCrossNewYearWithoutHidingDistantYears() {
        assertEquals("2 Jan", LocalDate.of(2027, 1, 2).projectDate(today))
        assertEquals("2 Jan 2028", LocalDate.of(2028, 1, 2).projectDate(today))
        assertEquals("2 Jan 2026", LocalDate.of(2026, 1, 2).projectDate(today))
    }

    @Test fun cancelledCardsShareDoneWithoutChangingProgressOrCompletingOnReorder() {
        val skip = task("skip", 1).at(TaskStage.CANCELLED, now)
        val done = task("done", 2).at(TaskStage.DONE, now)
        val lib = library(skip, done)
        assertEquals(3, TaskStage.columns.size)
        assertEquals(1, lib.state.summaries(today).single().total)
        assertEquals(TaskStage.DONE, skip.stage.column)
        lib.placeInStage("skip", TaskStage.DONE, 1, today, now)!!
        assertEquals(listOf("done", "skip"), lib.state.tasksIn(project.id).map { it.id })
        assertTrue(lib.state.task("skip")!!.isCancelled)
        val undo = lib.placeInStage("skip", TaskStage.DOING, 0, today, now)!!
        assertTrue(lib.state.task("skip")!!.isOpen)
        undo()
        assertTrue(lib.state.task("skip")!!.isCancelled)
        assertEquals("Won't do", PhoneList.ALL.sections(lib.state, today).single().title)
    }

    @Test fun draggingAndMenuMovesUseOnlyNeighboursInTheDestination() {
        val lib = library(task("a", 1), task("b", 2, true), task("c", 3), task("d", 4, true))
        val undo = lib.placeInStage("a", TaskStage.DOING, 1, today, now)!!
        assertEquals(listOf("b", "a", "d"), lib.ids(TaskStage.DOING))
        assertEquals(listOf("c"), lib.ids(TaskStage.TO_DO))
        undo()
        assertEquals(listOf("a", "c"), lib.ids(TaskStage.TO_DO))
        assertNull(lib.placeInStage("a", TaskStage.TO_DO, 0, today, now))
        lib.placeInStage("a", TaskStage.TO_DO, 1, today, now)
        assertEquals(listOf("c", "a"), lib.ids(TaskStage.TO_DO))
        lib.placeInStage("c", TaskStage.DONE, 0, today, now)
        assertEquals(now, lib.state.task("c")!!.completed)
        lib.placeInStage("c", TaskStage.DOING, 0, today, now)
        assertEquals(listOf("c", "b", "d"), lib.ids(TaskStage.DOING))
    }

    @Test fun movingARepeatToDoneAdvancesItExactlyOnceAndUndoRestoresItsSteps() {
        val old = task("water", 1, true).copy(schedule = Schedule.of(today, repeats = TaskRepeat(TaskRepeat.Unit.DAY)),
            steps = listOf(TaskItem.Step(title = "Fill can", isDone = true)))
        val lib = library(old)
        val undo = lib.placeInStage("water", TaskStage.DONE, 0, today, now)!!
        assertEquals(today.plusDays(1), lib.state.task("water")!!.due)
        assertFalse(lib.state.task("water")!!.steps.single().isDone)
        assertEquals(1, lib.ids(TaskStage.DONE).size)
        undo()
        assertEquals(listOf(old), lib.state.tasks)
    }

    @Test fun undoDoesNotOverwriteANewerEdit() {
        val lib = library(task("a", 1))
        val undo = lib.placeInStage("a", TaskStage.DOING, 0, today, now)!!
        lib.updateTask("a") { it.copy(title = "Revised") }
        undo()
        assertEquals("Revised", lib.state.task("a")!!.title)
    }

    @Test fun notebookFiltersFollowProjectsInChildNotebooksAndUpdateImmediately() {
        val home = Notebook(name = "Home", tint = Tint.TEAL)
        val balcony = Notebook(name = "Balcony", tint = Tint.BLUE, parentId = home.id)
        val item = task("plant", 1).copy(priority = Priority.HIGH, tags = listOf("garden"), schedule = Schedule.of(today.plusDays(6)))
        val state = LibraryState(notebooks = listOf(home, balcony), projects = listOf(project.copy(notebookId = balcony.id)),
            tasks = listOf(item, item.copy(id = "late", schedule = Schedule.of(today.plusDays(7))),
                item.copy(id = "done", completed = now), item.copy(id = "low", priority = Priority.LOW),
                item.copy(id = "other", tags = emptyList()), item.copy(id = "unassigned", projectId = null)))
        val filter = TaskFilter(name = "Garden week", notebookId = home.id, priorities = listOf(Priority.MEDIUM, Priority.HIGH),
            tags = listOf("garden"), dates = listOf(TaskFilter.Date.NEXT7))
        assertEquals(listOf(item), filter.matching(state, today))
        assertTrue(filter.matching(state.copy(projects = listOf(project)), today).isEmpty())
    }

    @Test fun noteRestorationReturnsThroughAnExistingProjectOnly() {
        val note = Note(title = "Plants", content = local.stash.document.Schema.notes.emptyDocument, updated = now)
        val state = LibraryState(notes = listOf(note), projects = listOf(project))
        val route = NoteSession(Tab.Tasks, NoteScope.All, false, listOf(Reading(note.id)), project.id)
        assertEquals(route, NoteSession.read(route.encode(), state))
        assertNull(NoteSession.read(route.encode(), state.copy(projects = emptyList()))!!.projectId)
        val tasks = Page(Tab.Tasks)
        val opened = tasks.copy(projectId = project.id)
        assertEquals(Motion.Forward, opened.motionFrom(tasks, false))
        assertEquals(Motion.Back, opened.motionFrom(opened.copy(taskId = "a"), false))
    }
}
