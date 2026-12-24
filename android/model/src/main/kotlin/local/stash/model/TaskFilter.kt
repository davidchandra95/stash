package local.stash.model

import java.time.LocalDate

/**
 * A list someone built from task fields. A task has to match every condition. Within one, any chosen option
 * matches, and none chosen matches anything. A port of `src/projects/filters.ts`.
 */
data class TaskFilter(
    val id: String = newId(),
    val name: String,
    /** Null is the Inbox. */
    val projects: List<String?> = emptyList(),
    val tags: List<String> = emptyList(),
    val priorities: List<Priority> = emptyList(),
    val dates: List<Date> = emptyList(),
    val status: Status = Status.OPEN,
    /** Includes direct assignments and projects in the notebook or its descendants. */
    val notebookId: String? = null,
) {
    enum class Date(val label: String) {
        OVERDUE("Overdue"), TODAY("Today"), TOMORROW("Tomorrow"), NEXT7("Next 7 days"), LATER("Later"), NONE("No date")
    }
    enum class Status(val label: String, internal val tasks: String) {
        OPEN("Open", "Open tasks"), DONE("Completed", "Completed tasks"), ALL("All", "Open and completed tasks")
    }

    fun matching(state: LibraryState, today: LocalDate): List<TaskItem> {
        val notebooks = notebookId?.let(state::family)
        val allowed = notebooks?.let { family ->
            state.projects.filter { it.notebookId in family }.mapTo(hashSetOf()) { it.id }
        }
        return state.tasks.filter {
            (notebooks == null || it.notebookId in notebooks || it.projectId in allowed.orEmpty()) && matches(it, today)
        }.sortedWith(LibraryState.byTime)
    }

    fun copied(): TaskFilter = copy(id = newId(), name = "$name copy".take(MAX_NAME))

    fun matches(task: TaskItem, today: LocalDate): Boolean =
        !task.isCancelled && (status == Status.ALL || task.isDone == (status == Status.DONE)) &&
            (projects.isEmpty() || task.projectId in projects) &&
            (tags.isEmpty() || task.tags.any { it in tags }) &&
            (priorities.isEmpty() || task.priority in priorities) &&
            (dates.isEmpty() || dates(task.due, today).any { it in dates })

    /** Next 7 days includes today and tomorrow, as the list with that name does. */
    private fun dates(due: LocalDate?, today: LocalDate): List<Date> {
        val days = today.daysUntil(due ?: return listOf(Date.NONE))
        return when {
            days < 0 -> listOf(Date.OVERDUE)
            days == 0 -> listOf(Date.TODAY, Date.NEXT7)
            days == 1 -> listOf(Date.TOMORROW, Date.NEXT7)
            days < 7 -> listOf(Date.NEXT7)
            else -> listOf(Date.LATER)
        }
    }

    /** Matching tasks: overdue, then the soonest first, then finished. */
    fun sections(tasks: List<TaskItem>, today: LocalDate): List<TaskSection> {
        val (done, open) = tasks.filter { matches(it, today) }.partition { it.isDone }
        val (overdue, toDo) = open.sortedWith(soonest).partition { it.isOverdue(today) }
        return listOf(
            TaskSection("Overdue", overdue), TaskSection("To do", toDo),
            TaskSection("Completed", done.sortedWith(compareByDescending<TaskItem> { it.completed }.then(byPlace))),
        ).filter { it.tasks.isNotEmpty() }
    }
    fun openCount(tasks: List<TaskItem>, today: LocalDate): Int = tasks.count { !it.isDone && matches(it, today) }

    /** One line about the conditions, such as "Open tasks · Launch or Inbox · #work". */
    fun describe(allProjects: List<Project>): String {
        val names = projects.mapNotNull { id -> if (id == null) "Inbox" else allProjects.firstOrNull { it.id == id }?.name }
        val parts = listOf(
            if (projects.isNotEmpty() && names.isEmpty()) "A deleted project" else names.either(),
            tags.map { "#$it" }.either(),
            priorities.map { it.label }.either().let { if (it.isEmpty()) it else "$it priority" },
            dates.map { it.label }.either(),
        ).filter { it.isNotEmpty() }
        return if (parts.isEmpty()) "${status.tasks} from every project" else (listOf(status.tasks) + parts).joinToString(" · ")
    }
    private fun List<String>.either() = joinToString(" or ")

    /** What a task added from the filter's page starts with, so it usually lands on the page. */
    fun newTask(today: LocalDate): TaskDraft {
        val due = today.takeIf { Date.TODAY in dates || Date.NEXT7 in dates }
        var draft = TaskDraft.new(today, due, projectId = projects.singleOrNull())
        if (draft.projectId == null && notebookId != null) draft = draft.withNotebook(notebookId)
        return tags.firstOrNull()?.let { draft.withTag(it, true) } ?: draft
    }

    companion object {
        const val MAX_NAME = 60
        const val MAX_FILTERS = 50

        private val byPlace = compareBy<TaskItem> { it.sort ?: 0.0 }.thenBy { it.created }
        private val soonest = compareBy<TaskItem, LocalDate?>(nullsLast()) { it.due }.thenByDescending { it.priority }.then(byPlace)
    }
}
