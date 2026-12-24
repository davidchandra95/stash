package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import local.stash.model.*
import local.stash.storage.StorageError

@Composable
internal fun TaskPage(app: AppState, state: LibraryState, id: String) {
    val task = state.task(id)
    if (task == null) {
        LaunchedEffect(id) { app.taskId = null; app.say("That task was deleted") }
        return
    }
    val colors = LocalStashColors.current
    val left = LocalAppearance.current.value.checkboxLeft
    val today = LocalDate.now()
    val project = state.project(task.projectId)
    val notebook = state.taskNotebook(task)
    var menu by rememberSaveable { mutableStateOf<TaskMenu?>(null) }
    var sheet by rememberSaveable { mutableStateOf<WhenPage?>(null) }
    val focus = LocalFocusManager.current
    fun show(value: TaskMenu) { focus.clearFocus(); menu = value }
    fun date(value: WhenPage) { focus.clearFocus(); sheet = value }
    fun edit(change: (TaskItem) -> TaskItem) = app.library.updateTask(id, change)
    @Composable fun popup(kind: TaskMenu) {
        if (menu == kind) TaskActions(app, state, task, kind, onDate = { date(WhenPage.DATE) }) { menu = null }
    }
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
        Bar(null, onBack = app::goBack) {
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                Row(Modifier.heightIn(min = 48.dp).clickable(role = Role.Button) { show(TaskMenu.MOVE) }
                    .padding(vertical = 5.dp).background(colors.fill, RoundedCornerShape(22.dp))
                    .padding(start = 8.dp, end = 12.dp, top = 6.dp, bottom = 6.dp),
                    Arrangement.spacedBy(StashSize.pillGap), Alignment.CenterVertically) {
                    when {
                        project != null -> Thumb(notebook?.tint ?: project.tint, project.id + "x", StashSize.menuThumb)
                        notebook != null -> Thumb(notebook.tint, notebook.id, StashSize.menuThumb)
                        else -> Icon(R.drawable.ic_inbox, 22.dp)
                    }
                    BasicText(state.taskDestination(task), Modifier.weight(1f, fill = false).widthIn(max = 168.dp),
                        StashType.pill.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Icon(R.drawable.ic_chevron_down, StashSize.disclosure)
                }
                popup(TaskMenu.MOVE)
            }
            Box {
                IconButton(R.drawable.ic_ellipsis, "Task actions") { show(TaskMenu.MAIN) }
                popup(TaskMenu.MAIN)
            }
        }
        Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(start = StashSize.pageInset, end = StashSize.pageInset, top = 4.dp, bottom = 72.dp)) {
            Row(Modifier.fillMaxWidth()) {
                val check = @Composable { TaskCheck(task, large = true) { app.toggleTask(task, today) } }
                if (left) check()
                TaskText(task.title, "Task title", Modifier.weight(1f), !task.isOpen,
                    StashType.title.copy(fontSize = 24.sp, lineHeight = 29.sp, fontWeight = FontWeight(720), letterSpacing = (-.02).em)) { title -> edit { it.copy(title = title) } }
                if (!left) check()
            }
            TaskText(task.details, "Add a description", Modifier.fillMaxWidth(), multiline = true) { details ->
                edit { it.copy(details = details) }
            }
            TaskProperty(R.drawable.ic_calendar_days, "Date", task.schedule.label(today).orEmpty(),
                tint = if (task.isOverdue(today)) colors.danger else colors.ink) { date(WhenPage.DATE) }
            TaskProperty(R.drawable.ic_repeat, "Repeat", if (task.repeats == null) "" else task.repeats.display) { date(WhenPage.REPEAT) }
            val paused = task.isCancelled && task.due != null &&
                (task.reminders?.isNotEmpty() ?: (task.time == null || app.reminders.timed != null))
            TaskProperty(R.drawable.ic_bell, "Reminder", if (paused) "Paused" else task.reminders.reminderLabel) { date(WhenPage.REMINDER) }
            SnoozeRow(app, task.id, habit = false)
            Box {
                TaskProperty(R.drawable.ic_flag, "Priority", task.priority.label.takeUnless { task.priority == Priority.NONE }.orEmpty(),
                    tint = task.priority.color(colors), flag = task.priority != Priority.NONE) { show(TaskMenu.PRIORITY) }
                popup(TaskMenu.PRIORITY)
            }
            Box {
                TaskProperty(R.drawable.ic_list_checks, "Status", "", stage = task.stage) { show(TaskMenu.STATUS) }
                popup(TaskMenu.STATUS)
            }
            TaskProperty(R.drawable.ic_hash, "Tags", "", tags = task.tags) { show(TaskMenu.TAGS) }
            popup(TaskMenu.TAGS)
            TaskHeading("Subtasks")
            Subtasks(app, task, left)
            Mentions(app, state, id)
        }
    }
    sheet?.let { TaskDateSheet(app, task, it) { sheet = null } }
}

