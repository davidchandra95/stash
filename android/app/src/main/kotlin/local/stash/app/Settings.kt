package local.stash.app

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.stash.model.Priority

enum class SettingsPage { MAIN, APPEARANCE, WRITING, DEFAULTS, NOTIFICATIONS, SYNC }

/** On Home: settings and the sync shortcut. */
@Composable
fun SettingsButton(app: AppState) {
    val sync by app.storage.sync.collectAsState()
    var hasMenu by remember { mutableStateOf(false) }
    val needsLook = sync.problem != null || sync.warnings.isNotEmpty()
    Box {
        IconButton(R.drawable.ic_settings_2, when {
            needsLook -> "Settings, sync needs a look"
            app.reminders.unread -> "Settings, new reminders"
            else -> "Settings"
        }) { hasMenu = true }
        if (needsLook || app.reminders.unread) Box(Modifier.align(Alignment.TopEnd).offset((-9).dp, 9.dp).size(9.dp).clip(CircleShape).background(LocalStashColors.current.danger))
        if (hasMenu) Menu({ hasMenu = false }) {
            MenuItem("Recent reminders", R.drawable.ic_bell) {
                hasMenu = false
                app.reminders.showRecent = true
            }
            if (sync.isConnected) MenuItem("Sync now", R.drawable.ic_refresh_cw, detail = sync.summary.removePrefix("Synced ")) {
                hasMenu = false
                app.sync()
            }
            MenuItem("Settings", R.drawable.ic_settings_2) {
                hasMenu = false
                app.settings = SettingsPage.MAIN
            }
        }
    }
}

@Composable
fun SettingsLayout(app: AppState, title: String, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
        Bar(null, onBack = { app.goBack() }) {
            BasicText(title, Modifier.weight(1f).semantics { heading() }, StashType.section.copy(color = LocalStashColors.current.ink))
        }
        Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 24.dp)) { content() }
    }
}

@Composable
fun Settings(app: AppState) = SettingsLayout(app, "Settings") {
    SettingsLink("Appearance", R.drawable.ic_palette) { app.settings = SettingsPage.APPEARANCE }
    SettingsLink("Writing", R.drawable.ic_type) { app.settings = SettingsPage.WRITING }
    SettingsLink("Defaults", R.drawable.ic_file_text) { app.settings = SettingsPage.DEFAULTS }
    SettingsLink("Notifications", R.drawable.ic_bell) { app.settings = SettingsPage.NOTIFICATIONS }
    SettingsLink("Sync", R.drawable.ic_refresh_cw) { app.settings = SettingsPage.SYNC }
}

@Composable
private fun SettingsLink(title: String, icon: Int, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    Line()
    Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick).heightIn(min = 54.dp),
        Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
        Icon(icon, StashSize.menuIcon)
        BasicText(title, Modifier.weight(1f), StashType.button.copy(color = colors.ink))
        Icon(R.drawable.ic_chevron_right, StashSize.disclosure, colors.secondary)
    }
}

@Composable
fun Setting(title: String, detail: String?, modifier: Modifier = Modifier, control: @Composable () -> Unit) {
    val colors = LocalStashColors.current
    Line()
    Row(modifier.fillMaxWidth().heightIn(min = if (detail == null) 54.dp else 68.dp).padding(vertical = 8.dp),
        Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            BasicText(title, style = StashType.button.copy(color = colors.ink))
            if (!detail.isNullOrEmpty()) BasicText(detail, style = StashType.small.copy(color = colors.secondary))
        }
        control()
    }
}

@Composable
fun Switch(isOn: Boolean) {
    val colors = LocalStashColors.current
    val track = if (isOn) colors.ink else if (colors.isDark) Color(0xFF46464D) else Color(0xFFC9C9CF)
    val offset by animateDpAsState(if (isOn) 20.dp else 0.dp,
        if (motionEnabled()) tween(140) else snap(), label = "Switch")
    Box(Modifier.size(50.dp, 30.dp).clip(CircleShape).background(track).padding(3.dp)) {
        Box(Modifier.offset { IntOffset(offset.roundToPx(), 0) }.size(24.dp).clip(CircleShape).background(if (isOn) colors.background else Color.White))
    }
}

@Composable
fun AppearancePage(app: AppState) = SettingsLayout(app, "Appearance") {
    val settings = LocalAppearance.current
    val value = settings.value
    ColorSetting("Color mode") {
        Modes(value.mode) { settings.update(value.copy(mode = it)) }
    }
    ColorSetting("Accent") {
        Accents(value.accent) { settings.update(value.copy(accent = it)) }
    }
    Choice("Checkbox side", "Right", "Left", value.checkboxLeft) { settings.update(value.copy(checkboxLeft = it)) }
    Choice("List spacing", "Roomy", "Compact", value.compact) { settings.update(value.copy(compact = it)) }
    Setting("Counts", "Beside task lists", Modifier.toggleable(value.counts, role = Role.Switch) {
        settings.update(value.copy(counts = it))
    }) { Switch(value.counts) }
    Setting("Animations", "Also follows your phone’s setting", Modifier.toggleable(value.animations, role = Role.Switch) {
        settings.update(value.copy(animations = it))
    }) { Switch(value.animations) }
}

// Wrap the control below its label if the screen is narrow or the text is large.
@Composable
private fun ColorSetting(title: String, control: @Composable () -> Unit) {
    Line()
    FlowRow(Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(vertical = 3.dp),
        horizontalArrangement = Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically) {
        BasicText(title, Modifier.padding(end = 12.dp, top = 6.dp, bottom = 6.dp), StashType.button.copy(color = LocalStashColors.current.ink))
        control()
    }
}

