package local.stash.app

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.round
import androidx.compose.ui.window.PopupPositionProvider

/** Observe the press without taking a tap, scroll or drag away from the control. */
internal class HoldMenu(open: Boolean = false) {
    var visible by mutableStateOf(open)
        private set
    var at: IntOffset? = null
        private set
    private var down: IntOffset? = null
    private var bounds: LayoutCoordinates? = null

    val track = Modifier.onGloballyPositioned { bounds = it }.pointerInput(this) {
        awaitEachGesture {
            val press = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            down = bounds?.takeIf { it.isAttached }?.localToWindow(press.position)?.round()
            try {
                // A card can open its menu on release. Keep the press until the control has seen Up.
                do {
                    val event = awaitPointerEvent(PointerEventPass.Final)
                } while (event.changes.any { it.pressed })
            } finally {
                down = null
            }
        }
    }

    fun show() {
        at = down
        visible = true
    }

    fun close() { visible = false }
}

// Keyboard and accessibility actions, and menus restored after rotation, use the control's bounds.
private val menuSaver = Saver<HoldMenu, Boolean>(save = { if (it.visible) true else null }, restore = { HoldMenu(it) })

@Composable
internal fun rememberHoldMenu() = rememberSaveable(saver = menuSaver) { HoldMenu() }

/** Center the menu on the press. If neither side fits, scroll on the roomier side. */
internal class ByPress(private val point: IntOffset, private val area: IntRect, gap: Int) : PopupPositionProvider {
    private val above = point.y - gap - area.top
    private val below = area.bottom - point.y - gap
    val maxHeight = maxOf(above, below, 0)

    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
        val width = popupContentSize.width
        val height = popupContentSize.height
        val x = point.x - width / 2
        val y = if (height <= below || below >= above) area.bottom - below else area.top + above - height
        return IntOffset(x.coerceIn(area.left, maxOf(area.left, area.right - width)),
            y.coerceIn(area.top, maxOf(area.top, area.bottom - height)))
    }
}

@Composable
internal fun menuByPress(point: IntOffset): ByPress {
    val window = LocalWindowInfo.current.containerSize
    val insets = WindowInsets.safeDrawing
    val direction = LocalLayoutDirection.current
    return with(LocalDensity.current) {
        val margin = 10.dp.roundToPx()
        val area = IntRect(
            insets.getLeft(this, direction) + margin, insets.getTop(this) + margin,
            window.width - insets.getRight(this, direction) - margin, window.height - insets.getBottom(this) - margin,
        )
        ByPress(point, area, 10.dp.roundToPx())
    }
}
