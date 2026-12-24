package local.stash.model

import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as `LibraryTests.swift` and `CalendarTests.swift` in the Mac app, and what gets saved. */
class LibraryTest {
    private val tomorrow = today.plusDays(1)
    private fun List<TaskItem>.ids() = joinToString(" ") { it.id }

    @Test fun activeIncludesNotesWithNoStoredStatus() {
        val library = Library()
        val plain = library.addNote("Plain", null, now)
        val active = library.addNote("Active", null, now, NoteStatus.ACTIVE)
        val hold = library.addNote("Hold", null, now, NoteStatus.ON_HOLD)
        fun byStatus(status: NoteStatus) = library.state.notes(NoteScope.All, NoteFilter(status = status)).toSet()
        assertEquals(setOf(plain, active), byStatus(NoteStatus.ACTIVE))
        assertEquals(setOf(hold), byStatus(NoteStatus.ON_HOLD))
    }

    @Test fun opensTheSample() {
        val library = sample()
        assertEquals("A garden journal", library.recentNotes.first().title)
        assertEquals(11, library.recentNotes.size)
        assertEquals(1, library.notes(NoteScope.Trash).size)
        for (note in library.notes) {
            note.content!!.check()
            for (id in note.notebookIds) assertNotNull(library.notebook(id))
        }
        val garden = library.note("garden")!!
        assertEquals(Note.Progress(done = 1, total = 4), garden.progress)
        assertFalse("evening . Before" in garden.text)
        for (task in library.tasks) if (task.projectId != null) assertNotNull(library.project(task.projectId))
    }

    @Test fun filtersAndSortsNotes() {
        val library = sample()
        fun ids(scope: NoteScope, filter: NoteFilter = NoteFilter()) = library.notes(scope, filter).map { it.id }
        assertEquals("A notebook includes the ones inside it", listOf("garden", "letter"), ids(NoteScope.InNotebook("personal")))
        assertEquals(listOf("garden"), ids(NoteScope.InNotebook("beds")))
        assertEquals("personal", library.root("beds"))
        assertEquals(setOf("garden", "week"), ids(NoteScope.QuickAccess).toSet())
        assertEquals(listOf("garden", "small"), ids(NoteScope.All, NoteFilter(isPinned = true)))
        assertEquals(listOf("kitchen"), ids(NoteScope.All, NoteFilter(status = NoteStatus.ON_HOLD, hasOpenTasks = true)))
        assertEquals(listOf(true, true, false), library.notes(NoteScope.All, sort = NoteSort.PINNED).take(3).map { it.isPinned })
        val names = listOf("Note 10", "éclair", "Zoo", "note 9", "Echo", "Note 9b", "10 things", "9 things")
        assertEquals(listOf("9 things", "10 things", "Echo", "éclair", "note 9", "Note 9b", "Note 10", "Zoo"), names.sortedWith(NameOrder()))
    }

    @Test fun survivesNotebooksInsideEachOther() {
        val library = LibraryState(listOf(Notebook("a", "A", Tint.BLUE, "b"), Notebook("b", "B", Tint.BLUE, "a")))
        assertEquals("b", library.root("a"))
        assertTrue(library.notes(NoteScope.InNotebook("a")).isEmpty())
    }

    @Test fun groupsTasks() {
        val library = Library(sample())
        val sections = library.state.sections(TaskList.TODAY, today)
        assertEquals(listOf("Overdue", "Today"), sections.map { it.title })
        assertEquals(
            listOf("Water the tomatoes", "Send the project outline", "Call the shelf supplier", "Read one chapter"),
            sections[1].tasks.map { it.title },
        )
        assertEquals(5, library.state.count(TaskList.TODAY, today))
        assertEquals(
            listOf("Overdue", "Today", "Tomorrow", "Fri 25 Dec", "Sat 26 Dec"),
            library.state.sections(TaskList.NEXT7, today).map { it.title },
        )
        val inbox = library.state.sections(TaskList.INBOX, today).single().tasks
        assertTrue(inbox.size == 4 && inbox.none { it.projectId != null || it.isDone })
        assertEquals(3, library.state.sections(TaskList.COMPLETED, today).single().tasks.size)
        assertEquals(
            listOf("Renew the library card", "Water the tomatoes", "Find the stud finder", "Compare tile samples", "Write to the climbing rose people"),
            library.state.unplanned(today).map { it.title },
        )
        val id = sections[1].tasks[0].id
        library.updateTask(id) { it.copy(completed = now) }
        assertEquals("Done", library.state.sections(TaskList.TODAY, today).last().title)
        val removed = library.deleteTask(id)!!
        assertNull(library.state.task(id))
        library.add(removed)
        assertEquals(removed, library.state.task(id))
    }

