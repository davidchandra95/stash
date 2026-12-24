package local.stash.app

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.recalculateWindowInsets
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

enum class Tab(val label: String, @param:DrawableRes val icon: Int) {
    Home("Home", R.drawable.ic_home),
    Notes("Notes", R.drawable.ic_notes),
    Tasks("Tasks", R.drawable.ic_tasks),
    Calendar("Calendar", R.drawable.ic_calendar),
    Habits("Habits", R.drawable.ic_habits),
}

/** The frame around every page. */
@Composable
fun StashApp(stash: StashApplication) {
    val opening by stash.opening.collectAsState()
    Box(Modifier.fillMaxSize().background(LocalStashColors.current.background)) {
        when (val opening = opening) {
            StashApplication.Opening.Loading -> Unit
            is StashApplication.Opening.Ready -> CompositionLocalProvider(
                LocalTabs provides opening.app.tabs, LocalAddButtonVisible provides remember { mutableStateOf(false) },
            ) { Pages(opening.app) }
            is StashApplication.Opening.Failed -> Box(Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing)) {
                Notice("Your library could not be opened. ${opening.message}") { NoticeButton("Try again", onClick = stash::open) }
            }
        }
    }
}

@Composable
private fun Pages(app: AppState) {
    val state by app.storage.shown.collectAsState()
    val pdf = app.reader
    val open = app.note
    val taskId = app.taskId
    val linkedProject = app.linkedProject
    val projectId = linkedProject ?: app.projectId
    val habitId = app.habits.openId
    BackHandler(enabled = app.canGoBack) { app.goBack() }
    val fullScreen = pdf != null || taskId != null || habitId != null || app.settings != null ||
        (open != null && linkedProject == null) || (app.isSearching && projectId == null)
    // The keyboard covers the fixed tabs. A sheet owns its keyboard in a separate
    // window, so the list and Add button behind it must keep their resting bounds.
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.screenEdges)) {
        val inline = !fullScreen && app.tab == Tab.Home && projectId == null
        val page = when {
            fullScreen -> Modifier.imePadding()
            // Discount the tabs already under Home's keyboard.
            inline -> Modifier.recalculateWindowInsets()
            else -> Modifier
        }
        val message = if (inline) Modifier.imePadding() else Modifier
        Column(Modifier.weight(1f).fillMaxWidth().then(page)) {
            BoxWithConstraints(Modifier.weight(1f)) {
                val compact = maxHeight < 240.dp
                val short = maxHeight < 440.dp
                // Keeps what a page remembers, such as how far it was scrolled, while a note covers it.
                val pages = rememberSaveableStateHolder()
                PageMotion(app, state) {
                    when {
                        taskId != null -> key(taskId) { TaskPage(app, state, taskId) }
                        pdf != null -> key(pdf.id) { PdfReader(app, pdf) }
                        app.settings == SettingsPage.WRITING -> WritingPage(app)
                        linkedProject != null -> pages.SaveableStateProvider("linked:${app.tab}:${app.noteDepth}:$linkedProject") {
                            ProjectPage(app, state, linkedProject)
                        }
                        open != null -> NotePage(app, state, open, compact)
                        habitId != null -> key(habitId) { HabitPage(app, state, habitId) }
                        projectId != null -> pages.SaveableStateProvider("project:${app.tab}:$projectId") {
                            ProjectPage(app, state, projectId)
                        }
                        app.isSearching -> pages.SaveableStateProvider("search:${app.tab}") { SearchPage(app, state) }
                        app.settings == SettingsPage.MAIN -> Settings(app)
                        app.settings == SettingsPage.APPEARANCE -> AppearancePage(app)
                        app.settings == SettingsPage.DEFAULTS -> DefaultsPage(app)
                        app.settings == SettingsPage.NOTIFICATIONS -> NotificationsPage(app)
                        app.settings == SettingsPage.SYNC -> SyncPage(app)
                        else -> pages.SaveableStateProvider(app.tab) {
                            when (app.tab) {
                                Tab.Home -> HomePage(app, state)
                                Tab.Notes -> NotesPage(app, state)
                                Tab.Tasks -> TasksPage(app, state)
                                Tab.Calendar -> CalendarPage(app, state)
                                Tab.Habits -> HabitsPage(app, state)
                            }
                        }
                    }
                }
                if (app.reminders.showRecent) RecentReminders(app) { app.reminders.showRecent = false }
                app.quickTask?.let { QuickAddSheet(app, state, it) }
                app.toast?.let {
                    // Leave the formatting buttons accessible while the keyboard is open.
                    val hasKeyboard = keyboardOpen()
                    val space = when {
                        open != null && hasKeyboard && !short -> 56.dp
                        !hasKeyboard && LocalAddButtonVisible.current.value -> 70.dp
                        else -> 0.dp
                    }
                    key(it) { ToastView(app, it, message.align(Alignment.BottomCenter).padding(bottom = space).riseOnOpen(200)) }
                }
            }
            SaveNotice(app, message)
        }
        if (!fullScreen) BoxWithConstraints(Modifier.behindKeyboard()) {
            TabBar(app.tab, maxHeight < 440.dp) { app.select(it) }
        }
    }
}

