package local.stash.app

import androidx.compose.foundation.isSystemInDarkTheme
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
    val pressed: Color,
    val line: Color,
)

private val Light = StashColors(
    background = Color(0xFFFFFFFF),
    ink = Color(0xFF0C0C0D),
    secondary = Color(0xFF5C5C61),
    pressed = Color(0xFFE7E7EA),
    line = Color(0xFFE5E5E8),
)
private val Dark = StashColors(
    background = Color(0xFF111112),
    ink = Color(0xFFF5F5F6),
    secondary = Color(0xFFA6A6AD),
    pressed = Color(0xFF2F2F34),
    line = Color(0xFF2A2A2E),
)

private fun figtree(weight: Int) =
    Font(R.font.figtree, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)))
private val Figtree = FontFamily(figtree(400), figtree(600), figtree(700), figtree(750))

object StashType {
    val title = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(750), fontSize = 28.sp, letterSpacing = (-0.03).em)
    val body = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(400), fontSize = 16.sp)
    val label = TextStyle(fontFamily = Figtree, fontWeight = FontWeight(600), fontSize = 13.sp)
}

val LocalStashColors = staticCompositionLocalOf { Light }

@Composable
fun StashTheme(content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalStashColors provides if (isSystemInDarkTheme()) Dark else Light, content = content)
}
