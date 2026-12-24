package local.stash.app

import android.animation.ValueAnimator
import android.view.WindowManager.LayoutParams
import android.view.accessibility.AccessibilityManager
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.FlowRowScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties

@Composable
fun Icon(@DrawableRes icon: Int, size: Dp = StashSize.toolbarIcon, tint: Color = LocalStashColors.current.ink, modifier: Modifier = Modifier) =
    Image(painterResource(icon), contentDescription = null, modifier.size(size), colorFilter = ColorFilter.tint(tint))

@Composable
fun IconButton(@DrawableRes icon: Int, label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    Box(
        modifier.size(StashSize.control).clip(StashShape.control).background(if (pressed) LocalStashColors.current.pressed else Color.Transparent)
            .clickable(touches, null, role = Role.Button, onClick = onClick).semantics { contentDescription = label },
        Alignment.Center,
    ) { Icon(icon) }
}

@Composable
internal fun motionEnabled() = LocalAppearance.current.value.animations && ValueAnimator.areAnimatorsEnabled()

/** Fit related labels at one size. Android scales captions and headings differently at large text sizes. */
@Composable
internal fun fittingLabelSize(sample: String, style: TextStyle, available: Dp, minimum: TextUnit): TextUnit {
    val measure = rememberTextMeasurer()
    val pixels = with(LocalDensity.current) { available.roundToPx() }
    return remember(measure, sample, style, pixels, minimum) {
        val max = (style.fontSize.value * 2).toInt()
        val min = (minimum.value * 2).toInt()
        val size = (max downTo min).firstOrNull { halfPoints ->
            measure.measure(sample, style.copy(fontSize = (halfPoints / 2f).sp)).size.width <= pixels
        }
        if (size == null) minimum else (size / 2f).sp
    }
}

/** Small press feedback for primary actions and checkboxes. */
@Composable
internal fun Modifier.pressScale(source: MutableInteractionSource, down: Float): Modifier {
    val pressed by source.collectIsPressedAsState()
    if (!motionEnabled()) return this
    val scale by animateFloatAsState(if (pressed) down else 1f, tween(if (pressed) 70 else 155), label = "Press")
    return graphicsLayer { scaleX = scale; scaleY = scale }
}

