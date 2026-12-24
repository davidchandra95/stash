package local.stash.app

import android.content.SharedPreferences
import androidx.compose.foundation.selection.toggleable
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role

/** Personal reading preferences. These never change the stored document. */
internal data class Writing(
    val font: Font = Font.SANS,
    val size: Size = Size.MEDIUM,
    val spacing: Spacing = Spacing.NORMAL,
    val markdown: Boolean = true,
) {
    enum class Font(val label: String) { SANS("Sans"), SERIF("Serif"), MONO("Mono") }
    enum class Size(val label: String, val sp: Float) { SMALL("Small", 15f), MEDIUM("Medium", 17f), LARGE("Large", 19f) }
    enum class Spacing(val label: String, val ratio: Float) { TIGHT("Tight", 1.45f), NORMAL("Normal", 1.6f), AIRY("Airy", 1.8f) }

    fun save(saved: SharedPreferences) {
        saved.edit().putString("noteFont", font.name).putString("noteSize", size.name)
            .putString("noteSpacing", spacing.name).putBoolean("markdown", markdown).apply()
    }

    companion object {
        fun read(saved: SharedPreferences) = Writing(
            Font.entries.find { it.name == saved.getString("noteFont", null) } ?: Font.SANS,
            Size.entries.find { it.name == saved.getString("noteSize", null) } ?: Size.MEDIUM,
            Spacing.entries.find { it.name == saved.getString("noteSpacing", null) } ?: Spacing.NORMAL,
            saved.getBoolean("markdown", true),
        )
    }
}

@Composable
internal fun WritingPage(app: AppState) = SettingsLayout(app, "Writing") {
    val value = app.writing
    DefaultChoice("Note font", Writing.Font.entries, value.font, { it.label }) { app.writeWith(value.copy(font = it)) }
    DefaultChoice("Text size", Writing.Size.entries, value.size, { it.label }) { app.writeWith(value.copy(size = it)) }
    DefaultChoice("Line spacing", Writing.Spacing.entries, value.spacing, { it.label }) { app.writeWith(value.copy(spacing = it)) }
    Setting("Markdown shortcuts", "Type # or - and a space", Modifier.toggleable(value.markdown, role = Role.Switch) {
        app.writeWith(value.copy(markdown = it))
    }) { Switch(value.markdown) }
}
