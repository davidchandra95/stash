package local.stash.app

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

enum class Tab(val label: String, @param:DrawableRes val icon: Int) {
    Home("Home", R.drawable.ic_home),
    Notes("Notes", R.drawable.ic_notes),
    Tasks("Tasks", R.drawable.ic_tasks),
    Calendar("Calendar", R.drawable.ic_calendar),
    Habits("Habits", R.drawable.ic_habits),
}

/** The frame around every page. Its pages are empty until their phase in the plan. */
@Composable
fun StashApp() {
    var tab by rememberSaveable { mutableStateOf(Tab.Home) }
    BackHandler(enabled = tab != Tab.Home) { tab = Tab.Home }
    BoxWithConstraints(Modifier.fillMaxSize().background(LocalStashColors.current.background)) {
        val short = maxHeight < 440.dp
        Column {
            Page(
                tab,
                Modifier.weight(1f).windowInsetsPadding(
                    WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal),
                ),
            )
            TabBar(tab, short) { tab = it }
        }
    }
}

@Composable
private fun Page(tab: Tab, modifier: Modifier) {
    val colors = LocalStashColors.current
    Column(modifier.fillMaxWidth().padding(horizontal = 18.dp)) {
        Box(Modifier.heightIn(min = 56.dp), contentAlignment = Alignment.CenterStart) {
            BasicText(tab.label, Modifier.semantics { heading() }, StashType.title.copy(color = colors.ink))
        }
        BasicText("Nothing here yet.", style = StashType.body.copy(color = colors.secondary))
    }
}

@Composable
private fun TabBar(current: Tab, short: Boolean, onSelect: (Tab) -> Unit) {
    val colors = LocalStashColors.current
    Column(
        Modifier.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)),
    ) {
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