/** The bar on top of a page. */
@Composable
fun Bar(title: String?, modifier: Modifier = Modifier, onBack: (() -> Unit)? = null, content: @Composable RowScope.() -> Unit) {
    val colors = LocalStashColors.current
    Row(
        modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = if (onBack == null) StashSize.pageInset else 6.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null) IconButton(R.drawable.ic_arrow_left, "Back", onClick = onBack)
        if (title != null) {
            BasicText(
                title, Modifier.weight(1f).semantics { heading() }, StashType.title.copy(color = colors.ink), maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        content()
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun Pill(
    label: String, isOn: Boolean = false, modifier: Modifier = Modifier, @DrawableRes icon: Int? = null, thumb: (@Composable () -> Unit)? = null,
    onHold: (() -> Unit)? = null, chevron: Boolean = false, count: Int? = null, tab: Modifier? = null, onClick: () -> Unit,
) {
    val colors = LocalStashColors.current
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val fill = when {
        pressed && !isOn -> colors.pressed
        tab != null -> Color.Transparent
        isOn -> colors.ink
        else -> colors.fill
    }
    // Draws smaller than what can be touched.
    Box(modifier.heightIn(min = StashSize.control).combinedClickable(touches, null, role = Role.Button,
        onLongClick = onHold, onClick = onClick), Alignment.Center) {
        Row(
            Modifier.heightIn(min = 38.dp).then(tab ?: Modifier).clip(RoundedCornerShape(19.dp)).background(fill)
                .semantics { selected = isOn }.padding(start = if (thumb == null) 14.dp else 7.dp, end = 14.dp),
            Arrangement.spacedBy(StashSize.pillGap), Alignment.CenterVertically,
        ) {
            val ink = if (isOn && (tab == null || thumb != null)) colors.background else colors.ink
            thumb?.invoke()
            if (icon != null) Icon(icon, StashSize.pillIcon, ink)
            BasicText(
                label, (if (chevron) Modifier.weight(1f, fill = false) else Modifier).widthIn(max = 200.dp),
                StashType.pill.copy(color = ink), maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (count != null) BasicText(count.toString(), style = StashType.medium.copy(
                color = if (isOn) ink.copy(alpha = .75f) else colors.secondary, fontSize = 15.sp,
            ))
            if (chevron) Icon(R.drawable.ic_chevron_down, StashSize.disclosure, ink)
        }
    }
}

// Some views move Add into the top bar. Only a floating button needs space below a message.
internal val LocalAddButtonVisible = staticCompositionLocalOf<MutableState<Boolean>> { error("Missing page frame") }

@Composable
fun AddButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val visible = LocalAddButtonVisible.current
    DisposableEffect(visible) {
        visible.value = true
        onDispose { visible.value = false }
    }
    val colors = LocalStashColors.current
    val touches = remember { MutableInteractionSource() }
    Box(
        modifier.padding(end = 18.dp, bottom = 16.dp).pressScale(touches, .93f)
            .shadow(10.dp, RoundedCornerShape(19.dp)).size(58.dp).background(colors.ink)
            .clickable(interactionSource = touches, role = Role.Button, onClick = onClick).semantics { contentDescription = label },
        Alignment.Center,
    ) { Icon(R.drawable.ic_plus, 26.dp, colors.background) }
}

internal fun Modifier.fieldSurface(colors: StashColors) =
    fillMaxWidth().clip(StashShape.control).background(colors.fill).padding(horizontal = StashSize.fieldInset)

/** One line of text to fill in. */
@Composable
fun Field(
    value: String, hint: String, modifier: Modifier = Modifier, action: ImeAction = ImeAction.Done, onDone: () -> Unit = {},
    type: KeyboardType = KeyboardType.Text, autofill: ContentType? = null, enabled: Boolean = true,
    style: TextStyle = StashType.body, onChange: (String) -> Unit,
) {
    // Anything but ordinary words is left as it is typed.
    val isText = type == KeyboardType.Text
    val colors = LocalStashColors.current
    BasicTextField(
        value, onChange, modifier.heightIn(min = StashSize.control).semantics {
            contentDescription = hint
            if (autofill != null) contentType = autofill
        },
        enabled, singleLine = true, visualTransformation = if (type == KeyboardType.Password) PasswordVisualTransformation() else VisualTransformation.None,
        textStyle = style.copy(color = colors.ink), cursorBrush = SolidColor(colors.accent),
        keyboardOptions = KeyboardOptions(
            if (isText) KeyboardCapitalization.Sentences else KeyboardCapitalization.None, autoCorrectEnabled = isText, keyboardType = type, imeAction = action,
        ), keyboardActions = KeyboardActions { if (action == ImeAction.Next) defaultKeyboardAction(action) else onDone() },
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) BasicText(hint, style = style.copy(color = colors.secondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
                field()
            }
        },
    )
}

/** A list of choices next to what was touched. */
@Composable
fun Menu(onDismiss: () -> Unit, keepKeyboard: Boolean = false, width: Dp = 260.dp, at: IntOffset? = null,
    content: @Composable () -> Unit) {
    val colors = LocalStashColors.current
    val margin = with(LocalDensity.current) { 10.dp.roundToPx() }
    // Give TalkBack a focusable window for swipe navigation. Keep the keyboard attached
    // to the field underneath it, otherwise the formatting bar and its menu disappear.
    val properties = when {
        !keepKeyboard -> PopupProperties(focusable = true)
        LocalContext.current.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled == true ->
            PopupProperties(flags = LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or LayoutParams.FLAG_ALT_FOCUSABLE_IM)
        else -> PopupProperties(focusable = false)
    }
    if (!properties.focusable) androidx.activity.compose.BackHandler(onBack = onDismiss)
    val pressed = at?.let { menuByPress(it) }
    val position = pressed ?: remember(margin, keepKeyboard) { NextTo(margin, keepKeyboard) }
    val maxHeight = with(LocalDensity.current) { pressed?.maxHeight?.toDp()?.coerceAtMost(480.dp) ?: 480.dp }
    Popup(position, onDismiss, properties) {
        val shape = StashShape.menu
        val animate = motionEnabled()
        val menuWidth = if (LocalDensity.current.fontScale > 1.05f) 290.dp else width
        val progress = remember { Animatable(if (animate) 0f else 1f) }
        LaunchedEffect(animate) {
            if (animate) progress.animateTo(1f, tween(150)) else progress.snapTo(1f)
        }
        Column(
            Modifier.graphicsLayer {
                scaleX = 0.94f + 0.06f * progress.value
                scaleY = scaleX
                alpha = 0.3f + 0.7f * progress.value
            }.shadow(12.dp, shape).background(colors.raised).border(1.dp, colors.line, shape).widthIn(190.dp, menuWidth)
                .heightIn(max = maxHeight).verticalScroll(rememberScrollState()).padding(StashSize.menuInset),
        ) { content() }
    }
}
private class NextTo(private val margin: Int, private val preferAbove: Boolean) : PopupPositionProvider {
    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
        val x = if (anchorBounds.center.x > windowSize.width / 2) anchorBounds.right - popupContentSize.width else anchorBounds.left
        val below = (!preferAbove || anchorBounds.top < popupContentSize.height + margin) &&
            anchorBounds.bottom + popupContentSize.height + margin <= windowSize.height
        val y = if (below) anchorBounds.bottom else anchorBounds.top - popupContentSize.height
        fun Int.inside(size: Int, window: Int) = coerceIn(margin, maxOf(margin, window - size - margin))
        return IntOffset(x.inside(popupContentSize.width, windowSize.width), y.inside(popupContentSize.height, windowSize.height))
    }
}

/** Keep the four shortcuts together even when larger system text needs two rows. */
@Composable
internal fun MenuTiles(content: @Composable FlowRowScope.() -> Unit) {
    val columns = if (LocalDensity.current.fontScale > 1.15f) 2 else 4
    FlowRow(
        Modifier.fillMaxWidth().padding(top = 2.dp, bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp), maxItemsInEachRow = columns, content = content,
    )
}

@Composable
internal fun RowScope.MenuTile(
    @DrawableRes icon: Int, label: String, description: String = label, tint: Color = LocalStashColors.current.ink, action: () -> Unit,
) {
    val colors = LocalStashColors.current
    Column(
        Modifier.weight(1f).clip(StashShape.menuRow).background(colors.fill)
            .clickable(role = Role.Button, onClick = action).semantics { contentDescription = description }
            .padding(horizontal = 2.dp, vertical = 10.dp),
        Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally,
    ) {
        Icon(icon, StashSize.toolbarIcon, tint)
        BasicText(label, Modifier.clearAndSetSemantics {}, StashType.label.copy(color = colors.ink, textAlign = TextAlign.Center))
    }
}

@Composable
internal fun MenuSeparator() = Line(Modifier.padding(horizontal = 10.dp, vertical = 5.dp))

/** Shared by popups, sheet choices and the editor's inline suggestions. */
@Composable
internal fun MenuRow(
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, indent: Int = 0,
    content: @Composable RowScope.() -> Unit,
) {
    Row(
        modifier.fillMaxWidth().clip(StashShape.menuRow).clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .heightIn(min = StashSize.control)
            .padding(start = StashSize.menuPadding + StashSize.menuIndent * indent, end = StashSize.menuPadding, top = 4.dp, bottom = 4.dp),
        Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically, content,
    )
}

@Composable
fun MenuItem(
    label: String, @DrawableRes icon: Int? = null, isChosen: Boolean = false, isDanger: Boolean = false, indent: Int = 0,
    thumb: (@Composable () -> Unit)? = null, detail: String? = null, enabled: Boolean = true, onClick: () -> Unit,
) {
    val colors = LocalStashColors.current
    val ink = if (!enabled) colors.secondary.copy(alpha = .5f) else if (isDanger) colors.danger else colors.ink
    MenuRow(onClick, Modifier.semantics { if (isChosen) selected = true }, enabled, indent) {
        thumb?.invoke()
        if (icon != null) Icon(icon, StashSize.menuIcon, ink)
        BasicText(label, Modifier.weight(1f), StashType.menuLabel(isChosen).copy(color = ink))
        if (detail != null) BasicText(detail, Modifier.widthIn(max = 120.dp), StashType.supporting.copy(color = colors.secondary), maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (isChosen) Icon(R.drawable.ic_check, StashSize.menuIcon, colors.accent)
    }
}
@Composable
fun MenuHeading(label: String) = BasicText(
    label, Modifier.padding(horizontal = StashSize.menuPadding, vertical = 8.dp).semantics { heading() }, StashType.label.copy(color = LocalStashColors.current.secondary),
)
@Composable
fun Line(modifier: Modifier = Modifier) = Spacer(modifier.fillMaxWidth().height(1.dp).background(LocalStashColors.current.line))