@Composable
internal fun TaskCheck(task: TaskItem, large: Boolean = false, toggle: () -> Unit) {
    val colors = LocalStashColors.current
    val touches = remember { MutableInteractionSource() }
    Box(Modifier.size(StashSize.control).pressScale(touches, .86f).clip(CircleShape)
        .semantics { contentDescription = task.title; stateDescription = task.stage.label }
        .toggleable(task.isDone, role = Role.Checkbox, interactionSource = touches) { toggle() }, Alignment.Center) {
        Box {
            TaskStageMark(task.stage, if (large) 26.dp else 22.dp, Modifier.clearAndSetSemantics {})
            if (task.isOpen && task.priority != Priority.NONE) {
                Icon(R.drawable.ic_flag_filled, 11.dp, task.priority.color(colors),
                    Modifier.align(Alignment.BottomEnd).offset(x = 5.dp, y = 3.dp)
                        .semantics { contentDescription = "${task.priority.label} priority" })
            }
        }
    }
}

@Composable
private fun SubtaskCheck(title: String, done: Boolean, toggle: () -> Unit) {
    val colors = LocalStashColors.current
    val tint = if (done) colors.ink else Priority.NONE.color(colors)
    val touches = remember { MutableInteractionSource() }
    Box(Modifier.size(StashSize.control).pressScale(touches, .86f).clip(CircleShape).semantics { contentDescription = title }
        .toggleable(done, role = Role.Checkbox, interactionSource = touches) { toggle() }, Alignment.Center) {
        val fill = if (done) tint else Color.Transparent
        Box(Modifier.size(24.dp).background(fill, CircleShape).border(2.dp, tint, CircleShape), Alignment.Center) {
            if (done) Icon(R.drawable.ic_check, 16.dp, colors.background)
        }
    }
}

/** A cleared title stays editable until focus leaves. The library always has a valid title. */
@Composable
private fun TaskText(
    value: String, hint: String, modifier: Modifier, done: Boolean = false, style: TextStyle = StashType.body,
    multiline: Boolean = false, focusChanged: (Boolean) -> Unit = {}, save: (String) -> Unit,
) {
    val focus = LocalFocusManager.current
    val colors = LocalStashColors.current
    var blank by rememberSaveable { mutableStateOf<String?>(null) }
    val text = blank ?: value
    BasicTextField(text, { input ->
        val next = if (multiline) input else input.replace(Regex("[\r\n]+"), " ")
        if (next.codePointCount(0, next.length) <= if (multiline) 10000 else 500) {
            blank = next.takeIf { !multiline && it.isBlank() }
            if (blank == null) save(next)
        }
    }, modifier.heightIn(min = if (multiline) 44.dp else 48.dp).onFocusChanged {
        if (!it.isFocused) blank = null
        focusChanged(it.isFocused)
    }.semantics { contentDescription = hint },
        textStyle = style.copy(color = if (done) colors.secondary else colors.ink,
            textDecoration = if (done) TextDecoration.LineThrough else TextDecoration.None),
        cursorBrush = SolidColor(colors.accent),
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = if (multiline) ImeAction.Default else ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { focus.clearFocus() }),
        decorationBox = { field ->
            Box(Modifier.padding(vertical = 8.dp), Alignment.CenterStart) {
                if (text.isEmpty()) BasicText(hint, style = style.copy(color = colors.secondary))
                field()
            }
        })
}

