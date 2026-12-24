package local.stash.app

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

enum class ColorMode(val label: String) { AUTO("Auto"), LIGHT("Light"), DARK("Dark") }

enum class Accent(val label: String, val light: Color, val dark: Color) {
    BLUE("Blue", Color(0xFF1B4DFF), Color(0xFF8EA6FF)),
    VIOLET("Violet", Color(0xFF7650D8), Color(0xFFBBA4FF)),
    TEAL("Teal", Color(0xFF08705D), Color(0xFF5FD3B9)),
    CORAL("Coral", Color(0xFFC23A17), Color(0xFFFF9D80)),
    PINK("Pink", Color(0xFFB8296A), Color(0xFFFF9CC8)),
}

data class Appearance(
    val mode: ColorMode = ColorMode.AUTO,
    val accent: Accent = Accent.BLUE,
    val checkboxLeft: Boolean = false,
    val compact: Boolean = false,
    val counts: Boolean = true,
    val animations: Boolean = true,
) {
    fun isDark(systemDark: Boolean) = when (mode) {
        ColorMode.AUTO -> systemDark
        ColorMode.LIGHT -> false
        ColorMode.DARK -> true
    }

    companion object {
        fun read(values: Map<String, *>) = Appearance(
            mode = ColorMode.entries.firstOrNull { it.name == values["colorMode"] } ?: ColorMode.AUTO,
            accent = Accent.entries.firstOrNull { it.name == values["accent"] } ?: Accent.BLUE,
            checkboxLeft = values["checkboxLeft"] as? Boolean ?: false,
            compact = values["compact"] as? Boolean ?: false,
            counts = values["counts"] as? Boolean ?: true,
            animations = values["animations"] as? Boolean ?: true,
        )
    }
}

/** Like cover/list view, these choices belong to this phone and never change the library. */
class AppearanceSettings(private val saved: SharedPreferences) {
    var value by mutableStateOf(Appearance.read(saved.all))
        private set

    fun update(next: Appearance) {
        saved.edit().putString("colorMode", next.mode.name).putString("accent", next.accent.name)
            .putBoolean("checkboxLeft", next.checkboxLeft).putBoolean("compact", next.compact)
            .putBoolean("counts", next.counts).putBoolean("animations", next.animations).apply()
        value = next
    }
}

val LocalAppearance = staticCompositionLocalOf<AppearanceSettings> { error("Missing appearance settings") }
