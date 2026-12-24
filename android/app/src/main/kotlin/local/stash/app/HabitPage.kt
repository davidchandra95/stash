package local.stash.app

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import local.stash.model.*

@Composable
internal fun HabitForm(app: AppState, state: LibraryState, existing: Habit?, close: () -> Unit) {
    val nameField = rememberTextFieldState(existing?.name.orEmpty())
    val name = nameField.text.toString()
    var bookId by rememberSaveable { mutableStateOf(app.defaultNotebook) }
    var repeatIndex by rememberSaveable { mutableIntStateOf(0) }
    val book = state.notebook(bookId)
    TaskSheet(if (existing == null) "New habit" else "Edit habit", close, form = true) {
        FormEntry("Name", "Stretch in the morning", nameField, Habit.MAX_NAME, focusOnOpen = true)
        if (existing == null) {
            Pick("Notebook", book?.name ?: "None", empty = book == null) { dismiss ->
                NotebookChoices(state, book) { bookId = it?.id; dismiss() }
            }
            Pick("Repeat", habitRepeats[repeatIndex].label) { dismiss ->
                for ((index, rule) in habitRepeats.withIndex()) MenuItem(rule.label, isChosen = index == repeatIndex) {
                    repeatIndex = index
                    dismiss()
                }
            }
        }
        FormButton(if (existing == null) "Create habit" else "Save", name.isNotBlank()) {
            if (existing == null) {
                val tint = book?.tint ?: Tint.entries[state.habits.size % Tint.entries.size]
                val habit = Habit(name = name.trim(), tint = tint, frequency = habitRepeats[repeatIndex], start = LocalDate.now())
                app.habits.set(habit.id, HabitOptions(book?.id))
                app.library.add(habit)
            } else app.library.updateHabit(existing.id) { it.copy(name = name.trim()) }
            close()
        }
    }
}

@Composable
private fun NotebookChoices(state: LibraryState, current: Notebook?, choose: (Notebook?) -> Unit) {
    MenuItem("None", isChosen = current == null) { choose(null) }
    for ((item, depth) in state.notebooksInOrder) MenuItem(item.name, isChosen = current == item, indent = depth,
        thumb = { Thumb(item.tint, item.id, StashSize.menuThumb) }) { choose(item) }
}

@Composable
internal fun HabitPage(app: AppState, state: LibraryState, id: String) {
    val habit = state.habit(id)
    if (habit == null) {
        LaunchedEffect(id) { if (app.habits.openId == id) app.habits.openId = null }
        return
    }
    val colors = LocalStashColors.current
    val today = currentDay()
    val local = app.habits.options(id)
    val book = state.notebook(local.notebook)
    val days = state.checkIns[id].orEmpty()
    val stats = remember(habit, days, today) { HabitStats.of(habit, days, today) }
    val focus = LocalFocusManager.current
    var menu by remember { mutableStateOf(false) }
    var rename by rememberSaveable { mutableStateOf(false) }
    var selected by rememberSaveable { mutableStateOf<LocalDate?>(null) }
    val day = selected ?: today
    if (rename) HabitForm(app, state, habit) { rename = false }
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
        Bar(habit.name, onBack = app::goBack) {
            Box {
                IconButton(R.drawable.ic_ellipsis, "Habit actions") { focus.clearFocus(); menu = true }
                if (menu) Menu({ menu = false }) {
                    MenuItem("Rename", R.drawable.ic_pencil) { menu = false; rename = true }
                    MenuSeparator()
                    MenuItem("Delete habit", R.drawable.ic_trash, isDanger = true) { menu = false; app.deleteHabit(id) }
                }
            }
        }
        Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 40.dp)) {
            val unit = if (stats.unit == HabitStats.Unit.WEEK) "weeks" else "days"
            StatPair(stats.current, "current streak ($unit)", stats.best, "longest streak ($unit)")
            HabitMonth(habit, days, (book?.tint ?: habit.tint).shades, day, today, app.sundayFirst) {
                focus.clearFocus()
                selected = it.takeUnless { d -> d == today }
            }
            val entry = state.checkIn(id, day)
            val enabled = habit.canCheck(day, today)
            val label = if (day == today) "today" else day.shortDate
            if (enabled) {
                Row(Modifier.fillMaxWidth().padding(top = 12.dp).clip(StashShape.control)
                    .background(if (entry.isDone) colors.fill else colors.ink)
                    .clickable(role = Role.Button) { app.toggleHabit(habit, day) }.heightIn(min = StashSize.primaryAction),
                    Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                    val ink = if (entry.isDone) colors.ink else colors.background
                    Icon(R.drawable.ic_check, 20.dp, ink)
                    BasicText(if (entry.isDone) "Done $label" else "Mark $label done", style = StashType.button.copy(color = ink))
                }
                key(day) {
                    BasicTextField(entry.note, { value ->
                        if (value.codePointCount(0, value.length) <= Habit.MAX_NOTE) app.library.setCheckIn(id, day, today) { it.copy(note = value) }
                    }, Modifier.fillMaxWidth().padding(vertical = 8.dp).heightIn(min = StashSize.control).semantics {
                        contentDescription = "Note for $label"
                    }, textStyle = StashType.body.copy(color = colors.ink), cursorBrush = SolidColor(colors.accent),
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                        decorationBox = { field ->
                            Box(Modifier.padding(vertical = 12.dp), Alignment.CenterStart) {
                                if (entry.note.isEmpty()) BasicText("Add a note for $label", style = StashType.body.copy(color = colors.secondary))
                                field()
                            }
                        })
                }
            } else {
                BasicText(if (habit.isArchived) "Archived" else "Starts ${habit.start.shortDate}", Modifier.padding(vertical = 14.dp),
                    StashType.button.copy(color = colors.secondary))
                if (entry.note.isNotEmpty()) BasicText(entry.note, Modifier.padding(bottom = 12.dp), StashType.body.copy(color = colors.ink))
            }
            if (!habit.isArchived) HabitProperties(app, state, habit, book, local)
            BasicText("Started ${habit.start.format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.US))}",
                Modifier.padding(top = 22.dp), StashType.small.copy(color = colors.secondary))
        }
    }
}

