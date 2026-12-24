package local.stash.app

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import local.stash.model.*

@Composable
internal fun CalendarPage(app: AppState, state: LibraryState) {
    val today = currentDay()
    val mode = app.calendarMode
    val first = if (app.sundayFirst) DayOfWeek.SUNDAY else DayOfWeek.MONDAY
    val tasks = remember(state.tasks, today) { CalendarTasks(state, today) }
    var selection by rememberSaveable { mutableStateOf<LocalDate?>(null) }
    val day = selection ?: today
    var expanded by rememberSaveable { mutableStateOf(false) }
    var tray by rememberSaveable { mutableStateOf(false) }
    var jump by rememberSaveable { mutableStateOf(false) }
    var dateId by rememberSaveable { mutableStateOf<String?>(null) }
    var reset by rememberSaveable { mutableIntStateOf(0) }
    val drag = remember(mode, day, expanded, first) { CalendarDrag(app) }
    fun shift(step: Int) { selection = mode.shift(day, step, expanded) }
    fun view(next: CalendarMode) {
        app.showCalendar(next)
        expanded = false
        if (next == CalendarMode.YEAR || next == CalendarMode.AGENDA) tray = false
        if (next == CalendarMode.AGENDA) selection = null
    }

    BackHandler(tray || expanded) { if (tray) tray = false else expanded = false }
    if (jump) {
        var month by rememberSaveable { mutableStateOf(YearMonth.from(day)) }
        TaskSheet("Go to a date", { jump = false }) {
            MonthGrid(month, day, today, app.sundayFirst, { month = it }) {
                jump = false
                selection = it
                reset++
            }
        }
    }
    dateId?.let { state.task(it) }?.let { TaskDateSheet(app, it, WhenPage.DATE) { dateId = null } }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        // In landscape a floating button can cover an entire date in the bottom week.
        val topAdd = expanded || (mode == CalendarMode.MONTH && maxHeight < 480.dp && !tray)
        Column {
            CalendarBar(mode, mode.title(day, today), topAdd, tray,
                add = { app.calendarAdd(day.takeIf { expanded }) }, today = { selection = null; reset++ }, view = ::view,
                arrange = {
                    if (mode == CalendarMode.YEAR || mode == CalendarMode.AGENDA) view(CalendarMode.MONTH)
                    tray = !tray
                }, go = { jump = true }, shift = ::shift)
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().calendarGestures(drag)) {
                val short = maxHeight < 385.dp
                Column(Modifier.fillMaxSize()) {
                    Box(Modifier.weight(1f).fillMaxWidth().tabReveal(mode)) {
                        when (mode) {
                            CalendarMode.MONTH -> Column {
                                MonthDays(state, tasks, day, first, expanded, short, drag, ::shift) { picked ->
                                    expanded = !expanded || day != picked
                                    selection = picked
                                }
                                if (expanded) key(day, reset) {
                                    Line()
                                    CalendarList(app, state, today, listOf(TaskSection(day.name(today), tasks.on(day))), drag) { dateId = it }
                                }
                            }
                            CalendarMode.YEAR -> key(day.year, reset) {
                                CalendarYear(tasks, day, first) { selection = it; view(CalendarMode.MONTH) }
                            }
                            CalendarMode.AGENDA -> key(day, reset) {
                                CalendarList(app, state, today, remember(day, tasks) { tasks.agenda(day) }) { dateId = it }
                            }
                            else -> key(mode, reset) {
                                CalendarHours(app, state, tasks, mode, day, first, drag, ::shift) { selection = it }
                            }
                        }
                    }
                    if (tray) ArrangeTasks(tasks.arrange, drag, short) { tray = false }
                }
                if (!tray && !topAdd) AddButton("Add task", Modifier.align(Alignment.BottomEnd)) {
                    app.calendarAdd(if (mode in listOf(CalendarMode.DAY, CalendarMode.THREE, CalendarMode.WEEK)) day else null)
                }
                CalendarOverlay(drag, state) { dateId = it }
            }
        }
    }
}

