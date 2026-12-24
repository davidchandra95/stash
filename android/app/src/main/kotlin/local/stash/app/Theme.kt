package local.stash.app

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/** The colors of the approved phone prototype, `documents/stash-2/phone.html`. */
@Immutable
data class StashColors(
    val background: Color,
    val ink: Color,
    val secondary: Color,
    val fill: Color,
    val pressed: Color,
    val line: Color,
    /** Menus and dialogs, over the page. */
    val raised: Color,
    val accent: Color,
    val danger: Color,
    val highlight: Color,
    val isDark: Boolean,
)

private val Light = StashColors(
    background = Color(0xFFFFFFFF),
    ink = Color(0xFF0C0C0D),
    secondary = Color(0xFF5C5C61),
    fill = Color(0xFFF3F3F4),
    pressed = Color(0xFFE7E7EA),
    line = Color(0xFFE5E5E8),
    raised = Color(0xFFFFFFFF),
    accent = Accent.BLUE.light,
    danger = Color(0xFFC32414),
    highlight = Color(0xFFFFE27A),
    isDark = false,
)
private val Dark = StashColors(
    background = Color(0xFF111112),
    ink = Color(0xFFF5F5F6),
    secondary = Color(0xFFA6A6AD),
    fill = Color(0xFF1E1E21),
    pressed = Color(0xFF2F2F34),
    line = Color(0xFF2A2A2E),
    raised = Color(0xFF1F1F22),
    accent = Accent.BLUE.dark,
    danger = Color(0xFFFF8F7D),
    highlight = Color(0xFF6B5400),
    isDark = true,
)

private fun figtree(weight: Int) =
    Font(R.font.figtree, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)))
private val Figtree = FontFamily(figtree(400), figtree(550), figtree(600), figtree(650), figtree(700), figtree(720), figtree(750))

object StashType {
    val title = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(750), fontSize = 28.sp, letterSpacing = (-0.03).em)
    val hero = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(750), fontSize = 34.sp, lineHeight = 36.sp, letterSpacing = (-0.035).em)
    val section = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(700), fontSize = 19.sp, lineHeight = 22.sp, letterSpacing = (-0.012).em)
    val body = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(400), fontSize = 16.sp)
    val medium = body.copy(fontWeight = FontWeight(550))
    val button = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(600), fontSize = 16.sp)
    val small = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(400), fontSize = 14.sp)
    val pill = button.copy(fontSize = 15.sp)
    val label = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(600), fontSize = 13.sp)
}

val LocalStashColors = staticCompositionLocalOf { Light }

fun Appearance.colors(systemDark: Boolean): StashColors =
    if (isDark(systemDark)) Dark.copy(accent = accent.dark) else Light.copy(accent = accent.light)

@Composable
fun StashTheme(settings: AppearanceSettings, content: @Composable () -> Unit) {
    val colors = settings.value.colors(isSystemInDarkTheme())
    CompositionLocalProvider(
        LocalAppearance provides settings,
        LocalStashColors provides colors,
        LocalTextSelectionColors provides TextSelectionColors(colors.accent, colors.accent.copy(alpha = 0.28f)),
        content = content,
    )
}