@Composable
private fun HabitMonth(
    habit: Habit, days: Map<LocalDate, CheckIn>, shades: Shades, day: LocalDate, today: LocalDate,
    sunday: Boolean, select: (LocalDate) -> Unit,
) {
    val colors = LocalStashColors.current
    val month = YearMonth.from(day)
    val start = YearMonth.from(habit.start)
    val current = YearMonth.from(today)
    val weeks = remember(month, sunday) { monthWeeks(month, if (sunday) DayOfWeek.SUNDAY else DayOfWeek.MONDAY) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        val title = if (month.year == today.year) month.month.getDisplayName(TextStyle.FULL, Locale.US)
            else month.format(DateTimeFormatter.ofPattern("MMMM yyyy", Locale.US))
        BasicText(title, Modifier.weight(1f).semantics { heading() }, StashType.panelHeading.copy(color = colors.ink))
        if (day != today) Pill("Today") { select(today) }
        if (month > start) IconButton(R.drawable.ic_chevron_left, "Earlier month") { select(day.minusMonths(1).coerceAtLeast(habit.start)) }
        if (month < current) IconButton(R.drawable.ic_chevron_right, "Later month") { select(minOf(day.plusMonths(1), today)) }
    }
    for (week in weeks) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(5.dp)) {
        for (date in week) {
            if (date.month != month.month) {
                Spacer(Modifier.weight(1f))
                continue
            }
            val enabled = date in habit.start..today
            val entry = days[date]
            val done = entry?.isDone == true
            val shape = RoundedCornerShape(20.dp)
            Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(shape)
                .clickable(enabled, role = Role.Button) { select(date) }
                .semantics {
                    selected = date == day
                    contentDescription = date.shortDate + (if (done) ", done" else "") + (if (!entry?.note.isNullOrBlank()) ", has a note" else "")
                }.padding(vertical = 3.dp).background(when {
                    done -> shades.middle
                    !enabled -> androidx.compose.ui.graphics.Color.Transparent
                    else -> colors.fill
                }, shape).then(if (date == day) Modifier.border(1.5.dp, colors.ink, shape) else Modifier)
                .heightIn(min = 38.dp), Alignment.Center) {
                BasicText(date.dayOfMonth.toString(), style = StashType.calendarDay(date == today || date == day).copy(fontSize = 15.sp,
                    color = if (done) shades.ink else if (enabled) colors.ink else colors.secondary), maxLines = 1)
                if (!entry?.note.isNullOrBlank()) Spacer(Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp)
                    .size(4.dp).background(if (done) shades.ink else colors.ink, shape))
            }
        }
    }
}

@Composable
private fun HabitProperties(app: AppState, state: LibraryState, habit: Habit, book: Notebook?, local: HabitOptions) {
    val focus = LocalFocusManager.current
    val colors = LocalStashColors.current
    var menu by remember { mutableStateOf<String?>(null) }
    fun open(name: String) { focus.clearFocus(); menu = name }
    Box {
        TaskProperty(R.drawable.ic_repeat, "Repeat", habit.frequency.label, arrow = true) { open("repeat") }
        if (menu == "repeat") Menu({ menu = null }) {
            for (choice in (habitRepeats + habit.frequency).distinct()) MenuItem(choice.label, isChosen = habit.frequency == choice) {
                app.library.updateHabit(habit.id) { it.copy(frequency = choice) }
                menu = null
            }
        }
    }
    Box {
        TaskProperty(R.drawable.ic_bell, "Reminder", local.reminder ?: "None", arrow = true) { open("time") }
        if (menu == "time") Menu({ menu = null }) {
            ReminderPermission(app)
            for (time in habitTimes) MenuItem(time ?: "None", isChosen = time == local.reminder) {
                app.habits.set(habit.id, local.copy(reminder = time))
                if (time != null && app.reminders.permission == Permission.ASK) app.reminders.enable(true)
                else app.reminders.refresh()
                menu = null
            }
        }
    }
    SnoozeRow(app, habit.id, habit = true)
    Box {
        TaskProperty(R.drawable.ic_notebook, "Notebook", "None", arrow = true, badge = book) { open("book") }
        if (menu == "book") Menu({ menu = null }) {
            NotebookChoices(state, book) { chosen ->
                app.habits.set(habit.id, local.copy(notebook = chosen?.id))
                if (chosen != null) app.library.updateHabit(habit.id) { it.copy(tint = chosen.tint) }
                menu = null
            }
        }
    }
    Line()
}

@Composable
internal fun StatPair(first: Int, firstLabel: String, second: Int, secondLabel: String) {
    val colors = LocalStashColors.current
    Row(Modifier.fillMaxWidth().padding(vertical = 14.dp).height(IntrinsicSize.Min), Arrangement.spacedBy(10.dp)) {
        @Composable fun RowScope.stat(amount: Int, label: String) {
            Column(Modifier.weight(1f).fillMaxHeight().background(colors.fill, RoundedCornerShape(16.dp))
                .padding(horizontal = 15.dp, vertical = 12.dp)) {
                BasicText(amount.toString(), style = StashType.title.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
                BasicText(label, style = StashType.small.copy(fontSize = 15.sp, color = colors.secondary))
            }
        }
        stat(first, firstLabel)
        stat(second, secondLabel)
    }
}
