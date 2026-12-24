package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import local.stash.model.LibraryState
import local.stash.model.Note
import local.stash.model.NoteScope
import local.stash.model.NoteFilter
import local.stash.model.TaskDraft
import local.stash.model.TaskItem
import local.stash.model.TaskStage

@Composable
fun HomePage(app: AppState, state: LibraryState) {
    val colors = LocalStashColors.current
    var words by rememberSaveable { mutableStateOf("") }
    val query = words.trim()
    val focus = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val input = remember { FocusRequester() }
    val submit = remember { MutableInteractionSource() }
    var focused by remember { mutableStateOf(false) }
    val today = currentDay()
    val book = state.taskDestinationNotebook(app.defaultNotebook)
    val task = remember(query, today, app.smartInput, app.taskPriority, book) {
        homeTask(query, today, app.smartInput, app.taskPriority).withNotebook(book?.id)
    }
    fun add() {
        if (task.isEmpty) return
        task.inputProblem?.let { return app.say(it) }
        app.addTask(task)
        focus.clearFocus()
        words = ""
    }
    fun proceed() {
        if (task.suggestFirst) return add()
        if (query.isEmpty()) {
            // Android keeps focus when Back dismisses the keyboard.
            if (focused) keyboard?.show() else input.requestFocus()
            return
        }
        words = ""
        app.newNote(query)
    }
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
        val header = Modifier.followKeyboard(collapseOnShortScreen = true)
        Bar(null, modifier = header) {
            BasicText(
                today.format(DateTimeFormatter.ofPattern("EEEE d MMMM")), Modifier.weight(1f), StashType.button.copy(color = colors.secondary),
            )
            IconButton(R.drawable.ic_search, "Search") { app.isSearching = true }
            SettingsButton(app)
        }
        // Let the keyboard uncover the existing rows. Padding inside the scroll
        // area still lets the last row scroll clear of the keyboard.
        Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberTabScroll()).imePadding()
            .padding(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 24.dp)) {
            BasicText(
                "What’s on your mind?", header.padding(top = 4.dp, bottom = 16.dp).semantics { heading() }, StashType.hero.copy(color = colors.ink),
            )
            val shape = RoundedCornerShape(18.dp)
            Row(
                Modifier.fillMaxWidth().clip(shape).background(if (focused) colors.raised else colors.fill)
                    .then(if (focused) Modifier.border(2.dp, colors.ink, shape) else Modifier)
                    .padding(start = 18.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
                Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
            ) {
                Field(words, "Note, task, or search", Modifier.weight(1f).focusRequester(input)
                    .onFocusChanged { focused = it.isFocused }, ImeAction.Go, ::proceed, style = StashType.searchField) { words = it }
                Box(
                    Modifier.size(StashSize.control).pressScale(submit, .93f).clip(StashShape.control).background(colors.ink)
                        .clickable(interactionSource = submit, role = Role.Button, onClick = ::proceed).semantics { contentDescription = "Continue" },
                    Alignment.Center,
                ) { Icon(R.drawable.ic_arrow_right, tint = colors.background) }
            }
            if (query.isEmpty()) Recent(app, state, today) else Suggestions(app, state, task, ::add) { words = ""; app.newNote(query) }
        }
    }
}

@Composable
private fun Suggestions(app: AppState, state: LibraryState, task: TaskDraft, add: () -> Unit, write: () -> Unit) {
    val query = task.text
    val notebook = state.notebook(app.defaultNotebook)?.name ?: "No notebook"
    if (!task.suggestFirst) Suggestion("New note “$query”", notebook, R.drawable.ic_file_text, write)
    Suggestion("Add task “${task.title.replaceFirstChar { it.uppercase() }}”", task.whenLabel ?: state.notebook(task.notebookId)?.name ?: "Inbox", R.drawable.ic_circle_check, add)
    if (task.suggestFirst) Suggestion("New note “$query”", notebook, R.drawable.ic_file_text, write)
    val found = rememberResults(state, query, 3)
    for (note in found.notes) NoteRow(app, state, note)
    for (item in found.tasks) Suggestion(item.title, item.schedule.label(LocalDate.now()), stage = item.stage, onClick = { app.taskId = item.id })
    for (project in found.projects) ProjectResult(app, project)
    for (habit in found.habits) HabitResult(app, habit)
}

@Composable
private fun Suggestion(title: String, detail: String?, icon: Int? = null, onClick: () -> Unit, stage: TaskStage? = null) {
    val colors = LocalStashColors.current
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick).heightIn(min = StashSize.resultRow),
        Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically,
    ) {
        if (stage != null) TaskStageMark(stage, 24.dp, Modifier.size(StashSize.resultThumb))
        else if (icon != null) Box(Modifier.size(StashSize.resultThumb).clip(StashShape.resultIcon).background(colors.pressed), Alignment.Center) { Icon(icon) }
        Column {
            BasicText(title, style = StashType.resultTitle.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (detail != null) BasicText(detail, style = StashType.supporting.copy(color = colors.secondary))
        }
    }
    Line()
}

