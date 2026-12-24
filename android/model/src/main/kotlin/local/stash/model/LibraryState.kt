package local.stash.model

import java.time.LocalDate
import java.time.ZoneId

sealed interface NoteScope {
    data object All : NoteScope
    data object QuickAccess : NoteScope
    data object Trash : NoteScope
    /** Includes the notebooks inside it. */
    data class InNotebook(val id: String) : NoteScope
}
enum class NoteSort(val label: String) { EDITED("Last edited"), TITLE("Title"), PINNED("Pinned first") }
data class NoteFilter(
    val isPinned: Boolean = false,
    val hasOpenTasks: Boolean = false,
    val status: NoteStatus? = null,
    val tag: String? = null,
) {
    val isActive: Boolean get() = this != NoteFilter()
}

enum class TaskList(val label: String) {
    TODAY("Today"), NEXT7("Next 7 days"), INBOX("Inbox"), HIGH("High priority"), COMPLETED("Completed")
}
data class TaskSection(val title: String, val tasks: List<TaskItem>, val order: Order = Order.Fixed) {
    /** What dragging a task inside it changes. */
    sealed interface Order {
        /** Finished tasks stay where they are. */
        data object Fixed : Order
        /** The place in the Inbox or project. */
        data object ByHand : Order
        /** The place on a day. Tasks from other days move to it. Null is the overdue tasks, which only change places. */
        data class OnDay(val day: LocalDate?) : Order
    }
}

