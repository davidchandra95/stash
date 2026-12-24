package local.stash.app

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.withSaveLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

internal const val TAB_RISE_DP = 4
internal const val TAB_ENTER_MS = 300
private val slide = CubicBezierEasing(.23f, 1f, .32f, 1f)
internal val pageEaseOut = CubicBezierEasing(0f, 0f, .58f, 1f)

/** Measure the actual targets, including unequal labels and the landscape icon positions.
 * Read the animation during drawing only. Scrolling and resizing move the targets directly. */
internal class TabTrack {
    private var row: LayoutCoordinates? = null
    private val bounds = mutableStateMapOf<Any, Rect>()
    private var previous: Any? = null
    private val layer by lazy { Paint() }
    private var lastDrawn: Rect? = null

    @Composable
    fun target(id: Any): Modifier {
        DisposableEffect(this, id) { onDispose { bounds.remove(id) } }
        return Modifier.onGloballyPositioned { tab ->
            val parent = row ?: return@onGloballyPositioned
            if (parent.isAttached) bounds[id] = parent.localBoundingBoxOf(tab, clipBounds = false)
        }
    }

    @Composable
    fun indicator(
        selection: Any, color: Color = LocalStashColors.current.ink, underlineInset: Dp? = null,
        resting: Color? = null, radius: Dp? = null, tint: Color? = null,
    ): Modifier {
        val enabled = motionEnabled()
        val start = remember(selection, enabled) { lastDrawn.takeIf { enabled && previous != selection } }
        val progress = remember(selection, enabled) { Animatable(if (start == null) 1f else 0f) }
        SideEffect { previous = selection }
        LaunchedEffect(progress) {
            if (start != null) progress.animateTo(1f, tween(200, easing = slide))
        }
        return Modifier.onPlaced { row = it }.drawWithContent {
            if (resting != null) for (rect in bounds.values) {
                drawRoundRect(resting, rect.topLeft, rect.size, CornerRadius(rect.height / 2))
            }
            val target = bounds[selection]
            val rect = if (target != null && start != null) lerp(start, target, progress.value) else target
            lastDrawn = rect
            if (rect == null) {
                drawContent()
                return@drawWithContent
            }
            if (underlineInset != null) {
                val inset = underlineInset.toPx()
                val height = 3.dp.toPx()
                drawRoundRect(color, Offset(rect.left + inset, rect.bottom - height),
                    Size(rect.width - 2 * inset, height), CornerRadius(height / 2))
            } else {
                drawRoundRect(color, rect.topLeft, rect.size, CornerRadius(radius?.toPx() ?: rect.height / 2))
            }
            // Tint only the part of each icon or label under the moving capsule.
            // An independently timed color fade can leave a white icon on white.
            if (tint == null) drawContent() else {
                drawContext.canvas.withSaveLayer(Rect(Offset.Zero, size), layer) {
                    drawContent()
                    drawRoundRect(tint, rect.topLeft, rect.size, CornerRadius(rect.height / 2), blendMode = BlendMode.SrcAtop)
                }
            }
        }
    }
}

/** Animate only a change of selection, without replacing the scroll state or replaying on mount. */
@Composable
internal fun Modifier.tabReveal(selection: Any): Modifier {
    if (!motionEnabled()) return this
    val previous = remember { mutableStateOf(selection) }
    val progress = remember(selection) { Animatable(if (previous.value != selection) 0f else 1f) }
    SideEffect { previous.value = selection }
    LaunchedEffect(progress) {
        if (progress.value < 1f) progress.animateTo(1f, tween(TAB_ENTER_MS, easing = pageEaseOut))
    }
    return graphicsLayer {
        alpha = progress.value
        translationY = TAB_RISE_DP.dp.toPx() * (1f - progress.value)
    }
}
