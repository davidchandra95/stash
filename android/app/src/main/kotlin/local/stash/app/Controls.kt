package local.stash.app

import androidx.annotation.DrawableRes
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties

@Composable
fun Icon(@DrawableRes icon: Int, size: Dp = 22.dp, tint: Color = LocalStashColors.current.ink, modifier: Modifier = Modifier) =
    Image(painterResource(icon), contentDescription = null, modifier.size(size), colorFilter = ColorFilter.tint(tint))

@Composable
fun IconButton(@DrawableRes icon: Int, label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    Box(
        modifier.size(48.dp).clip(RoundedCornerShape(14.dp)).background(if (pressed) LocalStashColors.current.pressed else Color.Transparent)
            .clickable(touches, null, role = Role.Button, onClick = onClick).semantics { contentDescription = label },
        Alignment.Center,
    ) { Icon(icon) }
}

/** The bar on top of a page. */
@Composable
fun Bar(title: String?, onBack: (() -> Unit)? = null, content: @Composable RowScope.() -> Unit) {
    val colors = LocalStashColors.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = if (onBack == null) 18.dp else 6.dp, end = 8.dp),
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
    onClick: () -> Unit,
) {
    val colors = LocalStashColors.current
    // Draws smaller than what can be touched.
    Box(modifier.heightIn(min = 48.dp).clickable(remember { MutableInteractionSource() }, null, role = Role.Button, onClick = onClick), Alignment.Center) {
        Row(
            Modifier.heightIn(min = 38.dp).clip(RoundedCornerShape(19.dp)).background(if (isOn) colors.ink else colors.fill)
                .semantics { selected = isOn }.padding(start = if (thumb == null) 14.dp else 7.dp, end = 14.dp),
            Arrangement.spacedBy(7.dp), Alignment.CenterVertically,
        ) {
            val ink = if (isOn) colors.background else colors.ink
            thumb?.invoke()
            if (icon != null) Icon(icon, 17.dp, ink)
            BasicText(
                label, Modifier.widthIn(max = 200.dp), StashType.button.copy(color = ink, fontSize = StashType.small.fontSize), maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
fun AddButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    Box(
        modifier.padding(end = 18.dp, bottom = 16.dp).shadow(10.dp, RoundedCornerShape(19.dp)).size(58.dp).background(colors.ink)
            .clickable(role = Role.Button, onClick = onClick).semantics { contentDescription = label },
        Alignment.Center,
    ) { Icon(R.drawable.ic_plus, 26.dp, colors.background) }
}

/** One line of text to fill in. */
@Composable
fun Field(
    value: String, hint: String, modifier: Modifier = Modifier, action: ImeAction = ImeAction.Done, onDone: () -> Unit = {}, onChange: (String) -> Unit,
) {
    val colors = LocalStashColors.current
    BasicTextField(
        value, onChange, modifier.heightIn(min = 48.dp).semantics { contentDescription = hint }, singleLine = true,
        textStyle = StashType.body.copy(color = colors.ink), cursorBrush = SolidColor(colors.accent),
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = action), keyboardActions = KeyboardActions { onDone() },
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) BasicText(hint, style = StashType.body.copy(color = colors.secondary), maxLines = 1)
                field()
            }
        },
    )
}

/** A list of choices next to what was touched. */
@Composable
fun Menu(onDismiss: () -> Unit, content: @Composable () -> Unit) {
    val colors = LocalStashColors.current
    val margin = with(LocalDensity.current) { 10.dp.roundToPx() }
    Popup(remember(margin) { NextTo(margin) }, onDismiss, PopupProperties(focusable = true)) {
        val shape = RoundedCornerShape(18.dp)
        Column(
            Modifier.shadow(12.dp, shape).background(colors.raised).border(1.dp, colors.line, shape).widthIn(200.dp, 290.dp)
                .heightIn(max = 480.dp).verticalScroll(rememberScrollState()).padding(6.dp),
        ) { content() }
    }
}
private class NextTo(private val margin: Int) : PopupPositionProvider {
    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
        val x = if (anchorBounds.center.x > windowSize.width / 2) anchorBounds.right - popupContentSize.width else anchorBounds.left
        val below = anchorBounds.bottom + popupContentSize.height + margin <= windowSize.height
        val y = if (below) anchorBounds.bottom else anchorBounds.top - popupContentSize.height
        fun Int.inside(size: Int, window: Int) = coerceIn(margin, maxOf(margin, window - size - margin))
        return IntOffset(x.inside(popupContentSize.width, windowSize.width), y.inside(popupContentSize.height, windowSize.height))
    }
}
@Composable
fun MenuItem(
    label: String, @DrawableRes icon: Int? = null, isChosen: Boolean = false, isDanger: Boolean = false, indent: Int = 0,
    thumb: (@Composable () -> Unit)? = null, onClick: () -> Unit,
) {
    val colors = LocalStashColors.current
    val ink = if (isDanger) colors.danger else colors.ink
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = 48.dp).semantics { if (isChosen) selected = true }
            .padding(start = (12 + indent * 16).dp, end = 12.dp, top = 4.dp, bottom = 4.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        thumb?.invoke()
        if (icon != null) Icon(icon, 20.dp, ink)
        BasicText(label, Modifier.weight(1f), StashType.body.copy(color = ink))
        if (isChosen) Icon(R.drawable.ic_check, 20.dp, colors.accent)
    }
}
@Composable
fun MenuHeading(label: String) = BasicText(
    label, Modifier.padding(horizontal = 12.dp, vertical = 8.dp).semantics { heading() }, StashType.label.copy(color = LocalStashColors.current.secondary),
)
@Composable
fun Line(modifier: Modifier = Modifier) = Spacer(modifier.fillMaxWidth().height(1.dp).background(LocalStashColors.current.line))
