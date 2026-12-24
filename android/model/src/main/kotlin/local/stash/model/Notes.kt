package local.stash.model

import java.text.Normalizer
import java.time.Instant
import java.util.UUID
import kotlin.math.abs
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import local.stash.document.Node

fun newId(): String = UUID.randomUUID().toString()

/** The colors a notebook, project or habit can have. [hex] is how the library stores it. */
enum class Tint(val hex: String) {
    CORAL("#f4623a"), LIME("#7fbb3c"), BLUE("#4f86f7"), SKY("#3fb4dd"), VIOLET("#ac8cf5"),
    AMBER("#f5ae00"), TEAL("#2fb597"), PINK("#f071a9"), GREY("#a0a0ac");

    companion object {
        /** The closest one to any stored color, such as one picked in the current app. */
        fun of(hex: String): Tint {
            entries.firstOrNull { it.hex.equals(hex, ignoreCase = true) }?.let { return it }
            val color = hue(hex) ?: return GREY
            if (color.saturation <= 0.12) return GREY
            return entries.filter { it != GREY }.minBy {
                val apart = abs(hue(it.hex)!!.degrees - color.degrees)
                minOf(apart, 360 - apart)
            }
        }

        private class Hue(val degrees: Double, val saturation: Double)
        /** Null for greys and anything that is not a color. */
        private fun hue(hex: String): Hue? {
            val value = if (hex.length == 7) hex.drop(1).toIntOrNull(16) else null
            if (value == null) return null
            val r = (value shr 16 and 0xff) / 255.0
            val g = (value shr 8 and 0xff) / 255.0
            val b = (value and 0xff) / 255.0
            val top = maxOf(r, g, b)
            val range = top - minOf(r, g, b)
            if (range == 0.0) return null
            val sector = when (top) {
                r -> (g - b) / range
                g -> 2 + (b - r) / range
                else -> 4 + (r - g) / range
            }
            return Hue((sector * 60 + 360) % 360, range / top)
        }
    }
}

data class Notebook(
    val id: String = newId(), val name: String, val tint: Tint, val parentId: String? = null,
    val isLinked: Boolean = false,
)

/** [id] is how the library stores it. */
enum class NoteStatus(val id: String, val label: String, val tint: Tint) {
    ACTIVE("active", "Active", Tint.BLUE),
    ON_HOLD("onHold", "On hold", Tint.AMBER),
    COMPLETED("completed", "Completed", Tint.TEAL),
    DROPPED("dropped", "Dropped", Tint.GREY),
}

data class Note(
    val id: String = newId(),
    val title: String,
    val notebookIds: List<String> = emptyList(),
    val tags: List<String> = emptyList(),
    val status: NoteStatus? = null,
    val isPinned: Boolean = false,
    val isQuickAccess: Boolean = false,
    val isTrashed: Boolean = false,
    /** Its text is a Markdown file in a linked folder, which this app can't open yet. */
    val isLinked: Boolean = false,
    val updated: Instant,
    /** Null until the note is opened, so that a big library opens fast. Change it with [withContent]. */
    val content: Node? = null,
    /** The note's text on one line, for previews and search. */
    val text: String = "",
    /** Null without a checklist. */
    val progress: Progress? = null,
) {
    /** Checklist items done and in all. */
    data class Progress(val done: Int, val total: Int)

    val displayTitle: String get() = title.ifEmpty { "Untitled" }
    internal val searchTitle by lazy { title.folded() }
    internal val searchText by lazy { text.folded() }

    /** Also works out the text and progress. */
    fun withContent(content: Node): Note {
        val words = ArrayList<String>()
        var done = 0
        var total = 0
        content.descendants { node, _, _, _ ->
            if ((node.attrs["kind"] as? JsonPrimitive)?.contentOrNull == "task") {
                total++
                if ((node.attrs["checked"] as? JsonPrimitive)?.booleanOrNull == true) done++
            }
            if (!node.isTextblock) return@descendants true
            words += node.textContent.words()
            false
        }
        return copy(content = content, text = words.joinToString(" "), progress = if (total > 0) Progress(done, total) else null)
    }
}

private val spaces = Regex("[\\s\\u00A0]+")
internal fun String.words(): List<String> = split(spaces).filter { it.isNotEmpty() }

private val accents = Regex("\\p{Mn}+")
/** For search, where "Cafe" finds "café". */
internal fun String.folded(): String = Normalizer.normalize(this, Normalizer.Form.NFD).replace(accents, "").lowercase()