    @Test fun ordersByHand() {
        val library = Library(LibraryState(tasks = listOf("a", "b", "c", "d").map { task(it) }))
        fun inbox() = library.state.sections(TaskList.INBOX, today).flatMap { it.tasks }.ids()
        assertEquals("a b c d", inbox())
        library.add(task("e"))
        assertEquals("A new task goes on top", "e a b c d", inbox())
        library.place("d", after = "a", before = "b")
        assertEquals("e a d b c", inbox())
        library.place("e", after = "c", before = null)
        library.place("c", after = null, before = "a")
        assertEquals("c a d b e", inbox())
        // Always into the same gap, until there is no number left between.
        repeat(200) { if (it % 2 == 0) library.place("d", "a", "b") else library.place("b", "a", "d") }
        assertEquals("c a b d e", inbox())
        library.add(task("f"))
        assertEquals("f c a b d e", inbox())
        library.add(Project("p", "P", Tint.BLUE))
        val before = library.state.task("a")!!
        library.updateTask("d") { it.copy(projectId = "p") }
        library.updateTask("a") { it.copy(projectId = "p") }
        assertEquals("A moved task goes last", "d a", library.state.tasksIn("p").ids())
        library.restore(before)
        assertEquals("Undo brings back its place", "f c a b e", inbox())
    }

    @Test fun ordersADayByHand() {
        val library = Library(
            LibraryState(tasks = listOf(task("plain", today), task("ten", today, "10:00"), task("noon", today, "12:00"), task("eight", today, "20:00"))),
        )
        fun day(title: String = "Today") = library.state.sections(TaskList.NEXT7, today).firstOrNull { it.title == title }?.tasks.orEmpty().ids()
        assertEquals("plain ten noon eight", day())
        library.arrange(listOf("eight", "ten", "plain", "noon"), today)
        assertEquals("Any order, whatever the times", "eight ten plain noon", day())
        library.add(task("eleven", today, "11:00"))
        library.add(task("new", today))
        library.updateTask("ten") { it.copy(priority = Priority.HIGH) }
        assertEquals("new eleven eight ten plain noon", day())
        library.updateTask("ten") { it.copy(schedule = Schedule.of(today, time("21:00"))) }
        assertEquals("A new time finds its own place", "new eleven eight plain noon ten", day())
        val before = library.state.task("noon")!!
        library.arrange(listOf("noon"), tomorrow)
        assertEquals("noon", day("Tomorrow"))
        assertEquals(time("12:00"), library.state.task("noon")!!.time)
        library.restore(before)
        assertEquals("new eleven eight plain noon ten", day())
        assertEquals(TaskSection.Order.OnDay(today), library.state.sections(TaskList.TODAY, today).last().order)
    }

    @Test fun reportsWhatToSave() {
        val library = Library(LibraryState(tasks = listOf(task("a", today), task("b", tomorrow))))
        val reports = ArrayList<Set<LibraryChange>>()
        library.onChange = { reports += it }
        fun changes(edit: () -> Unit): List<Set<LibraryChange>> = reports.apply { clear(); edit() }.toList()
        val a = LibraryChange.OfTask("a")
        val b = LibraryChange.OfTask("b")

        assertEquals(listOf(setOf(a)), changes { library.updateTask("a") { it.copy(title = "New") } })
        assertEquals("Nothing changed", emptyList<Any>(), changes { library.updateTask("a") { it.copy(title = "New") } })
        assertEquals("One report for the whole day", listOf(setOf(LibraryChange.DayOrder, b)), changes { library.arrange(listOf("b", "a"), today) })
        assertEquals("Already in this order", emptyList<Any>(), changes { library.arrange(listOf("b", "a"), today) })
        assertEquals(listOf(setOf(a, LibraryChange.DayOrder)), changes { library.updateTask("a") { it.copy(schedule = Schedule.of(tomorrow)) } })
        library.add(Project("p", "P", Tint.BLUE))
        library.updateTask("a") { it.copy(projectId = "p") }
        assertEquals(listOf(setOf(LibraryChange.OfProject("p"), a)), changes { library.deleteProject("p", withTasks = true) })
        library.add(Note("n", "Read", updated = now))
        assertEquals("What the storage read is saved already", listOf(emptySet<Any>()), changes { library.adoptNote("n") { it.copy(text = "Text") } })
        library.storedNotes = setOf("n")
        library.discardNote("n")
        assertNotNull("A saved note stays", library.state.note("n"))
    }

    @Test fun deletesProjects() {
        val library = Library(sample())
        val before = library.state
        val shop = before.summaries(today).first { it.project.id == "shop" }
        assertEquals(listOf(2, 6, ProjectHealth.ON_TRACK), listOf(shop.done, shop.total, shop.health))
        assertEquals(listOf(false, false, false, false, true, true), before.tasksIn("shop").map { it.isDone })
        val keep = library.deleteProject("shop", withTasks = false)!!
        assertNull(library.state.project("shop"))
        assertEquals(before.tasks.size, library.state.tasks.size)
        assertTrue(library.state.tasksIn("shop").isEmpty())
        keep()
        assertEquals(before, library.state)
        val all = library.deleteProject("beds", withTasks = true)!!
        assertEquals(before.tasks.size - 2, library.state.tasks.size)
        all()
        assertEquals(before.projects, library.state.projects)
        assertEquals(2, library.state.tasksIn("beds").size)
        assertNull(library.deleteProject("none", withTasks = true))
    }

