package local.stash.app

import android.content.SharedPreferences
import androidx.compose.runtime.*
import java.time.Instant
import java.time.LocalDate
import local.stash.model.*

internal class ProjectNavigation(private val saved: SharedPreferences) {
    var showingProjects by mutableStateOf(saved.getBoolean("projects", false))
        private set
    var timeline by mutableStateOf(saved.getBoolean("timeline", false))
        private set
    var board by mutableStateOf(saved.getBoolean("board", false))
        private set

    fun showProjects(value: Boolean) {
        showingProjects = value
        saved.edit().putBoolean("projects", value).apply()
    }
    fun showTimeline(value: Boolean) {
        timeline = value
        saved.edit().putBoolean("timeline", value).apply()
    }
    fun showBoard(value: Boolean) {
        board = value
        saved.edit().putBoolean("board", value).apply()
    }

    // There is no project-to-note relation in the shared project record.
    private val links = mutableStateMapOf<String, Set<String>>()
    fun notes(id: String): Set<String> = links[id] ?: saved.getStringSet("projectNotes:$id", null).orEmpty()
    fun link(id: String, notes: Set<String>) {
        links[id] = notes
        saved.edit().putStringSet("projectNotes:$id", notes.ifEmpty { null }).apply()
    }
}

internal fun AppState.deleteProject(id: String) {
    val restore = library.deleteProject(id, withTasks = false) ?: return
    val links = projects.notes(id)
    projects.link(id, emptySet())
    closeProject(id)
    say("Project deleted. Tasks kept.") {
        if (library.state.project(id) == null) {
            restore()
            projects.link(id, links)
        }
    }
}

/** Both dragging and the keyboard menu place a task between its new neighbours. */
internal fun Library.placeInStage(id: String, stage: TaskStage, index: Int, today: LocalDate, now: Instant): (() -> Unit)? {
    val task = state.task(id) ?: return null
    val project = task.projectId ?: return null
    if (stage !in TaskStage.columns) return null
    val rows = state.tasksIn(project).filter { it.stage.column == stage }
    val others = rows.filter { it.id != id }
    val position = index.coerceIn(0, others.size)
    if (rows.indexOf(task) == position) return null
    val completed = if (stage == TaskStage.DONE && task.isOpen) {
        complete(id, today, now)
    } else {
        if (task.stage.column != stage) updateTask(id) { it.at(stage, now) }
        null
    }
    // Repeats leave a done copy. The next occurrence keeps its place.
    val placed = completed?.id ?: id
    place(placed, others.getOrNull(position - 1)?.id, others.getOrNull(position)?.id)
    val moved = state.task(placed)
    val after = state.task(id)
    return {
        if (state.task(placed) == moved && state.task(id) == after && state.project(project) != null) {
            if (completed != null) deleteTask(placed)
            restore(task)
        }
    }
}

internal fun AppState.moveInProject(id: String, stage: TaskStage, index: Int) {
    val before = library.state.task(id) ?: return
    val undo = library.placeInStage(id, stage, index, LocalDate.now(), Instant.now()) ?: return
    say(when {
        before.stage.column == stage -> "Task moved"
        stage == TaskStage.DONE && before.repeats != null -> "Done. It repeats."
        else -> "Moved to ${stage.label}"
    }, undo)
}