@Composable
private fun ToastView(app: AppState, toast: AppState.Toast, modifier: Modifier) {
    val colors = LocalStashColors.current
    LaunchedEffect(toast) {
        delay(if (toast.undo == null) 3000 else UNDO_MILLIS)
        if (app.toast === toast) app.toast = null
    }
    Row(
        modifier.padding(horizontal = 14.dp, vertical = 14.dp).shadow(10.dp, RoundedCornerShape(14.dp)).background(colors.ink).heightIn(min = 48.dp)
            .padding(start = 18.dp, end = if (toast.undo == null) 18.dp else 4.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        BasicText(
            toast.message, Modifier.weight(1f, fill = false).padding(vertical = 8.dp).semantics { liveRegion = LiveRegionMode.Polite },
            StashType.body.copy(color = colors.background),
        )
        val undo = toast.undo ?: return@Row
        Box(
            Modifier.heightIn(min = 48.dp).clickable(role = Role.Button) { undo(); app.toast = null }.padding(horizontal = 14.dp), Alignment.Center,
        ) { BasicText("Undo", style = StashType.button.copy(color = colors.background)) }
    }
}

@Composable
private fun TabBar(current: Tab, short: Boolean, onSelect: (Tab) -> Unit) {
    val colors = LocalStashColors.current
    Column {
        Spacer(Modifier.fillMaxWidth().height(1.dp).background(colors.line))
        BoxWithConstraints(Modifier.fillMaxWidth().padding(6.dp)) {
            val gap = if (short) 46.dp else 6.dp
            val size = fittingLabelSize(
                Tab.Calendar.label, StashType.label.copy(fontWeight = FontWeight.Bold),
                maxWidth / Tab.entries.size - gap, 6.sp,
            )
            Row(Modifier.fillMaxWidth().selectableGroup()) {
                for (tab in Tab.entries) TabButton(tab, tab == current, short, size, Modifier.weight(1f)) { onSelect(tab) }
            }
        }
    }
}

@Composable
private fun TabButton(tab: Tab, selected: Boolean, short: Boolean, size: TextUnit, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val target = if (selected) 1f else 0f
    val progress = if (motionEnabled()) animateFloatAsState(target, tween(200), label = "Selected tab").value else target
    val icon = @Composable {
        val fill = if (!selected && pressed) colors.pressed else colors.ink.copy(alpha = progress)
        Box(
            Modifier.size(width = if (short) 36.dp else 56.dp, height = 30.dp).clip(RoundedCornerShape(15.dp)).background(fill),
            contentAlignment = Alignment.Center,
        ) {
            val tint = lerp(colors.secondary, colors.background, progress)
            Image(painterResource(tab.icon), contentDescription = null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(tint))
        }
    }
    val label = @Composable {
        val style = StashType.label.copy(color = if (selected) colors.ink else colors.secondary, fontSize = size,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.SemiBold)
        BasicText(tab.label, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    val button = modifier.heightIn(min = 48.dp)
        .selectable(selected, touches, indication = null, role = Role.Tab, onClick = onClick)
    if (short) {
        Row(button, Arrangement.Center, Alignment.CenterVertically) {
            icon()
            Spacer(Modifier.width(4.dp))
            label()
        }
    } else {
        Column(button, Arrangement.Center, Alignment.CenterHorizontally) {
            icon()
            Spacer(Modifier.height(3.dp))
            label()
        }
    }
}