    @Test fun bringsRepeatingTasksBack() {
        val library = Library()
        val schedule = Schedule.of(today, time("09:00"), repeats = TaskRepeat(TaskRepeat.Unit.DAY, 2))
        library.add(task("water").copy(schedule = schedule, isStarted = true, steps = listOf(TaskItem.Step(title = "Kitchen", isDone = true))))
        val done = library.complete("water", today, now)!!
        val again = library.state.task("water")!!
        assertEquals(Schedule.of(today.plusDays(2), time("09:00"), repeats = schedule.repeats), again.schedule)
        assertFalse(again.isDone || again.isStarted || again.steps[0].isDone)
        assertNotEquals("water", done.id)
        assertTrue(done.isDone && done.repeats == null && done.due == today && done.steps[0].isDone)
        assertEquals(2, library.state.tasks.size)
        assertNull("Done already", library.complete(done.id, today, now))
    }

    @Test fun movesTasksOnTheCalendar() {
        var train = task("train").copy(schedule = Schedule.of(today, time("22:00"), time("01:30")))
        assertEquals(210, train.schedule.minutes)
        val late = CalendarLayout.blocks(listOf(train), tomorrow).single()
        assertTrue(late.start == 0 && late.end == 90 && late.isContinued)
        assertTrue(!late.isPast(tomorrow, minute = 60) && late.isPast(tomorrow, minute = 90))
        fun move(drop: CalendarDrop): String {
            train = train.moved(drop)
            return train.whenLabel(today)
        }
        assertEquals("It keeps its length", "Tomorrow, 9:15 to 12:45", move(CalendarDrop.Time(tomorrow, 9 * 60 + 15)))
        assertEquals("Another day keeps the time", "Today, 9:15 to 12:45", move(CalendarDrop.Day(today)))
        assertEquals("It never gets too short to grab", "Today, 9:15 to 9:30", move(CalendarDrop.Length(3)))
        assertEquals("Tomorrow", move(CalendarDrop.AllDay(tomorrow)))
        assertEquals("Today, 10:00", move(CalendarDrop.Time(today, 600)))
        assertNull("Ending when it starts is no end", train.schedule.endingAt(time("10:00")).endTime)
    }

    @Test fun cancelledIsNeitherOpenNorFinished() {
        val cancelled = task("skip").copy(schedule = Schedule.of(today.minusDays(1)))
            .at(TaskStage.DOING, now).at(TaskStage.CANCELLED, now)
        val state = LibraryState(tasks = listOf(cancelled))
        assertFalse(cancelled.isOpen || cancelled.isDone || cancelled.isStarted || cancelled.isOverdue(today))
        assertEquals("Won't do", state.sections(TaskList.INBOX, today).single().title)
        assertEquals(0, state.count(TaskList.INBOX, today))
        assertTrue(state.sections(TaskList.TODAY, today).isEmpty())
        assertTrue(state.sections(TaskList.COMPLETED, today).isEmpty())
        assertTrue(state.unplanned(today).isEmpty() && state.calendarTasks().isEmpty())
        assertFalse(TaskFilter(name = "All", status = TaskFilter.Status.ALL).matches(cancelled, today))
        for (stage in TaskStage.entries) assertEquals(stage, cancelled.at(stage, now).stage)
    }

    @Test fun movesThroughStages() {
        val done = task("fold").at(TaskStage.DOING, now).at(TaskStage.DONE, now)
        assertTrue(done.isDone && done.isStarted)
        assertEquals("Finishing twice keeps the first time", now, done.at(TaskStage.DONE, now + Duration.ofHours(1)).completed)
        assertEquals(TaskStage.TO_DO, done.at(TaskStage.TO_DO, now).stage)
    }

    @Test fun searches() {
        val library = sample()
        fun notes(query: String) = library.search(query).notes.map { it.id }
        assertEquals("Titles come before text", "soup", notes("soup").first())
        assertEquals(listOf("soup"), notes("squash roast"))
        assertEquals(listOf("garden", "rain"), notes("#garden"))
        assertEquals("Accents and capitals don't matter", notes("garden"), notes("GÁRDEN"))
        assertTrue("Done tasks come last", library.search("workshop").tasks.last().isDone)
        assertEquals(listOf("beds", "zine"), library.search("garden").projects.map { it.id })
        assertEquals(listOf("walk"), library.search("walk").habits.map { it.id })
        assertTrue(library.search("zzz").isEmpty)
        assertEquals(library.recentNotes.take(6), library.search(" ").notes)
    }

    @Test fun findsTheClosestColor() {
        for (tint in Tint.entries) assertEquals(tint, Tint.of(tint.hex.uppercase()))
        assertEquals(Tint.BLUE, Tint.of("#0055ff"))
        for (odd in listOf("#808080", "", "blue", "#12345")) assertEquals(Tint.GREY, Tint.of(odd))
    }
}
