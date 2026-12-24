package local.stash.app

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.round
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.delay
import local.stash.model.*

internal fun Priority.color(colors: StashColors) = when (this) {
    Priority.HIGH -> if (colors.isDark) Color(0xFFFF7B67) else Color(0xFFD3301C)
    Priority.MEDIUM -> if (colors.isDark) Color(0xFFFFB648) else Color(0xFFD48300)
    Priority.LOW -> if (colors.isDark) Color(0xFF8EA6FF) else Color(0xFF2457D6)
    Priority.NONE -> colors.secondary
}

// Only explicit stage headings get a badge. The filter's "To do" group can also include Doing.
private val TaskSection.headingStage: TaskStage?
    get() = tasks.firstOrNull()?.takeIf { !it.isOpen && title == it.stage.label }?.stage

// Inbox keeps undated open tasks and a separate group for cancelled tasks.
internal enum class PhoneList(val label: String) {
    TODAY("Today"), NEXT("Next 7 days"), INBOX("Inbox"), DONE("Completed"), ALL("All");

    fun sections(state: LibraryState, today: LocalDate): List<TaskSection> = when (this) {
        TODAY -> state.sections(TaskList.TODAY, today).map {
            if (it.title == "Today") it.copy(title = today.format(DateTimeFormatter.ofPattern("EEEE, d MMM", Locale.US))) else it
        }
        NEXT -> state.sections(TaskList.NEXT7, today)
        DONE -> state.sections(TaskList.COMPLETED, today)
        INBOX -> state.sections(TaskList.INBOX, today).mapNotNull {
            if (it.headingStage == TaskStage.CANCELLED) return@mapNotNull it
            val tasks = it.tasks.filter { task -> task.due == null }
            if (tasks.isEmpty()) null else TaskSection("No date yet", tasks)
        }
        ALL -> listOf(
            TaskSection("Open tasks", state.tasks.filter { it.isOpen }.sortedBy { it.sort }),
            TaskSection(TaskStage.CANCELLED.label, state.tasks.filter { it.isCancelled }.sortedBy { it.sort }),
        ).filter { it.tasks.isNotEmpty() }
    }
}

@Composable
internal fun currentDay(): LocalDate {
    val day by produceState(LocalDate.now()) {
        while (true) {
            value = LocalDate.now()
            delay(60_000)
        }
    }
    return day
}

@Composable
internal fun RowScope.PageSwitch(left: String, right: String, second: Boolean, choose: (Boolean) -> Unit) {
    val colors = LocalStashColors.current
    BoxWithConstraints(Modifier.weight(1f)) {
        val gap = if (maxWidth < 245.dp) 12.dp else 18.dp
        val size = fittingLabelSize(left + right, StashType.title, maxWidth - gap - 3.dp, 16.sp)
        val tabs = remember { TabTrack() }
        Row(Modifier.horizontalScroll(rememberScrollState()).selectableGroup()
            .then(tabs.indicator(second, underlineInset = 0.dp)), Arrangement.spacedBy(gap)) {
            for (show in listOf(false, true)) {
                val active = second == show
                Box(Modifier.heightIn(min = 48.dp).then(tabs.target(show)).selectable(active, role = Role.Tab, onClick = { choose(show) }),
                    Alignment.CenterStart) {
                    BasicText(if (show) right else left, style = StashType.title.copy(
                        fontSize = size, color = if (active) colors.ink else colors.secondary.copy(alpha = .68f)))
                }
            }
        }
    }
}

@Composable
internal fun TasksPage(app: AppState, state: LibraryState) {
    val projects = app.projects
    val today = currentDay()
    val pages = rememberSaveableStateHolder()
    Column(Modifier.fillMaxSize()) {
        Bar(null) {
            PageSwitch("Tasks", "Projects", projects.showingProjects, projects::showProjects)
            IconButton(R.drawable.ic_search, "Search") { app.isSearching = true }
            if (projects.showingProjects) ProjectViewMenu(projects) else ReminderBell(app)
        }
        Box(Modifier.fillMaxSize().tabReveal(projects.showingProjects)) {
            pages.SaveableStateProvider(projects.showingProjects) {
                if (projects.showingProjects) Projects(app, state, today) else TaskLists(app, state, today)
            }
        }
    }
}

