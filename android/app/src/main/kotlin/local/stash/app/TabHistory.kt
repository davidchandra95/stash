package local.stash.app

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.collectLatest

/** Pages that can still be on screen when switching tabs, and the search they came from. */
internal class TabHistory {
    internal class Location {
        var search by mutableStateOf(false)
        var project by mutableStateOf<String?>(null)
        var pdfs by mutableStateOf(false)

        fun clear() {
            project = null
            pdfs = false
            search = false
        }
    }

    private val locations = Tab.entries.associateWith { Location() }
    var selected by mutableStateOf(Tab.Home)
        private set
    val current get() = locations.getValue(selected)
    val scrollToTop = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    fun select(tab: Tab, root: Boolean = false) {
        val reselected = selected == tab
        selected = tab
        if (root || reselected) {
            if (root || current.project != null || current.search) current.clear()
            else scrollToTop.tryEmit(Unit)
        }
    }

    fun closeProject(id: String) {
        for (location in locations.values) if (location.project == id) location.project = null
    }
}

// Only the visible root page listens. Returning to a tab or rotating must not repeat an old tap.
internal val LocalTabs = staticCompositionLocalOf<TabHistory> { error("Missing tab navigation") }

@Composable
private fun OnTabReselected(state: Any, scroll: suspend (animate: Boolean) -> Unit) {
    val tabs = LocalTabs.current
    val animations = motionEnabled()
    LaunchedEffect(tabs, state, animations) {
        tabs.scrollToTop.collectLatest { scroll(animations) }
    }
}

@Composable
internal fun rememberTabList(): LazyListState = rememberLazyListState().also { list ->
    OnTabReselected(list) { if (it) list.animateScrollToItem(0) else list.scrollToItem(0) }
}

@Composable
internal fun rememberTabGrid(initialIndex: Int = 0): LazyGridState = rememberLazyGridState(initialIndex).also { grid ->
    OnTabReselected(grid) { if (it) grid.animateScrollToItem(0) else grid.scrollToItem(0) }
}

@Composable
internal fun rememberTabScroll(initial: Int = 0): ScrollState = rememberScrollState(initial).also { scroll ->
    OnTabReselected(scroll) { if (it) scroll.animateScrollTo(0) else scroll.scrollTo(0) }
}
