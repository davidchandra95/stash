package local.stash.model

import java.time.Instant
import java.time.LocalDate
import local.stash.document.Schema

/** Something in the library that was added, changed or removed. */
sealed interface LibraryChange {
    data object Notebooks : LibraryChange
    data class OfNote(val id: String) : LibraryChange
    data class OfProject(val id: String) : LibraryChange
    data class OfTask(val id: String) : LibraryChange
    data class OfHabit(val id: String) : LibraryChange
    data class OfCheckIn(val habitId: String, val day: LocalDate) : LibraryChange
    /** The places of tasks on their days. */
    data object DayOrder : LibraryChange
}

/**
 * Makes every change to what the app shows. Use it from one thread. Each change is reported once, so that
 * the storage can save it. Without storage nothing is kept.
 */
class Library(state: LibraryState = LibraryState()) {
    var state: LibraryState = numbered(state)
        private set

    /** Called after each new [state] with what has to be saved, which is nothing when it came from the storage. */
    var onChange: ((Set<LibraryChange>) -> Unit)? = null
    /** Notes that are in the library file. */
    var storedNotes: Set<String> = emptySet()

    private fun change(new: LibraryState, vararg changes: LibraryChange) = change(new, changes.toSet())
    private fun change(new: LibraryState, changes: Set<LibraryChange>) {
        state = new
        onChange?.invoke(changes)
    }
    /** Shows what a library file holds. */
    fun load(state: LibraryState, storedNotes: Set<String>) {
        this.storedNotes = storedNotes
        change(numbered(state))
    }

    // Notebooks

    fun add(notebook: Notebook) = change(state.copy(notebooks = state.notebooks + notebook), LibraryChange.Notebooks)

    fun updateNotebook(id: String, edit: (Notebook) -> Notebook) {
        state.notebooks.changed({ it.id == id }, edit)?.let { change(state.copy(notebooks = it), LibraryChange.Notebooks) }
    }

    // Notes

    fun addNote(title: String = "", notebookId: String?, now: Instant, status: NoteStatus? = null): Note {
        val note = Note(title = title, status = status, notebookIds = listOfNotNull(notebookId), updated = now)
            .withContent(Schema.notes.emptyDocument)
        add(note)
        return note
    }
    fun add(note: Note) = change(state.copy(notes = state.notes + note), LibraryChange.OfNote(note.id))
    fun updateNote(id: String, edit: (Note) -> Note) {
        state.notes.changed({ it.id == id }, edit)?.let { change(state.copy(notes = it), LibraryChange.OfNote(id)) }
    }
    /** What the storage read or worked out. It is saved already. */
    fun adoptNote(id: String, edit: (Note) -> Note) {
        state.notes.changed({ it.id == id }, edit)?.let { change(state.copy(notes = it)) }
    }
    /** Removes a new note that nothing was written in. One that was saved before stays. */
    fun discardNote(id: String) {
        if (id !in storedNotes) change(state.copy(notes = state.notes.filter { it.id != id }))
    }

    // Projects

    fun add(project: Project) = change(state.copy(projects = state.projects + project), LibraryChange.OfProject(project.id))
    fun updateProject(id: String, edit: (Project) -> Project) {
        state.projects.changed({ it.id == id }, edit)?.let { change(state.copy(projects = it), LibraryChange.OfProject(id)) }
    }
    /** Its tasks go along, or back to the Inbox. Returns what brings everything back. */
    fun deleteProject(id: String, withTasks: Boolean): (() -> Unit)? {
        val project = state.project(id) ?: return null
        val index = state.projects.indexOf(project)
        val own = state.tasks.filter { it.projectId == id }
        val ids = own.map { it.id }.toSet()
        val changes = ids.map { LibraryChange.OfTask(it) }.toSet() + LibraryChange.OfProject(id)
        val tasks = if (withTasks) state.tasks - own.toSet() else {
            state.tasks.map { if (it.id in ids) it.copy(projectId = null) else it }
        }
        change(state.copy(projects = state.projects - project, tasks = tasks), changes)
        return {
            val restored = if (withTasks) state.tasks + own else {
                state.tasks.map { if (it.id in ids && it.projectId == null && it.notebookId == null) it.copy(projectId = id) else it }
            }
            change(state.copy(projects = state.projects.inserting(project, index), tasks = restored), changes)
        }
    }

