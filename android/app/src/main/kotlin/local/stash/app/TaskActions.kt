package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import local.stash.document.linkToTask
import local.stash.model.*

internal enum class TaskMenu { MAIN, PRIORITY, STATUS, MOVE, TAGS }

internal fun TaskItem.duplicate(now: Instant) = copy(
    id = newId(), created = now, sort = null, dayOrder = null, steps = steps.map { it.copy(id = newId()) },
)

@Composable
internal fun TaskActions(
    app: AppState, state: LibraryState, task: TaskItem, initial: TaskMenu = TaskMenu.MAIN,
    projectActions: Boolean = false, at: IntOffset? = null, onDate: () -> Unit, close: () -> Unit,
) {
    var menu by rememberSaveable { mutableStateOf(initial) }
    val colors = LocalStashColors.current
    val context = LocalContext.current
    fun edit(change: (TaskItem) -> TaskItem) {
        close()
        app.library.updateTask(task.id, change)
    }
    if (menu == TaskMenu.TAGS) {
        TagSheet(state, task, close) { tags -> app.library.updateTask(task.id) { it.copy(tags = tags) } }
        return
    }
    Menu(close, width = 242.dp, at = at) {
        when (menu) {
            TaskMenu.MAIN -> {
                MenuTiles {
                    MenuTile(R.drawable.ic_check, if (task.isDone) "Undo" else "Done") { close(); app.toggleTask(task, LocalDate.now()) }
                    MenuTile(R.drawable.ic_calendar_days, "Date") { close(); onDate() }
                    MenuTile(if (task.priority == Priority.NONE) R.drawable.ic_flag else R.drawable.ic_flag_filled, "Priority", tint = task.priority.color(colors)) { menu = TaskMenu.PRIORITY }
                    MenuTile(R.drawable.ic_folder_symlink, "Move") { menu = TaskMenu.MOVE }
                }
                if (projectActions) {
                    MenuItem("Status", R.drawable.ic_circle_play, detail = task.stage.label) { menu = TaskMenu.STATUS }
                    val rows = state.tasksIn(task.projectId.orEmpty()).filter { it.stage == task.stage }
                    val index = rows.indexOfFirst { it.id == task.id }
                    for ((step, label) in listOf(-1 to "Move up", 1 to "Move down")) {
                        MenuItem(label, if (step == -1) R.drawable.ic_chevron_up else R.drawable.ic_chevron_down,
                            enabled = index >= 0 && index + step in rows.indices) {
                            close()
                            app.moveInProject(task.id, task.stage, index + step)
                        }
                    }
                }
                MenuItem("Tags", R.drawable.ic_hash) { menu = TaskMenu.TAGS }
                MenuItem("Duplicate", R.drawable.ic_copy) {
                    close()
                    app.library.add(task.duplicate(Instant.now()))
                    app.say("Duplicated")
                }
                MenuItem("Copy link", R.drawable.ic_link) {
                    close()
                    context.copyText("Link to a task", linkToTask(task.id))
                    app.say("Link copied")
                }
                MenuSeparator()
                MenuItem("Delete", R.drawable.ic_trash, isDanger = true) { close(); app.deleteTask(task.id) }
            }
            TaskMenu.MOVE -> TaskDestinations(state, task.projectId, task.notebookId) { project, book ->
                edit { it.copy(projectId = project, notebookId = book) }
            }
            TaskMenu.PRIORITY -> for (level in Priority.entries.reversed()) {
                MenuItem(level.label, isChosen = task.priority == level,
                    thumb = { Icon(if (level == Priority.NONE) R.drawable.ic_flag else R.drawable.ic_flag_filled, 20.dp, level.color(colors)) }) { edit { it.copy(priority = level) } }
            }
            TaskMenu.STATUS -> for (stage in TaskStage.entries) {
                val icon = when (stage) {
                    TaskStage.TO_DO -> R.drawable.ic_circle
                    TaskStage.DOING -> R.drawable.ic_circle_play
                    TaskStage.DONE -> R.drawable.ic_circle_check
                }
                MenuItem(stage.label, icon, task.stage == stage) {
                    if (stage == TaskStage.DONE && !task.isDone) {
                        close()
                        app.toggleTask(task, LocalDate.now())
                    } else edit { it.at(stage, Instant.now()) }
                }
            }
            TaskMenu.TAGS -> Unit
        }
    }
}

