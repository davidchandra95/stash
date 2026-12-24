package local.stash.app

import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.exclude
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imeAnimationSource
import androidx.compose.foundation.layout.imeAnimationTarget
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/** Space the keyboard can actually cover starts above the navigation bar. */
internal val WindowInsets.Companion.screenEdges: WindowInsets
    @Composable get() = systemBars.union(displayCutout)

/** The current height changes every frame. The endpoints tell us what kind of keyboard it is. */
internal data class KeyboardMotion(val visible: Boolean, val from: Int, val to: Int) {
    // Android still reports "visible" in the last frames of a close, below
    // the navigation bar. A floating keyboard has no travel at either end.
    val floating get() = visible && from == 0 && to == 0

    /** A docked keyboard covers the tabs itself. A floating one needs them removed. */
    fun tabBarInset(height: Int, keyboard: Int): Int? {
        if (floating && keyboard == 0) return null
        // A hardware keyboard can leave just a thin Android control strip.
        return if (maxOf(from, to, keyboard) < height) keyboard else 0
    }

    fun controlsHeight(height: Int, keyboard: Int): Int {
        if (floating) return height
        if (keyboard == 0) return 0
        // A change from one keyboard size to another leaves the controls in place.
        if (from > 0 && to > 0) return height
        return (height * (keyboard.toFloat() / maxOf(keyboard, from, to))).roundToInt()
    }
}

// Read the endpoints with the visibility flag. Mixing a previous "visible"
// with new endpoints can hide the tabs for one frame.
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun keyboardMotion(): KeyboardMotion {
    val edges = WindowInsets.screenEdges
    val density = LocalDensity.current
    val from = WindowInsets.imeAnimationSource.exclude(edges).getBottom(density)
    val to = WindowInsets.imeAnimationTarget.exclude(edges).getBottom(density)
    return KeyboardMotion(WindowInsets.isImeVisible, from, to)
}

@Composable
internal fun keyboardOpen(): Boolean {
    val keyboard = WindowInsets.ime.exclude(WindowInsets.screenEdges)
    val density = LocalDensity.current
    val raised by remember(keyboard, density) { derivedStateOf { keyboard.getBottom(density) > 0 } }
    return raised || keyboardMotion().floating
}

/** Keep drawing under the keyboard. Android can uncover the tabs before reporting a new height. */
@Composable
internal fun Modifier.behindKeyboard(): Modifier {
    val motion = keyboardMotion()
    val keyboard = WindowInsets.ime.exclude(WindowInsets.screenEdges)
    val density = LocalDensity.current
    var height by remember { mutableIntStateOf(0) }
    val covered by remember(keyboard, density) {
        derivedStateOf { height > 0 && keyboard.getBottom(density) >= height }
    }
    val navigation = if (covered) Modifier.focusProperties { canFocus = false }
        .clearAndSetSemantics { hideFromAccessibility() } else Modifier
    return layout { measurable, constraints ->
        val tabs = measurable.measure(constraints)
        val inset = motion.tabBarInset(tabs.height, keyboard.getBottom(this))
        layout(tabs.width, minOf(constraints.maxHeight, tabs.height + (inset ?: 0))) {
            if (inset != null) tabs.place(0, 0)
        }
    }.onSizeChanged { height = it.height }.then(navigation)
}

/** Reveal the editor controls, or slide a header away when typing leaves little room. */
@Composable
internal fun Modifier.followKeyboard(collapseOnShortScreen: Boolean = false): Modifier {
    val window = LocalWindowInfo.current
    val edges = WindowInsets.screenEdges
    val keyboard = WindowInsets.ime.exclude(edges)
    val motion = keyboardMotion()
    return clipToBounds().layout { measurable, constraints ->
        val bar = measurable.measure(constraints)
        val current = keyboard.getBottom(this)
        val travel = motion.controlsHeight(bar.height, current)
        val height = if (collapseOnShortScreen) {
            val screen = window.containerSize.height - edges.getTop(this) - edges.getBottom(this)
            if (screen - maxOf(current, motion.from, motion.to) < 240.dp.roundToPx()) bar.height - travel else bar.height
        } else travel
        layout(bar.width, height) {
            if (height > 0) bar.place(0, if (collapseOnShortScreen) height - bar.height else 0)
        }
    }
}
