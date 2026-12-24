package local.stash.model

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime

/** In the order the library numbers them. */
enum class Priority(val label: String) {
    NONE("None"), LOW("Low"), MEDIUM("Medium"), HIGH("High");

    /** What to type for it, "p1" being the highest. */
    val word: String get() = "p${4 - ordinal}"
}

/** The board groups both ways of closing a task in Done. */
enum class TaskStage(val key: String, val label: String) {
    TO_DO("todo", "To do"), DOING("doing", "Doing"), DONE("done", "Done"), CANCELLED("cancelled", "Won't do");

    val column: TaskStage get() = if (this == CANCELLED) DONE else this
    companion object { val columns = listOf(TO_DO, DOING, DONE) }
}

data class TaskItem(
    val id: String = newId(),
    val title: String,
    val details: String = "",
    /** A project supplies its own notebook. */
    val projectId: String? = null,
    val priority: Priority = Priority.NONE,
    val schedule: Schedule = Schedule.of(),
    val tags: List<String> = emptyList(),
    val steps: List<Step> = emptyList(),
    val isStarted: Boolean = false,
    val completed: Instant? = null,
    val created: Instant,
    /** Its place in the Inbox or project, lowest first. Null until it is in a library. */
    val sort: Double? = null,
    /** Its place on its day once that day was put in order by hand. */
    val dayOrder: Int? = null,
    /** Minutes before the scheduled time. Null inherits defaults, empty explicitly disables reminders. */
    val reminders: List<Int>? = null,
    /** Only for direct assignments. Both IDs are null for Inbox. */
    val notebookId: String? = null,
    val isCancelled: Boolean = false,
) {
    init {
        require(projectId == null || notebookId == null)
        require(!isCancelled || (completed == null && !isStarted))
    }

    data class Step(val id: String = newId(), val title: String, val isDone: Boolean = false)

    val due: LocalDate? get() = schedule.day
    val time: LocalTime? get() = schedule.time
    val endTime: LocalTime? get() = schedule.endTime
    val repeats: TaskRepeat? get() = schedule.repeats

    val isDone: Boolean get() = completed != null
    val isOpen: Boolean get() = !isDone && !isCancelled
    val stage: TaskStage get() = when {
        isCancelled -> TaskStage.CANCELLED
        isDone -> TaskStage.DONE
        isStarted -> TaskStage.DOING
        else -> TaskStage.TO_DO
    }
    fun at(stage: TaskStage, now: Instant): TaskItem =
        if (stage == TaskStage.DONE) copy(completed = completed ?: now, isCancelled = false)
        else copy(completed = null, isStarted = stage == TaskStage.DOING, isCancelled = stage == TaskStage.CANCELLED)

    fun isOverdue(today: LocalDate): Boolean = isOpen && due != null && schedule.day!! < today
    /** "Today, 9:30 to 10:00", "Fri 25 Dec" or "No date". */
    fun whenLabel(today: LocalDate): String = schedule.label(today) ?: "No date"
}
