package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import local.stash.model.Notebook
import local.stash.model.Tint

/** From light to dark, and the color of text on the lightest one. */
class Shades(light: Long, middle: Long, dark: Long, darkest: Long, ink: Long) {
    val light = Color(light)
    val middle = Color(middle)
    val dark = Color(dark)
    val darkest = Color(darkest)
    val ink = Color(ink)
}
private val palette = mapOf(
    Tint.CORAL to Shades(0xFFFF8F6B, 0xFFF4623A, 0xFFC93F1B, 0xFF7A1F08, 0xFF360C00),
    Tint.LIME to Shades(0xFFB5DE7C, 0xFF7FBB3C, 0xFF467F1A, 0xFF234D0A, 0xFF102603),
    Tint.BLUE to Shades(0xFF93B7FF, 0xFF4F86F7, 0xFF1F55D6, 0xFF0B2A86, 0xFF04123F),
    Tint.SKY to Shades(0xFF8FDCF5, 0xFF3FB4DD, 0xFF0C789F, 0xFF054763, 0xFF022130),
    Tint.VIOLET to Shades(0xFFD3BFFF, 0xFFAC8CF5, 0xFF7650D8, 0xFF3F1F94, 0xFF1D0A52),
    Tint.AMBER to Shades(0xFFFFD24A, 0xFFF5AE00, 0xFFC97F00, 0xFF6B3F00, 0xFF2E1A00),
    Tint.TEAL to Shades(0xFF83DFC7, 0xFF2FB597, 0xFF0B7F69, 0xFF03483C, 0xFF00261F),
    Tint.PINK to Shades(0xFFFFB0D3, 0xFFF071A9, 0xFFC23575, 0xFF741240, 0xFF35051C),
    Tint.GREY to Shades(0xFFCDCDD6, 0xFFA0A0AC, 0xFF6B6B78, 0xFF393943, 0xFF17171C),
)
val Tint?.shades: Shades get() = palette.getValue(this ?: Tint.GREY)

/** Paper in the color of a notebook, with waves that are always the same for one [seed]. */
fun Modifier.cover(tint: Tint?, seed: String, waves: Float = 0.46f): Modifier = drawWithCache {
    val colors = tint.shades
    var hash = 7
    for (letter in seed) hash = (hash * 31 + letter.code) % 9973
    val top = size.height * (1 - waves)
    val x = { value: Float -> value / 200 * size.width }
    val y = { value: Float -> top + value / 100 * size.height * waves }
    val paths = List(3) { index ->
        val middle = 14f + index * 28
        val swing = (9 + (hash shr index) % 15) * if ((hash shr (index + 2)) % 2 == 1) 1f else -1f
        Path().apply {
            moveTo(0f, y(middle + swing * 0.4f))
            cubicTo(x(30f), y(middle - swing), x(62f), y(middle - swing * 0.7f), x(100f), y(middle))
            // The second bend mirrors the first.
            cubicTo(x(138f), y(middle + swing * 0.7f), x(170f), y(middle + swing * 1.3f), x(200f), y(middle - swing * 0.5f))
            lineTo(size.width, size.height)
            lineTo(0f, size.height)
            close()
        }
    }
    val fills = listOf(colors.middle, colors.dark, colors.darkest)
    onDrawBehind {
        drawRect(colors.light)
        for ((path, fill) in paths.zip(fills)) drawPath(path, fill)
    }
}

@Composable
fun Thumb(tint: Tint?, seed: String, size: Dp, modifier: Modifier = Modifier) =
    Box(modifier.size(size).clip(RoundedCornerShape(size * 0.26f)).cover(tint, seed, 0.72f))

@Composable
fun Badge(notebook: Notebook?, modifier: Modifier = Modifier, onCover: Boolean = false) {
    if (notebook == null) return
    ToneBadge(notebook.name, notebook.tint, modifier, onCover = onCover)
}

@Composable
internal fun ToneBadge(label: String, tint: Tint?, modifier: Modifier = Modifier, icon: Int? = null,
    onCover: Boolean = false, large: Boolean = false,
) {
    val colors = tint.shades
    val isDark = LocalStashColors.current.isDark && !onCover
    val fill = when {
        onCover -> Color(0xE8FFFFFF)
        isDark -> lerp(Color(0xFF141416), colors.dark, 0.52f)
        else -> lerp(Color.White, colors.light, 0.46f)
    }
    val height = if (large) 32.dp else 23.dp
    Row(
        modifier.widthIn(max = if (large) 180.dp else 130.dp).heightIn(min = height)
            .background(fill, RoundedCornerShape(height / 2)).padding(horizontal = if (large) 12.dp else 9.dp),
        Arrangement.spacedBy(4.dp), Alignment.CenterVertically,
    ) {
        val ink = if (isDark) lerp(Color.White, colors.light, 0.45f) else colors.ink
        if (icon != null) Icon(icon, 14.dp, ink)
        BasicText(label, style = StashType.label.copy(color = ink, fontWeight = FontWeight(650)), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
internal fun TagBadge(tag: String, ink: Color = LocalStashColors.current.secondary) {
    val colors = LocalStashColors.current
    BasicText(
        "#$tag", Modifier.background(colors.pressed, RoundedCornerShape(9.dp)).padding(horizontal = 9.dp, vertical = 2.dp),
        StashType.pill.copy(color = ink),
    )
}
