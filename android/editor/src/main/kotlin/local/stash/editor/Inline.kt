package local.stash.editor

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.text.TextPaint
import android.text.TextUtils
import android.text.style.ReplacementSpan
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import local.stash.document.Node

/** What a link in a note leads to. */
sealed interface NoteLink {
    data class Note(val id: String) : NoteLink
    data class Task(val id: String) : NoteLink
    data class Address(val href: String) : NoteLink
}

/** What a note needs from the app around it. */
interface NoteActions {
    /** What a note is called now. Null when it is gone. */
    fun title(note: String): String? = null
    fun taskTitle(id: String): String? = null
    fun open(link: NoteLink) = Unit
    fun numbering(position: Int) = Unit
    fun reference(position: Int) = Unit
    /** Pictures from the keyboard or the clipboard. [permission] has to be kept until they are read. */
    fun addPictures(from: List<android.net.Uri>, permission: Any?) = Unit
    object None : NoteActions
}

/** A picture in a line of text. */
internal class PictureSpan(val node: Node, private val indent: Int, private val view: NoteEditText) : ReplacementSpan(), NoteSpan {
    private val source = node.string("src").orEmpty()
    private val natural = Pictures.size(source)!!
    private val density = view.resources.displayMetrics.density
    val ratio = natural.width.toFloat() / natural.height
    private val shape = Path()
    private val box = RectF()

    val limit: Float get() = max(MIN_WIDTH * density, view.room - indent * density)
    val smallest: Float get() = min(limit, max(MIN_WIDTH, MIN_HEIGHT * ratio) * density)
    val width: Int get() {
        val stored = node.number("width") ?: node.number("height")?.let { it * ratio } ?: natural.width.toFloat()
        return min(limit, view.previewWidth(this) ?: (stored * density)).roundToInt().coerceAtLeast(1)
    }
    val height: Int get() = (width / ratio).roundToInt().coerceAtLeast(1)

    override fun getSize(paint: Paint, text: CharSequence, start: Int, end: Int, metrics: Paint.FontMetricsInt?): Int {
        metrics?.apply {
            ascent = -height
            descent = 0
            top = ascent
            bottom = 0
        }
        return width
    }
    override fun draw(canvas: Canvas, text: CharSequence, start: Int, end: Int, x: Float, top: Int, y: Int, bottom: Int, paint: Paint) {
        box.set(x, (y - height).toFloat(), x + width, y.toFloat())
        val pixels = Pictures.pixels(source) { view.redraw(this) }
        if (pixels == null) {
            val color = paint.color
            paint.color = view.host.look.fill
            canvas.drawRoundRect(box, RADIUS * density, RADIUS * density, paint)
            paint.color = color
            return
        }
        canvas.save()
        shape.rewind()
        shape.addRoundRect(box, RADIUS * density, RADIUS * density, Path.Direction.CW)
        canvas.clipPath(shape)
        canvas.drawBitmap(pixels, null, box, smooth)
        canvas.restore()
    }
    override fun equals(other: Any?) = other is PictureSpan && view === other.view && indent == other.indent && node == other.node
    override fun hashCode() = node.hashCode()

    companion object {
        const val RADIUS = 8
        const val MIN_WIDTH = 32f
        const val MIN_HEIGHT = 24f
        private val smooth = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
        /** Null shows a label instead. */
        fun of(node: Node, indent: Int, view: NoteEditText): PictureSpan? =
            if (node.type.name == "image" && node.string("src")?.let(Pictures::size) != null) PictureSpan(node, indent, view) else null
    }
}

/** The name of another note or a task, which looks like any other link. */
internal data class ReferenceSpan(val title: String, private val indent: Int, private val view: NoteEditText) : ReplacementSpan(), NoteSpan {
    private val room get() = max(40 * view.resources.displayMetrics.density, view.room - indent * view.resources.displayMetrics.density)
    override fun getSize(paint: Paint, text: CharSequence, start: Int, end: Int, metrics: Paint.FontMetricsInt?): Int {
        if (metrics != null) paint.getFontMetricsInt(metrics)
        return min(room, paint.measureText(title)).roundToInt()
    }
    override fun draw(canvas: Canvas, text: CharSequence, start: Int, end: Int, x: Float, top: Int, y: Int, bottom: Int, paint: Paint) {
        val link = TextPaint(paint).apply { color = view.host.look.accent; isUnderlineText = true }
        // A long title ends at the edge of the page.
        val shown = if (paint.measureText(title) > room) TextUtils.ellipsize(title, link, room, TextUtils.TruncateAt.END) else title
        canvas.drawText(shown, 0, shown.length, x, y.toFloat(), link)
    }
}