/** Everything the app shows. It never changes, so lists can be worked out on any thread. [Library] makes the next one. */
data class LibraryState(
    val notebooks: List<Notebook> = emptyList(),
    val notes: List<Note> = emptyList(),
    val projects: List<Project> = emptyList(),
    val tasks: List<TaskItem> = emptyList(),
    val habits: List<Habit> = emptyList(),
    /** By habit and day. Days without any are left out. */
    val checkIns: Map<String, Map<LocalDate, CheckIn>> = emptyMap(),
    /** How many notes were edited on each day. Null without storage. */
    val noteDays: Map<LocalDate, Int>? = null,
) {
    // Notebooks

    fun notebook(id: String?): Notebook? = if (id == null) null else notebooks.firstOrNull { it.id == id }
    /** Linked folders belong to another device and cannot be task destinations. */
    val taskNotebooks: List<NotebookRow> get() = notebooksInOrder.filterNot { it.notebook.isLinked }
    fun taskDestinationNotebook(id: String?): Notebook? = notebook(id)?.takeUnless { it.isLinked }
    fun taskNotebook(task: TaskItem): Notebook? = notebook(task.notebookId ?: project(task.projectId)?.notebookId)
    fun taskDestination(task: TaskItem): String =
        project(task.projectId)?.name ?: notebook(task.notebookId)?.name ?: "Inbox"
    fun children(id: String?): List<Notebook> = notebooks.filter { it.parentId == id }

    data class NotebookRow(val notebook: Notebook, val depth: Int)
    /** Every notebook, each followed by the ones inside it. */
    val notebooksInOrder: List<NotebookRow> get() {
        fun list(parent: String?, depth: Int): List<NotebookRow> =
            children(parent).flatMap { listOf(NotebookRow(it, depth)) + list(it.id, depth + 1) }
        return list(null, 0)
    }
    /** The top notebook that this one is in. */
    fun root(id: String): String {
        val path = linkedSetOf(id)
        while (true) if (!path.add(notebook(path.last())?.parentId ?: break)) break
        return path.last()
    }
    /** The notebook and everything inside it. */
    internal fun family(id: String): Set<String> {
        val found = linkedSetOf(id)
        val queue = ArrayDeque(found)
        while (queue.isNotEmpty()) children(queue.removeFirst()).filter { found.add(it.id) }.mapTo(queue) { it.id }
        return found
    }

    // Notes

    fun note(id: String): Note? = notes.firstOrNull { it.id == id }
    /** Every note outside the trash, last edited first. */
    val recentNotes: List<Note> get() = notes.filter { !it.isTrashed }.sortedByDescending { it.updated }
    val noteTags: List<String> get() = notes.filter { !it.isTrashed }.flatMap { it.tags }.distinct().sorted()

    fun notes(scope: NoteScope, filter: NoteFilter = NoteFilter(), sort: NoteSort = NoteSort.EDITED): List<Note> {
        val family = if (scope is NoteScope.InNotebook) family(scope.id) else emptySet()
        val newest = compareByDescending<Note> { it.updated }
        return notes.filter { note ->
            when (scope) {
                NoteScope.All -> !note.isTrashed
                NoteScope.QuickAccess -> !note.isTrashed && note.isQuickAccess
                NoteScope.Trash -> note.isTrashed
                is NoteScope.InNotebook -> !note.isTrashed && note.notebookIds.any { it in family }
            } && (!filter.isPinned || note.isPinned) &&
                (!filter.hasOpenTasks || (note.progress != null && note.progress.done < note.progress.total)) &&
                (filter.status == null || (note.status ?: NoteStatus.ACTIVE) == filter.status) && (filter.tag == null || filter.tag in note.tags)
        }.sortedWith(
            when (sort) {
                NoteSort.EDITED -> newest
                NoteSort.TITLE -> compareBy<Note, String>(NameOrder()) { it.displayTitle }.then(newest)
                NoteSort.PINNED -> compareByDescending<Note> { it.isPinned }.then(newest)
            },
        )
    }

    // Projects

    fun project(id: String?): Project? = if (id == null) null else projects.firstOrNull { it.id == id }
    fun summaries(today: LocalDate): List<ProjectSummary> {
        val own = tasks.groupBy { it.projectId }
        return projects.map { project ->
            val tasks = own[project.id].orEmpty()
            ProjectSummary.of(project, tasks.count { it.isDone }, tasks.count { !it.isCancelled }, today)
        }
    }
    /** A project's tasks, the open ones first. */
    fun tasksIn(projectId: String): List<TaskItem> =
        tasks.filter { it.projectId == projectId }.sortedWith(compareBy<TaskItem> { !it.isOpen }.then(byHand))

    // Tasks

    fun task(id: String?): TaskItem? = tasks.firstOrNull { it.id == id }
    val taskTags: List<String> get() = (tasks.flatMap { it.tags } + noteTags).distinct().sorted()

    fun sections(list: TaskList, today: LocalDate): List<TaskSection> {
        val sorted = tasks.sortedWith(byTime)
        val open = sorted.filter { it.isOpen }
        fun section(title: String, tasks: List<TaskItem>, order: TaskSection.Order = TaskSection.Order.Fixed): List<TaskSection> {
            if (tasks.isEmpty()) return emptyList()
            val ordered = when (order) {
                TaskSection.Order.Fixed -> tasks
                TaskSection.Order.ByHand -> tasks.sortedWith(byHand)
                is TaskSection.Order.OnDay -> arranged(tasks)
            }
            return listOf(TaskSection(title, ordered, order))
        }
        fun onDay(day: LocalDate) = section(day.name(today), open.filter { it.due == day }, TaskSection.Order.OnDay(day))
        val overdue = section("Overdue", open.filter { it.isOverdue(today) }, TaskSection.Order.OnDay(null))
        return when (list) {
            TaskList.TODAY -> overdue + onDay(today) + section("Done", sorted.filter { it.isDone && it.due == today })
            TaskList.NEXT7 -> overdue + today.following(7).flatMap(::onDay)
            TaskList.INBOX -> section("Inbox", open.filter { it.projectId == null }, TaskSection.Order.ByHand) +
                section(TaskStage.CANCELLED.label, sorted.filter { it.projectId == null && it.isCancelled })
            TaskList.HIGH -> section("High priority", open.filter { it.priority == Priority.HIGH }, TaskSection.Order.ByHand)
            TaskList.COMPLETED -> section("Completed", tasks.filter { it.isDone }.sortedByDescending { it.completed })
        }
    }
    /** All dated tasks, including completed ones, with all-day entries first on each day. */
    fun calendarTasks(): List<TaskItem> = tasks.filter { !it.isCancelled && it.due != null }.sortedWith(byTime)

    /** Open tasks to find a time for: without a date, or on a day up to today. */
    fun unplanned(today: LocalDate): List<TaskItem> = tasks.filter { task ->
        task.isOpen && task.time == null && task.due.let { it == null || it <= today }
    }.sortedWith(byTime)
    /** How many open tasks a list has. */
    fun count(list: TaskList, today: LocalDate): Int =
        if (list == TaskList.COMPLETED) 0 else sections(list, today).sumOf { section -> section.tasks.count { it.isOpen } }

    // Habits

    fun habit(id: String?): Habit? = habits.firstOrNull { it.id == id }
    fun checkIn(id: String, day: LocalDate): CheckIn = checkIns[id]?.get(day) ?: CheckIn()
    /** The habits to do on a day, those for a number of times a week included. */
    fun habitsOn(day: LocalDate): List<Habit> = habits.filter { !it.isArchived && it.isDue(day) }

    /** Without storage a note counts only on the day it was last edited. */
    fun activity(zone: ZoneId = ZoneId.systemDefault()): Activity {
        val notes = noteDays ?: notes.filter { !it.isTrashed }.groupingBy { it.updated.atZone(zone).toLocalDate() }.eachCount()
        val tasks = tasks.mapNotNull { it.completed?.atZone(zone)?.toLocalDate() }.groupingBy { it }.eachCount()
        val habits = checkIns.values.flatMap { days -> days.filterValues { it.isDone }.keys }.groupingBy { it }.eachCount()
        return Activity(
            (notes.keys + tasks.keys + habits.keys).associateWith { Activity.Counts(notes[it] ?: 0, tasks[it] ?: 0, habits[it] ?: 0) },
        )
    }

    // Search

    data class Results(
        val notes: List<Note> = emptyList(),
        val tasks: List<TaskItem> = emptyList(),
        val projects: List<Project> = emptyList(),
        val habits: List<Habit> = emptyList(),
    ) {
        val isEmpty: Boolean get() = this == Results()
    }
    /** Notes, tasks, projects and habits that have every word. Matches in titles come first. */
    fun search(query: String, limit: Int = 6): Results {
        val words = query.folded().words()
        if (words.isEmpty()) return Results(notes = recentNotes.take(limit))
        // Each word can be in another part, such as the title or a tag.
        fun has(vararg folded: String) = words.all { word -> folded.any { word in it } }
        fun List<String>.asTags() = joinToString(" ") { "#$it" }.folded()

        val found = recentNotes.filter { note ->
            has(note.searchTitle, note.searchText, note.tags.asTags(), note.notebookIds.mapNotNull { notebook(it)?.name }.joinToString(" ").folded())
        }
        return Results(
            found.sortedByDescending { has(it.searchTitle) }.take(limit),
            tasks.filter {
                has(it.title.folded(), project(it.projectId)?.name.orEmpty().folded(),
                    taskNotebook(it)?.name.orEmpty().folded(), it.tags.asTags())
            }
                .sortedWith(compareBy<TaskItem> { !it.isOpen }.then(byTime)).take(limit),
            projects.filter { has(it.name.folded()) }.take(limit),
            habits.filter { has(it.name.folded()) }.take(limit),
        )
    }

    internal companion object {
        // The newest first, so an added task appears next to where it was typed.
        private val newest = compareByDescending<TaskItem> { it.created }
        val byTime: Comparator<TaskItem> =
            compareBy<TaskItem, LocalDate?>(nullsLast()) { it.due }.thenBy(nullsFirst()) { it.time }.then(newest)
        val byHand: Comparator<TaskItem> = compareBy<TaskItem> { it.sort ?: 0.0 }.then(newest)

        /** A day someone put in order keeps that order. What came later joins on top, or by its time. */
        private fun arranged(tasks: List<TaskItem>): List<TaskItem> {
            val (placed, new) = tasks.partition { it.dayOrder != null }
            if (placed.isEmpty()) return tasks
            val result = placed.sortedBy { it.dayOrder }.toMutableList()
            for (task in new) {
                if (task.time == null) continue
                val later = result.indexOfFirst { it.time != null && byTime.compare(task, it) < 0 }
                result.add(if (later < 0) result.size else later, task)
            }
            return new.filter { it.time == null } + result
        }
    }
}