internal fun normalizedTag(input: String) = input.trim().trimStart('#').lowercase().replace(Regex("\\s+"), "-")

@Composable
private fun TagSheet(state: LibraryState, task: TaskItem, close: () -> Unit, change: (List<String>) -> Unit) {
    val colors = LocalStashColors.current
    var text by rememberSaveable { mutableStateOf("") }
    val tag = normalizedTag(text)
    val known = remember { (task.tags + state.taskTags).distinct() }
    val full = task.tags.size >= 20
    val error = when {
        tag.codePointCount(0, tag.length) > 50 -> "Use up to 50 characters."
        full && tag !in task.tags -> "Use up to 20 tags."
        else -> null
    }
    fun add() {
        if (tag.isEmpty() || error != null) return
        if (tag !in task.tags) change(task.tags + tag)
        text = ""
    }
    TaskSheet("Tags", close, done = { if (tag.isBlank() || error == null) { add(); close() } }) {
        Row(Modifier.fillMaxWidth().background(colors.fill, RoundedCornerShape(14.dp)).padding(start = 12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Field(text, "Add a tag", Modifier.weight(1f), onDone = ::add) { text = it }
            if (tag.isNotEmpty()) IconButton(R.drawable.ic_plus, "Add tag", onClick = ::add)
        }
        if (error != null) BasicText(error, Modifier.padding(top = 8.dp), StashType.small.copy(color = colors.danger))
        FlowRow(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (tag.isNotBlank() && tag !in known && tag !in task.tags && error == null) Pill("+ #$tag", onClick = ::add)
            for (name in (known + task.tags).distinct().filter { it.contains(tag, ignoreCase = true) }) {
                val active = name in task.tags
                Pill("#$name", active) {
                    if (active) change(task.tags - name) else if (!full) change(task.tags + name)
                    text = ""
                }
            }
        }
    }
}

@Composable
internal fun TaskDateSheet(app: AppState, task: TaskItem, initial: WhenPage, close: () -> Unit) {
    SheetDialog(close) {
        WhenSheetContent(app, initial, task.schedule, task.reminders, close, extraSchedule = app.storage.hasExtraSchedule(task.id),
            change = { value -> app.library.updateTask(task.id) { it.copy(schedule = value) } },
            remind = { value -> app.library.updateTask(task.id) { it.copy(reminders = value) } })
    }
}

/** Quick Add uses the same choices in a horizontal strip above short keyboards. */
@Composable
internal fun TaskDestinations(
    state: LibraryState, projectId: String?, notebookId: String?, inline: Boolean = false,
    choose: (projectId: String?, notebookId: String?) -> Unit,
) {
    @Composable fun option(
        label: String, selected: Boolean, icon: Int? = null, depth: Int = 0,
        thumb: (@Composable () -> Unit)? = null, click: () -> Unit,
    ) {
        if (inline) Pill(label, selected, icon = icon, thumb = thumb, onClick = click)
        else MenuItem(label, icon, selected, indent = depth, thumb = thumb, onClick = click)
    }
    option("Inbox", projectId == null && notebookId == null, R.drawable.ic_inbox) { choose(null, null) }
    if (!inline && state.projects.isNotEmpty()) MenuHeading("Projects")
    for (project in state.projects) option(project.name, projectId == project.id,
        thumb = { Thumb(project.tint, project.id, 24.dp) }) { choose(project.id, null) }
    val books = remember(state.notebooks) { state.taskNotebooks }
    if (!inline && books.isNotEmpty()) MenuHeading("Notebooks")
    for ((book, depth) in books) {
        val parent = if (inline) state.notebook(book.parentId) else null
        val name = if (parent == null) book.name else "${parent.name} / ${book.name}"
        option(name, notebookId == book.id, depth = depth,
            thumb = { Thumb(book.tint, book.id, 24.dp) }) { choose(null, book.id) }
    }
}