@Composable
private fun TaskLists(app: AppState, state: LibraryState, today: LocalDate) {
    val colors = LocalStashColors.current
    val counts = LocalAppearance.current.value.counts
    val filters by app.storage.filters.collectAsState()
    var selected by app.selectedTaskList
    val filter = filters.find { "filter:${it.id}" == selected }
    val list = PhoneList.entries.find { it.name == selected } ?: PhoneList.TODAY
    var formId by rememberSaveable { mutableStateOf<String?>(null) }
    var dateId by rememberSaveable { mutableStateOf<String?>(null) }
    dateId?.let { state.task(it) }?.let { TaskDateSheet(app, it, WhenPage.DATE) { dateId = null } }
    val groups = remember(state.tasks, today) { PhoneList.entries.associateWith { it.sections(state, today) } }
    val matches = remember(state.tasks, state.projects, state.notebooks, filters, today) {
        filters.associate { it.id to it.matching(state, today) }
    }
    fun save(value: TaskFilter) {
        val index = filters.indexOfFirst { it.id == value.id }
        if (index == -1 && filters.size >= TaskFilter.MAX_FILTERS) return app.say("You can save up to 50 filters.")
        app.storage.setFilters(if (index == -1) filters + value else filters.toMutableList().apply { set(index, value) })
        selected = "filter:${value.id}"
        formId = null
    }
    formId?.let { id ->
        key(id) { FilterForm(state, filters.find { it.id == id } ?: TaskFilter(id, ""), { formId = null }, ::save) }
    }
    fun count(number: Int) = number.takeIf { counts }
    val strip = rememberLazyListState()
    LaunchedEffect(selected) {
        val index = if (filter == null) list.ordinal else PhoneList.entries.size + filters.indexOf(filter)
        if (strip.layoutInfo.visibleItemsInfo.none { it.index == index && it.offset >= 0 &&
                it.offset + it.size <= strip.layoutInfo.viewportEndOffset }) strip.scrollToItem(index)
    }
    val tabs = remember { TabTrack() }
    val current = if (filter == null) list.name else selected
    LazyRow(tabs.indicator(current, resting = colors.fill, tint = colors.background), state = strip, contentPadding = PaddingValues(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
        items(PhoneList.entries) { item ->
            val number = if (item == PhoneList.DONE) null else count(groups.getValue(item).sumOf { it.tasks.count { task -> task.isOpen } })
            Pill(item.label, filter == null && item == list, count = number, tab = tabs.target(item.name)) { selected = item.name }
        }
        items(filters, key = { it.id }) { value ->
            val menu = rememberHoldMenu()
            Box(menu.track) {
                Pill(value.name, value == filter, icon = R.drawable.ic_funnel, count = count(matches.getValue(value.id).size),
                    onHold = menu::show, tab = tabs.target("filter:${value.id}")) { selected = "filter:${value.id}" }
                if (menu.visible) Menu(menu::close, at = menu.at) {
                    MenuItem("Edit filter", R.drawable.ic_pencil) { menu.close(); formId = value.id }
                    MenuItem("Duplicate", R.drawable.ic_copy) { menu.close(); save(value.copied()) }
                    MenuSeparator()
                    MenuItem("Delete filter", R.drawable.ic_trash, isDanger = true) {
                        menu.close()
                        if (filter == value) selected = PhoneList.TODAY.name
                        val index = filters.indexOf(value)
                        app.storage.setFilters(filters - value)
                        app.say("Filter deleted") {
                            val latest = app.storage.filters.value
                            if (latest.size < TaskFilter.MAX_FILTERS && latest.none { it.id == value.id }) {
                                app.storage.setFilters(latest.toMutableList().apply { add(index.coerceIn(0, size), value) })
                            }
                        }
                    }
                }
            }
        }
        item { Pill("Filter", icon = R.drawable.ic_plus) { formId = newId() } }
    }
    Box(Modifier.fillMaxSize().tabReveal(current)) {
        val sections = if (filter == null) groups.getValue(list) else {
            val results = matches.getValue(filter.id)
            if (results.isEmpty()) emptyList() else listOf(TaskSection(filter.name, results))
        }
        if (sections.isEmpty()) {
            val (title, detail) = if (filter != null) "No tasks match" to "This filter updates as tasks change." else when (list) {
                PhoneList.TODAY -> "That’s today done" to "Tasks for today show up here."
                PhoneList.INBOX -> "Inbox is clear" to "Tasks without a date wait here."
                PhoneList.DONE -> "Nothing completed yet" to "Finished tasks are kept here."
                PhoneList.NEXT -> "A clear week" to "Tasks for the next seven days show up here."
                PhoneList.ALL -> "No open tasks" to "Tap + to add a task."
            }
            Column(Modifier.align(Alignment.TopCenter).padding(horizontal = 20.dp, vertical = 52.dp),
                Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                BasicText(title, style = StashType.section.copy(color = colors.ink))
                BasicText(detail, style = StashType.body.copy(color = colors.secondary))
            }
        } else key(selected) {
            LazyColumn(Modifier.fillMaxSize(), state = rememberTabList(), contentPadding = PaddingValues(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 108.dp)) {
                for (section in sections) {
                    item {
                        Row(Modifier.padding(top = 20.dp, bottom = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                            val heading = Modifier.weight(1f, fill = false).semantics { heading() }
                            val stage = section.headingStage
                            if (stage != null) {
                                TaskStageBadge(stage, heading)
                            } else BasicText(section.title, heading, StashType.section.copy(color = colors.ink))
                            if (counts) BasicText(section.tasks.size.toString(), style = StashType.sectionCount.copy(color = colors.secondary))
                        }
                    }
                    items(section.tasks, key = { it.id }) { task ->
                        TaskRow(app, state, task, today, filter != null || list == PhoneList.DONE || list == PhoneList.ALL) { dateId = task.id }
                    }
                }
            }
        }
        if (list != PhoneList.DONE && filter?.status != TaskFilter.Status.DONE) AddButton("Add task", Modifier.align(Alignment.BottomEnd)) {
            app.startTask(dueToday = filter == null && list == PhoneList.TODAY,
                notebookId = filter?.notebookId ?: app.defaultNotebook)
        }
    }
}

@Composable
internal fun TaskRow(app: AppState, state: LibraryState, task: TaskItem, today: LocalDate, showDate: Boolean,
    drag: ProjectDrag? = null, calendar: CalendarDrag? = null, onDate: () -> Unit) {
    val settings = LocalAppearance.current.value
    val colors = LocalStashColors.current
    val overdue = task.isOverdue(today)
    val date = if (showDate || overdue) task.schedule.label(today) else task.time?.label
    val project = if (drag == null) state.project(task.projectId) else null
    val notebook = if (drag == null) state.taskNotebook(task) else null
    val actions = rememberHoldMenu()
    val check = @Composable { TaskCheck(task) { app.toggleTask(task, today) } }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (settings.checkboxLeft) check()
        Box(Modifier.weight(1f)) {
            val target = when {
                calendar != null -> Modifier.calendarTask(calendar, task)
                drag != null -> Modifier.clickable(role = Role.Button) { app.taskId = task.id }
                    .semantics { onLongClick("Task actions") { actions.show(); true } }
                else -> actions.track.combinedClickable(role = Role.Button, onClick = { app.taskId = task.id },
                    onLongClickLabel = "Task actions", onLongClick = actions::show)
            }
            Column(Modifier.fillMaxWidth().then(target)
                .heightIn(min = if (settings.compact) 48.dp else 56.dp).padding(vertical = 8.dp),
                Arrangement.spacedBy(4.dp, Alignment.CenterVertically)) {
                BasicText(task.title, style = StashType.medium.copy(color = if (!task.isOpen) colors.secondary else colors.ink, lineHeight = 21.sp,
                    textDecoration = if (!task.isOpen) TextDecoration.LineThrough else TextDecoration.None))
                if (task.details.isNotEmpty()) BasicText(task.details, style = StashType.small.copy(color = colors.secondary),
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (task.isCancelled && drag != null || date != null || task.tags.isNotEmpty() || project != null || notebook != null || task.steps.isNotEmpty() || task.repeats != null) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(4.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                        if (task.isCancelled && drag != null) TaskStageBadge(task.stage, compact = true)
                        if (date != null) BasicText(date, style = if (overdue) StashType.overdue.copy(color = colors.danger)
                            else StashType.supporting.copy(color = colors.secondary))
                        if (task.id in app.reminders.plan.ahead) Icon(R.drawable.ic_bell, 15.dp, colors.secondary)
                        if (task.repeats != null) Icon(R.drawable.ic_repeat, 15.dp, colors.secondary)
                        if (task.steps.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(R.drawable.ic_list_checks, 15.dp, colors.secondary)
                            BasicText(" ${task.steps.count { it.isDone }}/${task.steps.size}", style = StashType.small.copy(color = colors.secondary))
                        }
                        for (tag in task.tags) BasicText("#$tag", style = StashType.small.copy(color = colors.secondary))
                        if (notebook != null) Badge(notebook)
                        else if (project != null) BasicText(project.name, style = StashType.label.copy(color = colors.secondary))
                    }
                }
            }
            if (actions.visible || drag?.menu == task.id) {
                val at = if (drag?.menu == task.id) drag.page.localToWindow(drag.point).round() else actions.at
                TaskActions(app, state, task, projectActions = drag != null, at = at, onDate = onDate) {
                    actions.close()
                    drag?.menu = null
                }
            }
        }
        if (!settings.checkboxLeft) check()
    }
    if (drag?.board != true) Line()
}
