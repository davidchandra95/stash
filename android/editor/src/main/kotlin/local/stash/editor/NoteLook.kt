package local.stash.editor

import android.content.Context
import android.graphics.Typeface

/** The colors and fonts of a note. */
class NoteLook(
    context: Context,
    val ink: Int = 0xFF0C0C0D.toInt(), val secondary: Int = 0xFF5C5C61.toInt(), val fill: Int = 0xFFF3F3F4.toInt(),
    val line: Int = 0xFFD5D5DA.toInt(), val accent: Int = 0xFF1B4DFF.toInt(), val highlight: Int = 0xFFFFE27A.toInt(),
    /** A checked box and its check mark. */
    val checked: Int = ink, val check: Int = 0xFFFFFFFF.toInt(),
    bodySize: Float = 17f, val lineSpacing: Float = 1.6f, val page: Int = 0xFFFFFFFF.toInt(),
    /** By weight. Italic and code use the fonts of the system. */
    private val typeface: (Int) -> Typeface = { Typeface.create(Typeface.SANS_SERIF, it, false) },
) {
    val density = context.resources.displayMetrics.density
    /** Follows the text size of the system. */
    val textScale = density * context.resources.configuration.fontScale * (bodySize / 17f)
    private val fonts = HashMap<Int, Typeface>()
    fun font(weight: Int, italic: Boolean, code: Boolean): Typeface =
        fonts.getOrPut(weight * 4 + (if (italic) 2 else 0) + if (code) 1 else 0) {
            if (code) Typeface.create(Typeface.MONOSPACE, weight, italic)
            else typeface(weight).let { if (italic) Typeface.create(it, Typeface.ITALIC) else it }
        }
}
