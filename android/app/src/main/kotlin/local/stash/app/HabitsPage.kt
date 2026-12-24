package local.stash.app

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import local.stash.model.*

@Composable
internal fun HabitsPage(app: AppState, state: LibraryState) {
    val today = currentDay()
    val pages = rememberSaveableStateHolder()
    val activity = app.habits.activity
    Column(Modifier.fillMaxSize()) {
        Bar(null) {
            PageSwitch("Habits", "Activity", activity, app.habits::showActivity)
            IconButton(R.drawable.ic_search, "Search") { app.isSearching = true }
        }
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
            Box(Modifier.widthIn(max = 640.dp).fillMaxSize().tabReveal(activity)) {
                pages.SaveableStateProvider(activity) {
                    if (activity) ActivityPage(app, state, today) else HabitList(app, state, today)
                }
            }
        }
    }
}

@Composable
private fun HabitList(app: AppState, state: LibraryState, today: LocalDate) {
    val colors = LocalStashColors.current
    val days = remember(today) { habitWeek(today) }
    val habits = remember(state.habits) { state.habits.filterNot { it.isArchived } }
    val compact = LocalAppearance.current.value.compact
    var draft by rememberSaveable { mutableStateOf<String?>(null) }
    draft?.let { key(it) { HabitForm(app, state, null) { draft = null } } }
    Box(Modifier.fillMaxSize()) {
        if (habits.isEmpty()) {
            Column(Modifier.fillMaxWidth().padding(top = 52.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                BasicText("No habits yet", style = StashType.section.copy(color = colors.ink))
                Pill("New habit", true, icon = R.drawable.ic_plus) { draft = newId() }
            }
        } else {
            Column(Modifier.fillMaxSize().padding(horizontal = StashSize.pageInset)) {
                Row(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 6.dp)) {
                    val narrow = LocalDensity.current.fontScale > 1.35f
                    for (day in days) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        val style = StashType.label.copy(color = if (day == today) colors.ink else colors.secondary,
                            fontWeight = if (day == today) FontWeight.Bold else FontWeight.Normal)
                        BasicText(day.dayOfWeek.getDisplayName(if (narrow) TextStyle.NARROW else TextStyle.SHORT, Locale.US),
                            style = style, maxLines = 1)
                        BasicText(day.dayOfMonth.toString(), style = style)
                    }
                }
                LazyColumn(Modifier.fillMaxSize(), state = rememberTabList(), contentPadding = PaddingValues(bottom = 108.dp)) {
                    items(habits, key = { it.id }) { habit ->
                        val book = state.notebook(app.habits.options(habit.id).notebook)
                        val shades = (book?.tint ?: habit.tint).shades
                        Column(Modifier.padding(vertical = if (compact) 3.dp else 10.dp)) {
                            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { app.habits.openId = habit.id }
                                .heightIn(min = 44.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) {
                                BasicText(habit.name, Modifier.weight(1f), StashType.button.copy(color = colors.ink),
                                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Streak(state, habit, today)
                                if (book != null) NotebookBadge(book)
                            }
                            Row(Modifier.fillMaxWidth()) {
                                for (date in days) HabitCheck(app, state, habit, shades, date, today, Modifier.weight(1f))
                            }
                        }
                        Line()
                    }
                }
            }
            AddButton("New habit", Modifier.align(Alignment.BottomEnd)) { draft = newId() }
        }
    }
}

@Composable
internal fun NotebookBadge(book: Notebook, modifier: Modifier = Modifier) {
    val shades = book.tint.shades
    BasicText(book.name, modifier.widthIn(max = 120.dp).background(shades.light, RoundedCornerShape(14.dp))
        .padding(horizontal = 10.dp, vertical = 4.dp), StashType.label.copy(color = shades.ink),
        maxLines = 1, overflow = TextOverflow.Ellipsis)
}