    // Tasks

    private fun last() = (state.tasks.mapNotNull { it.sort }.maxOrNull() ?: 0.0) + 1

    /** A new task goes on top. */
    fun add(task: TaskItem) {
        val placed = if (task.sort != null) task else task.copy(sort = (state.tasks.mapNotNull { it.sort }.minOrNull() ?: 0.0) - 1)
        change(state.copy(tasks = state.tasks + placed), changes(null, placed))
    }
    fun updateTask(id: String, edit: (TaskItem) -> TaskItem) {
        val old = state.task(id) ?: return
        var task = edit(old)
        // Somewhere else it has no place yet: last in a project, and by its time on a day.
        if (task.projectId != old.projectId || task.notebookId != old.notebookId) task = task.copy(sort = last())
        if (task.due != old.due || task.time != old.time) task = task.copy(dayOrder = null)
        restore(task)
    }
    /** Brings back a task exactly as it was, its place included. */
    fun restore(task: TaskItem) {
        val old = state.task(task.id) ?: return
        state.tasks.changed({ it.id == task.id }) { task }?.let { change(state.copy(tasks = it), changes(old, task)) }
    }
    private fun changes(old: TaskItem?, new: TaskItem): Set<LibraryChange> = buildSet {
        if (old?.dayOrder != new.dayOrder) add(LibraryChange.DayOrder)
        if (old?.copy(dayOrder = new.dayOrder) != new) add(LibraryChange.OfTask(new.id))
    }
    /**
     * Marks a task done. One that repeats moves to its next day instead and leaves a done copy behind.
     * Returns the copy.
     */
    fun complete(id: String, today: LocalDate, now: Instant): TaskItem? {
        val task = state.task(id) ?: return null
        if (task.isDone) return null
        val next = task.repeats?.next(task.due ?: today, today)
        if (next == null) {
            updateTask(id) { it.at(TaskStage.DONE, now) }
            return null
        }
        val schedule = task.schedule
        val done = task.at(TaskStage.DONE, now).copy(
            id = newId(), schedule = Schedule.of(schedule.day, schedule.time, schedule.endTime),
        )
        val again = task.at(TaskStage.TO_DO, now).copy(
            schedule = Schedule.of(next.day, schedule.time, schedule.endTime, next.rule), dayOrder = null,
            steps = task.steps.map { it.copy(isDone = false) },
        )
        val tasks = state.tasks.map { if (it.id == id) again else it } + done
        change(state.copy(tasks = tasks), changes(task, again) + changes(null, done))
        return done
    }
    /** Puts a task between two others of its list. */
    fun place(id: String, after: String?, before: String?) {
        if (state.task(id) == null) return
        fun middle(tasks: LibraryState): Double? {
            val above = tasks.task(after)?.sort
            val below = tasks.task(before)?.sort
            return when {
                above != null && below != null -> ((above + below) / 2).takeIf { above < it && it < below }
                above != null -> above + 1
                below != null -> below - 1
                else -> tasks.task(id)?.sort
            }
        }
        var next = state
        val changes = linkedSetOf<LibraryChange>()
        if (middle(next) == null) {
            // No room left between them.
            val places = next.tasks.sortedWith(LibraryState.byHand).withIndex().associate { (place, task) -> task.id to place.toDouble() }
            next = next.copy(
                tasks = next.tasks.map { task ->
                    if (task.sort == places[task.id]) task else task.copy(sort = places[task.id]).also { changes += LibraryChange.OfTask(it.id) }
                },
            )
        }
        val sort = middle(next) ?: return
        val placed = next.tasks.changed({ it.id == id }) { it.copy(sort = sort) }
        if (placed != null) changes += LibraryChange.OfTask(id)
        if (changes.isNotEmpty()) change(next.copy(tasks = placed ?: next.tasks), changes)
    }
    /** Puts the tasks of a day in this order. A task from another day moves to it and keeps its time. */
    fun arrange(ids: List<String>, day: LocalDate?) {
        val places = ids.withIndex().associate { (place, id) -> id to place }
        val changes = linkedSetOf<LibraryChange>()
        val tasks = state.tasks.map { task ->
            val place = places[task.id] ?: return@map task
            val schedule = task.schedule
            val moved = if (day == null || day == schedule.day) schedule else {
                Schedule.of(day, schedule.time, schedule.endTime, schedule.repeats)
            }
            task.copy(dayOrder = place, schedule = moved).also { changes += changes(task, it) }
        }
        if (changes.isNotEmpty()) change(state.copy(tasks = tasks), changes)
    }
    fun deleteTask(id: String): TaskItem? {
        val task = state.task(id) ?: return null
        change(state.copy(tasks = state.tasks - task), LibraryChange.OfTask(id))
        return task
    }