@Composable
private fun Modes(mode: ColorMode, onSelect: (ColorMode) -> Unit) {
    val colors = LocalStashColors.current
    val selected = if (colors.isDark) Color(0xFF46464D) else Color.White
    val tabs = remember { TabTrack() }
    FlowRow(Modifier.selectableGroup().clip(RoundedCornerShape(12.dp)).background(colors.fill).padding(3.dp)
        .then(tabs.indicator(mode, selected, radius = 9.dp))) {
        for (option in ColorMode.entries) {
            val active = mode == option
            val shape = RoundedCornerShape(9.dp)
            Box(tabs.target(option)
                .clip(shape).selectable(active, role = Role.RadioButton) { onSelect(option) }
                .widthIn(min = 56.dp).heightIn(min = 36.dp).padding(horizontal = 10.dp, vertical = 4.dp),
                contentAlignment = Alignment.Center) {
                BasicText(option.label, style = StashType.button.copy(fontSize = 15.sp, color = if (active) colors.ink else colors.secondary))
            }
        }
    }
}

@Composable
private fun Accents(accent: Accent, onSelect: (Accent) -> Unit) {
    val colors = LocalStashColors.current
    FlowRow(Modifier.selectableGroup()) {
        for (option in Accent.entries) {
            val active = accent == option
            Box(Modifier.size(48.dp).clip(CircleShape).semantics { contentDescription = option.label }
                .selectable(active, role = Role.RadioButton) { onSelect(option) }, contentAlignment = Alignment.Center) {
                if (active) Box(Modifier.size(38.dp).border(2.dp, colors.ink, CircleShape))
                Box(Modifier.size(28.dp).background(option.light, CircleShape))
            }
        }
    }
}

@Composable
private fun Choice(title: String, first: String, second: String, isSecond: Boolean, onSelect: (Boolean) -> Unit) {
    val colors = LocalStashColors.current
    var expanded by remember { mutableStateOf(false) }
    Setting(title, null, Modifier.clickable(role = Role.Button) { expanded = true }) {
        Box {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                BasicText(if (isSecond) second else first, style = StashType.propertyValue.copy(color = colors.secondary))
                Icon(R.drawable.ic_chevron_down, StashSize.disclosure, colors.secondary)
            }
            if (expanded) Menu({ expanded = false }) {
                MenuItem(first, isChosen = !isSecond) { expanded = false; onSelect(false) }
                MenuItem(second, isChosen = isSecond) { expanded = false; onSelect(true) }
            }
        }
    }
}

@Composable
fun DefaultsPage(app: AppState) = SettingsLayout(app, "Defaults") {
    val colors = LocalStashColors.current
    var expanded by remember { mutableStateOf(false) }
    val notebook = app.library.state.notebook(app.defaultNotebook)
    var books by remember { mutableStateOf(false) }
    Setting("Notebook", null, Modifier.clickable(role = Role.Button) { books = true }) {
        Box {
            Row(Modifier.widthIn(max = 172.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                BasicText(notebook?.name ?: "No notebook", Modifier.weight(1f, fill = false), propertyStyle(notebook == null, colors.secondary),
                    maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                Icon(R.drawable.ic_chevron_down, StashSize.disclosure, colors.secondary)
            }
            if (books) Menu({ books = false }) {
                NotebookItems(app, notebook?.id) { app.chooseNotebook(it); books = false }
            }
        }
    }
    DefaultChoice("Note status", local.stash.model.NoteStatus.entries, app.defaultStatus, { it.label }, app::chooseStatus)
    Setting("Task priority", null, Modifier.clickable(role = Role.Button) { expanded = true }) {
        Box {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                BasicText(app.taskPriority.label, style = StashType.propertyValue.copy(color = colors.secondary))
                Icon(R.drawable.ic_chevron_down, StashSize.disclosure, colors.secondary)
            }
            if (expanded) Menu({ expanded = false }) {
                for (level in Priority.entries.reversed()) MenuItem(level.label, isChosen = level == app.taskPriority,
                    thumb = { Icon(R.drawable.ic_flag, StashSize.menuIcon, level.color(colors)) }) {
                    expanded = false
                    app.defaultPriority(level)
                }
            }
        }
    }
    DefaultChoice("Task length", listOf(30, 60, 90), app.taskLength, ::lengthLabel, app::defaultLength)
    DefaultChoice("Week starts on", listOf(false, true), app.sundayFirst,
        { if (it) "Sunday" else "Monday" }, app::startWeekOnSunday)
    Setting("Recognize dates", "Read “fri 3pm” in a task name",
        Modifier.toggleable(app.smartInput, role = Role.Switch, onValueChange = app::recognizeDates)) { Switch(app.smartInput) }
}

@Composable
internal fun <T> DefaultChoice(name: String, choices: List<T>, current: T, label: (T) -> String, choose: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val colors = LocalStashColors.current
    Setting(name, null, Modifier.clickable(role = Role.Button) { open = true }) {
        Box {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                BasicText(label(current), style = StashType.propertyValue.copy(color = colors.secondary))
                Icon(R.drawable.ic_chevron_down, StashSize.disclosure, colors.secondary)
            }
            if (open) Menu({ open = false }) {
                for (value in choices) MenuItem(label(value), isChosen = value == current) {
                    open = false
                    choose(value)
                }
            }
        }
    }
}