@Composable
private fun Streak(state: LibraryState, habit: Habit, today: LocalDate) {
    val days = state.checkIns[habit.id].orEmpty()
    val stats = remember(habit, days, today) { HabitStats.of(habit, days, today) }
    if (stats.current == 0) return
    val colors = LocalStashColors.current
    Row(Modifier.clearAndSetSemantics { contentDescription = "Current streak, ${stats.label(stats.current)}" },
        Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
        Icon(R.drawable.ic_habits, 18.dp, if (colors.isDark) Color(0xFFFFB648) else Color(0xFFBE510A))
        BasicText(stats.current.toString(), style = StashType.button.copy(color = colors.ink, fontSize = 15.sp))
    }
}

@Composable
private fun HabitCheck(
    app: AppState, state: LibraryState, habit: Habit, shades: Shades, day: LocalDate, today: LocalDate,
    modifier: Modifier, home: Boolean = false,
) {
    val colors = LocalStashColors.current
    val entry = state.checkIn(habit.id, day)
    val enabled = habit.canCheck(day, today)
    val size = if (home || LocalAppearance.current.value.compact) 30.dp else 36.dp
    val note = entry.note.isNotBlank()
    val fill = when {
        entry.isDone -> shades.dark
        colors.isDark -> lerp(colors.background, shades.dark, .45f)
        else -> lerp(Color.White, shades.light, .40f)
    }
    Box(modifier.height(46.dp).clip(RoundedCornerShape(12.dp)).semantics {
        contentDescription = "${habit.name}, ${day.name(today)}" + if (note) ", has a note" else ""
    }.toggleable(entry.isDone, enabled, Role.Checkbox) { app.toggleHabit(habit, day) }, Alignment.Center) {
        Box(Modifier.size(size), Alignment.Center) {
            when {
                !enabled -> Spacer(Modifier.size(6.dp).background(colors.line, CircleShape))
                !habit.isDue(day) && !entry.isDone -> Spacer(Modifier.size(8.dp).background(shades.middle, CircleShape))
                else -> Box(Modifier.fillMaxSize().background(fill, CircleShape), Alignment.Center) {
                    if (entry.isDone) Icon(R.drawable.ic_check, 20.dp, Color.White)
                }
            }
            if (note) Spacer(Modifier.align(Alignment.TopEnd).size(9.dp).background(colors.ink, CircleShape)
                .border(1.5.dp, colors.background, CircleShape))
        }
    }
}

@Composable
internal fun HomeHabit(app: AppState, state: LibraryState, habit: Habit, today: LocalDate) {
    val book = state.notebook(app.habits.options(habit.id).notebook)
    val compact = LocalAppearance.current.value.compact
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        HabitCheck(app, state, habit, (book?.tint ?: habit.tint).shades, today, today, Modifier.width(44.dp), home = true)
        Row(Modifier.weight(1f).clickable(role = Role.Button) { app.habits.openId = habit.id }
            .heightIn(min = if (compact) 48.dp else 56.dp), verticalAlignment = Alignment.CenterVertically) {
            BasicText(habit.name, Modifier.weight(1f), StashType.button.copy(color = LocalStashColors.current.ink))
            Streak(state, habit, today)
        }
    }
    Line()
}

@Composable
internal fun HabitResult(app: AppState, habit: Habit) {
    val colors = LocalStashColors.current
    Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { app.habits.openId = habit.id }.heightIn(min = StashSize.resultRow),
        Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
        Box(Modifier.size(StashSize.resultThumb).background(habit.tint.shades.light, CircleShape), Alignment.Center) {
            Icon(R.drawable.ic_habits, StashSize.toolbarIcon, habit.tint.shades.ink)
        }
        Column {
            BasicText(habit.name, style = StashType.resultTitle.copy(color = colors.ink))
            BasicText(if (habit.isArchived) "Archived" else habit.frequency.label, style = StashType.supporting.copy(color = colors.secondary))
        }
    }
}