    // Habits

    fun add(habit: Habit) = change(state.copy(habits = state.habits + habit), LibraryChange.OfHabit(habit.id))
    fun updateHabit(id: String, edit: (Habit) -> Habit) {
        state.habits.changed({ it.id == id }, edit)?.let { change(state.copy(habits = it), LibraryChange.OfHabit(id)) }
    }
    /** Returns what brings it back with its check-ins. */
    fun deleteHabit(id: String): (() -> Unit)? {
        val habit = state.habit(id) ?: return null
        val index = state.habits.indexOf(habit)
        val days = state.checkIns[id]
        change(state.copy(habits = state.habits - habit, checkIns = state.checkIns - id), LibraryChange.OfHabit(id))
        return {
            val checkIns = if (days == null) state.checkIns else state.checkIns + (id to days)
            change(state.copy(habits = state.habits.inserting(habit, index), checkIns = checkIns), LibraryChange.OfHabit(id))
        }
    }
    /** Only for days from the start of the habit up to today. */
    fun setCheckIn(id: String, day: LocalDate, today: LocalDate, edit: (CheckIn) -> CheckIn) {
        val habit = state.habit(id)
        if (habit == null || habit.isArchived || day !in habit.start..today) return
        val old = state.checkIn(id, day)
        val new = edit(old).let {
            val text = it.note
            if (text.codePointCount(0, text.length) <= Habit.MAX_NOTE) it
            else it.copy(note = text.substring(0, text.offsetByCodePoints(0, Habit.MAX_NOTE)))
        }
        if (new == old) return
        val days = state.checkIns[id].orEmpty()
        val changed = if (new == CheckIn()) days - day else days + (day to new)
        change(state.copy(checkIns = state.checkIns + (id to changed)), LibraryChange.OfCheckIn(id, day))
    }

    private companion object {
        /** Gives every task a place. */
        fun numbered(state: LibraryState): LibraryState {
            if (state.tasks.all { it.sort != null }) return state
            var last = state.tasks.mapNotNull { it.sort }.maxOrNull() ?: 0.0
            return state.copy(tasks = state.tasks.map { if (it.sort == null) it.copy(sort = ++last) else it })
        }
        /** Null when nothing changed. */
        fun <T> List<T>.changed(matches: (T) -> Boolean, edit: (T) -> T): List<T>? {
            val index = indexOfFirst(matches)
            if (index < 0) return null
            val new = edit(this[index])
            return if (new == this[index]) null else toMutableList().also { it[index] = new }
        }
        fun <T> List<T>.inserting(item: T, index: Int): List<T> = take(index) + item + drop(index)
    }
}
