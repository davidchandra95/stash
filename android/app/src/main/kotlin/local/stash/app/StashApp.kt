package local.stash.app

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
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
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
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
            is StashApplication.Opening.Ready -> Pages(opening.app)
            is StashApplication.Opening.Failed -> Box(Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing)) {
                Notice("Your library could not be opened. ${opening.message}") { NoticeButton("Try again", onClick = stash::open) }
            }
        }
    }
}

@Composable
private fun Pages(app: AppState) {
    val state by app.storage.shown.collectAsState()
    val open = app.note
    BackHandler(enabled = app.canGoBack) { app.goBack() }
    BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
        val short = maxHeight < 440.dp
        val hasKeyboard = WindowInsets.ime.getBottom(LocalDensity.current) > 0
        Column {
            Box(Modifier.weight(1f)) {
                // Keeps what a page remembers, such as how far it was scrolled, while a note covers it.
                val pages = rememberSaveableStateHolder()
                when {
                    open != null -> NotePage(app, state, open)
                    app.isSearching -> pages.SaveableStateProvider("search") { SearchPage(app, state) }
                    else -> pages.SaveableStateProvider(app.tab) {
                        when (app.tab) {
                            Tab.Home -> HomePage(app, state)
                            Tab.Notes -> NotesPage(app, state)
                            else -> LaterPage(app.tab)
                        }
                    }
                }
                app.toast?.let { ToastView(app, it, Modifier.align(Alignment.BottomCenter)) }
            }
            SaveNotice(app)
            if (open == null && !app.isSearching && !hasKeyboard) TabBar(app.tab, short, app::select)
        }
    }
}

@Composable
private fun ToastView(app: AppState, toast: AppState.Toast, modifier: Modifier) {
    val colors = LocalStashColors.current
    LaunchedEffect(toast) {
        delay(if (toast.undo == null) 3000 else 6000)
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

/** A page that comes in a later phase of the plan. */
@Composable
private fun LaterPage(tab: Tab) = Column(Modifier.fillMaxWidth()) {
    Bar(tab.label) {}
    BasicText("Not in this preview yet.", Modifier.padding(horizontal = 18.dp), StashType.body.copy(color = LocalStashColors.current.secondary))
}

@Composable
private fun TabBar(current: Tab, short: Boolean, onSelect: (Tab) -> Unit) {
    val colors = LocalStashColors.current
    Column {
        Spacer(Modifier.fillMaxWidth().height(1.dp).background(colors.line))
        Row(Modifier.fillMaxWidth().padding(6.dp).selectableGroup()) {
            for (tab in Tab.entries) TabButton(tab, tab == current, short, Modifier.weight(1f)) { onSelect(tab) }
        }
    }
}

@Composable
private fun TabButton(tab: Tab, selected: Boolean, short: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val icon = @Composable {
        val fill = if (selected) colors.ink else if (pressed) colors.pressed else Color.Transparent
        Box(
            Modifier.size(width = if (short) 36.dp else 56.dp, height = 30.dp).clip(RoundedCornerShape(15.dp)).background(fill),
            contentAlignment = Alignment.Center,
        ) {
            val tint = if (selected) colors.background else colors.secondary
            Image(painterResource(tab.icon), contentDescription = null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(tint))
        }
    }
    val label = @Composable {
        val style = StashType.label.copy(color = if (selected) colors.ink else colors.secondary)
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