@Composable
internal fun TaskProperty(
    icon: Int, name: String, value: String, arrow: Boolean = false, tint: Color = LocalStashColors.current.ink,
    flag: Boolean = false, tags: List<String> = emptyList(), badge: Notebook? = null, stage: TaskStage? = null, click: () -> Unit,
) {
    val colors = LocalStashColors.current
    if (arrow) Line()
    BoxWithConstraints(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = click).heightIn(min = 50.dp)
        .padding(vertical = 7.dp), contentAlignment = Alignment.CenterStart) {
        val scale = LocalDensity.current.fontScale.coerceAtLeast(1f)
        val labelWidth = if (arrow) 120.dp else 150.dp
        val stack = maxWidth / scale < 302.dp
        val label = @Composable {
            Row(horizontalArrangement = Arrangement.spacedBy(StashSize.rowGap), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.width(24.dp)) { Icon(icon, 20.dp, if (arrow) colors.ink else colors.secondary) }
                BasicText(name, style = if (arrow) StashType.button.copy(color = colors.ink) else StashType.propertyLabel.copy(color = colors.secondary))
            }
        }
        val content = @Composable {
            if (stage != null) TaskStageBadge(stage)
            else if (tags.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                for (tag in tags) TagBadge(tag, colors.ink)
            } else Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (flag) Icon(R.drawable.ic_flag_filled, StashSize.pillIcon, tint)
                if (badge != null) NotebookBadge(badge, Modifier.weight(1f, fill = false))
                else {
                    val empty = value.isEmpty() || value == "None"
                    BasicText(value.ifEmpty { "None" }, Modifier.weight(1f, fill = false),
                        propertyStyle(empty, if (arrow) colors.secondary else tint))
                }
                if (arrow) Icon(R.drawable.ic_chevron_right, StashSize.disclosure, colors.secondary)
            }
        }
        if (stack) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            label()
            Box(Modifier.padding(start = 24.dp + StashSize.rowGap)) { content() }
        } else Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(labelWidth * scale)) { label() }
            Box(Modifier.weight(1f), contentAlignment = if (arrow) Alignment.CenterEnd else Alignment.CenterStart) { content() }
        }
    }
}

@Composable
private fun TaskHeading(title: String) {
    BasicText(title, Modifier.padding(top = 20.dp, bottom = 6.dp).semantics { heading() },
        StashType.panelHeading.copy(color = LocalStashColors.current.ink))
}

@Composable
private fun Subtasks(app: AppState, task: TaskItem, left: Boolean) {
    fun update(change: (List<TaskItem.Step>) -> List<TaskItem.Step>) =
        app.library.updateTask(task.id) { it.copy(steps = change(it.steps)) }
    for (step in task.steps) key(step.id) {
        var editing by remember { mutableStateOf(false) }
        fun modify(edit: (TaskItem.Step) -> TaskItem.Step) = update { list -> list.map { if (it.id == step.id) edit(it) else it } }
        Row(verticalAlignment = Alignment.CenterVertically) {
            val check = @Composable { SubtaskCheck(step.title, step.isDone) { modify { it.copy(isDone = !it.isDone) } } }
            if (left) check()
            TaskText(step.title, "Subtask", Modifier.weight(1f), step.isDone, StashType.medium,
                focusChanged = { editing = it }) { text -> modify { it.copy(title = text) } }
            if (editing) IconButton(R.drawable.ic_x, "Remove subtask") { update { list -> list.filterNot { it.id == step.id } } }
            if (!left) check()
        }
        Line()
    }
    if (task.steps.size < 100) {
        var next by rememberSaveable { mutableStateOf("") }
        fun add() {
            val title = next.trim()
            if (title.isEmpty()) return
            update { if (it.size < 100) it + TaskItem.Step(title = title) else it }
            next = ""
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(R.drawable.ic_plus, "Add subtask", onClick = ::add)
            Field(next, "Add a subtask", Modifier.weight(1f), onDone = ::add) {
                if (it.codePointCount(0, it.length) <= 500) next = it.replace(Regex("[\r\n]+"), " ")
            }
        }
    }
}

@Composable
private fun Mentions(app: AppState, state: LibraryState, id: String) {
    var mentions by remember(id) { mutableStateOf(emptyList<String>()) }
    LaunchedEffect(id, state.notes) {
        try {
            mentions = app.storage.taskMentions(id)
        } catch (error: StorageError) {
            app.say("Couldn’t load linked notes. ${error.message}")
        }
    }
    val open = app.note
    val notes = remember(mentions, state.notes, open) {
        mentions.mapNotNull(state::readableNote).map { note ->
            if (open != null && note.id == open.id && open.isChanged) {
                note.copy(title = open.title).withContent(open.content)
            } else note
        }
    }
    if (notes.isNotEmpty()) {
        TaskHeading("Mentioned in")
        for (note in notes) NoteRow(app, state, note)
    }
}