@Composable
private fun CalendarBar(
    mode: CalendarMode, title: String, topAdd: Boolean, tray: Boolean, add: () -> Unit, today: () -> Unit,
    view: (CalendarMode) -> Unit, arrange: () -> Unit, go: () -> Unit, shift: (Int) -> Unit,
) {
    val colors = LocalStashColors.current
    var views by remember { mutableStateOf(false) }
    var options by remember { mutableStateOf(false) }
    Bar(null) {
        BoxWithConstraints(Modifier.weight(1f).heightIn(min = 44.dp).clickable(role = Role.Button, onClickLabel = "Go to a date", onClick = go),
            contentAlignment = Alignment.CenterStart) {
            val fit = maxWidth.value / (title.length * .56f * LocalDensity.current.fontScale)
            BasicText(title, Modifier.semantics { heading() }, StashType.title.copy(color = colors.ink,
                fontSize = fit.coerceIn(16f, 28f).sp), maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        if (topAdd) IconButton(R.drawable.ic_plus, "Add task", onClick = add)
        IconButton(R.drawable.ic_calendar_arrow_down, "Today", onClick = today)
        Box {
            IconButton(mode.icon, "Calendar view") { views = true }
            if (views) Menu({ views = false }) {
                for (item in CalendarMode.entries) MenuItem(item.label, item.icon, item == mode) {
                    views = false
                    view(item)
                }
            }
        }
        Box {
            IconButton(R.drawable.ic_ellipsis, "Calendar options") { options = true }
            if (options) Menu({ options = false }) {
                MenuItem("Arrange tasks", R.drawable.ic_list_checks, tray) { options = false; arrange() }
                MenuItem("Go to a date", R.drawable.ic_calendar) { options = false; go() }
                MenuItem("Earlier", R.drawable.ic_chevron_left) { options = false; shift(-1) }
                MenuItem("Later", R.drawable.ic_chevron_right) { options = false; shift(1) }
            }
        }
    }
}

@Composable
private fun CalendarList(app: AppState, state: LibraryState, today: LocalDate, sections: List<TaskSection>,
    week: CalendarDrag? = null, date: (String) -> Unit) {
    val colors = LocalStashColors.current
    val counts = LocalAppearance.current.value.counts
    LazyColumn(Modifier.fillMaxSize(), state = rememberTabList(), contentPadding = PaddingValues(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 110.dp)) {
        if (sections.isEmpty()) item {
            BasicText("Nothing planned for these two weeks.", Modifier.padding(top = 22.dp), StashType.body.copy(color = colors.secondary))
        }
        for (section in sections) {
            item {
                Row(Modifier.padding(top = 20.dp, bottom = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    BasicText(section.title, Modifier.semantics { heading() }, StashType.section.copy(color = colors.ink))
                    if (counts) BasicText(section.tasks.size.toString(), style = StashType.sectionCount.copy(color = colors.secondary))
                }
            }
            if (section.tasks.isEmpty()) item {
                BasicText("Nothing planned.", Modifier.padding(vertical = 12.dp), StashType.body.copy(color = colors.secondary))
            }
            items(section.tasks, key = { it.id }) { task ->
                TaskRow(app, state, task, today, showDate = week == null, calendar = week) { date(task.id) }
            }
        }
    }
}

@Composable
private fun ArrangeTasks(tasks: List<TaskItem>, drag: CalendarDrag, short: Boolean, close: () -> Unit) {
    val colors = LocalStashColors.current
    Line()
    if (!short) {
        Row(Modifier.fillMaxWidth().padding(start = 18.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            BasicText("Find a time for", Modifier.weight(1f), StashType.panelHeading.copy(color = colors.ink))
            IconButton(R.drawable.ic_x, "Close Arrange tasks", onClick = close)
        }
        if (tasks.isNotEmpty()) BasicText("Hold a task, then drag it onto a day.",
            Modifier.padding(horizontal = StashSize.pageInset), StashType.small.copy(color = colors.secondary))
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        LazyRow(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 14.dp, vertical = if (short) 2.dp else 10.dp),
            horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            if (tasks.isEmpty()) item {
                BasicText("Everything has a time.", Modifier.padding(8.dp), StashType.small.copy(color = colors.secondary))
            }
            items(tasks, key = { it.id }) { task ->
                Row(Modifier.widthIn(max = 270.dp).heightIn(min = 44.dp).clip(RoundedCornerShape(24.dp))
                    .background(colors.fill).calendarTask(drag, task).padding(horizontal = 14.dp),
                    Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Spacer(Modifier.size(16.dp).border(2.dp, task.priority.color(colors), CircleShape))
                    BasicText(task.title, style = StashType.button.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        if (short) IconButton(R.drawable.ic_x, "Close Arrange tasks", onClick = close)
    }
}