@Composable
private fun Recent(app: AppState, state: LibraryState, today: LocalDate) {
    val recent = remember(state.notes) { state.recentNotes.filter { !it.isLinked } }
    val quick = recent.filter { it.isQuickAccess }
    if (quick.isNotEmpty()) {
        Row(Modifier.padding(top = 10.dp).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(7.dp)) {
            for (note in quick) {
                val tint = state.notebook(note.notebookIds.firstOrNull())?.tint
                Pill(note.displayTitle, thumb = { Thumb(tint, note.id, StashSize.menuThumb) }) { app.open(note.id) }
            }
        }
    }
    recent.firstOrNull()?.let { last ->
        Heading("Pick up where you left off")
        Lead(app, state, last)
    }
    HomeToday(app, state, today)
    val habits = state.habitsOn(today)
    if (habits.isNotEmpty()) {
        Heading("Habits")
        for (habit in habits) HomeHabit(app, state, habit, today)
    } else if (recent.isEmpty()) BasicText(
        "Your notes show up here.", Modifier.padding(top = 32.dp), StashType.body.copy(color = LocalStashColors.current.secondary),
    )
    if (recent.size > 1) {
        Heading("Recent notes", "All notes") {
            app.place = NoteScope.All
            app.filter = NoteFilter()
            app.select(Tab.Notes, root = true)
        }
        for (note in recent.subList(1, minOf(4, recent.size))) NoteRow(app, state, note)
    }
}

internal fun List<TaskItem>.homeToday(today: LocalDate) = filter { !it.isCancelled && it.due == today }
    .sortedWith(compareBy<TaskItem> { it.isDone }.thenBy { it.time == null }.thenBy { it.time }.thenBy { it.sort })

@Composable
private fun HomeToday(app: AppState, state: LibraryState, today: LocalDate) {
    val colors = LocalStashColors.current
    val tasks = remember(state.tasks, today) { state.tasks.homeToday(today) }
    val late = remember(state.tasks, today) { state.tasks.count { it.isOverdue(today) } }
    var dateId by rememberSaveable { mutableStateOf<String?>(null) }
    state.task(dateId)?.let { TaskDateSheet(app, it, WhenPage.DATE) { dateId = null } }
    Heading("Today", if (late > 0) "$late overdue" else "All tasks", warning = late > 0) {
        app.projects.showProjects(false)
        app.selectedTaskList.value = PhoneList.TODAY.name
        app.select(Tab.Tasks, root = true)
    }
    if (tasks.isEmpty()) BasicText("Nothing planned.", style = StashType.body.copy(color = colors.secondary))
    for (task in tasks) androidx.compose.runtime.key(task.id) {
        TaskRow(app, state, task, today, false) { dateId = task.id }
    }
    Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { app.startTask(dueToday = true) }.heightIn(min = StashSize.control),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Icon(R.drawable.ic_plus, 20.dp, colors.secondary)
        BasicText("Add something for today", style = StashType.button.copy(color = colors.secondary))
    }
}

@Composable
internal fun Heading(
    title: String, action: String? = null, warning: Boolean = false, count: Int? = null, onAction: () -> Unit = {},
) {
    val colors = LocalStashColors.current
    Row(Modifier.fillMaxWidth().padding(top = 18.dp).heightIn(min = StashSize.control), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            BasicText(title, Modifier.weight(1f, fill = false).semantics { heading() }, StashType.section.copy(color = colors.ink))
            if (count != null) BasicText(count.toString(), style = StashType.sectionCount.copy(color = colors.secondary))
        }
        if (action != null) {
            Box(Modifier.heightIn(min = StashSize.control).clickable(role = Role.Button, onClick = onAction), Alignment.Center) {
                BasicText(action, style = StashType.button.copy(color = if (warning) colors.danger else colors.secondary, fontSize = 15.sp))
            }
        }
    }
}

@Composable
private fun Lead(app: AppState, state: LibraryState, note: Note) {
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    val large = LocalDensity.current.fontScale > 1.3f
    NoteTarget(app, note,
        Modifier.fillMaxWidth().noteCover(note.id).clip(StashShape.card).cover(notebook?.tint, note.id, if (large) .33f else .46f).heightIn(min = 196.dp),
    ) {
        val ink = notebook?.tint.shades.ink
        Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = if (large) 78.dp else 60.dp)) {
            BasicText(note.displayTitle, Modifier.noteTitle(note.id, 28, ink), style = StashType.title.copy(color = ink, lineHeight = 30.sp), maxLines = 3, overflow = TextOverflow.Ellipsis)
            if (note.text.isNotEmpty()) {
                BasicText(
                    note.text.take(200), Modifier.padding(top = 7.dp), StashType.small.copy(color = ink, fontSize = 15.sp), maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        BasicText(
            listOfNotNull(notebook?.name, ago(note.updated).lowercase()).joinToString(", "),
            Modifier.align(Alignment.BottomStart).padding(start = 20.dp, end = 20.dp, bottom = 14.dp),
            StashType.label.copy(color = Color.White, fontSize = 14.sp), maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}
