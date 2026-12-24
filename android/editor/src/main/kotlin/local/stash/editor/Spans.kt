package local.stash.editor

import android.graphics.Canvas
import android.graphics.Paint
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.LeadingMarginSpan
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import kotlinx.serialization.json.JsonPrimitive
import local.stash.document.Mark

interface NoteSpan

/** The size, margins, marker and background of a block. */
data class BlockSpan(val style: BlockStyle, private val look: NoteLook) :
    MetricAffectingSpan(), NoteSpan, LeadingMarginSpan, LineHeightSpan.WithDensity {
    val before get() = (style.before * density).toInt()
    private val density get() = look.density
    private val textScale get() = look.textScale

    override fun updateMeasureState(paint: TextPaint) {
        paint.textSize = style.size * textScale
        paint.typeface = look.font(if (style.level > 0) 700 else if (style.bold) 600 else 400, false, style.kind == "codeBlock")
    }
    override fun updateDrawState(paint: TextPaint) {
        updateMeasureState(paint)
        paint.color = if (style.done) look.secondary else look.ink
        paint.isStrikeThruText = style.done
    }
    private val margin = run {
        val number = (style.marker as? Marker.Heading)?.number
        val label = if (number != null) "$number." else (style.marker as? Marker.Label)?.text
        val base = style.indent * density
        if (label == null) base.toInt() else {
            val paint = Paint().apply {
                textSize = this@BlockSpan.style.size * textScale
                typeface = look.font(if (number != null) 700 else 400, false, false)
            }
            val space = paint.measureText(label) + 9 * density
            (if (number != null) base + space else base + maxOf(0f, space - 28 * density)).toInt()
        }
    }
    override fun getLeadingMargin(first: Boolean) = margin

    override fun chooseHeight(text: CharSequence, start: Int, end: Int, spanTop: Int, top: Int, metrics: Paint.FontMetricsInt, paint: TextPaint) =
        chooseHeight(text, start, end, spanTop, top, metrics)
    override fun chooseHeight(text: CharSequence, start: Int, end: Int, spanTop: Int, top: Int, metrics: Paint.FontMetricsInt) {
        text as Spanned
        // Android also asks an empty last block about the line above it.
        if (start < end && text.getSpanStart(this) >= end) return
        val height = (style.lineHeight(look.lineSpacing) * textScale).toInt()
        val extra = height - (metrics.descent - metrics.ascent)
        // The drag handle sits on the line bottom. Put leading above the letters, keeping the
        // natural descent for text, emoji and inline objects. Only the first line has no predecessor.
        if (extra > 0) metrics.ascent -= if (start == 0) extra / 2 else extra
        if (start <= text.getSpanStart(this)) metrics.ascent -= before
        metrics.top = metrics.ascent
        metrics.bottom = metrics.descent
    }

    override fun drawLeadingMargin(
        canvas: Canvas, paint: Paint, x: Int, direction: Int, top: Int, baseline: Int, bottom: Int, text: CharSequence, start: Int, end: Int,
        first: Boolean, layout: Layout,
    ) {
        val marker = style.marker ?: return
        val isFirst = first && start == (text as Spanned).getSpanStart(this)
        if (!isFirst) return
        val color = paint.color
        val old = paint.style
        paint.style = Paint.Style.FILL
        paint.color = look.ink
        val oldSize = paint.textSize
        val oldWidth = paint.strokeWidth
        val oldFace = paint.typeface
        val right = x + margin.toFloat()
        // The middle of small letters.
        val middle = baseline - style.size * textScale * 0.27f
        when (marker) {
            is Marker.Bullet -> {
                paint.color = look.secondary
                paint.style = if (marker.depth % 2 == 0) Paint.Style.FILL else Paint.Style.STROKE
                canvas.drawCircle(right - 15 * density, middle, 2.8f * density, paint)
            }
            is Marker.Label -> {
                paint.color = look.secondary
                paint.textSize = style.size * textScale
                canvas.drawText(marker.text, right - 8 * density - paint.measureText(marker.text), baseline.toFloat(), paint)
            }
            is Marker.Task -> {
                val center = right - 22 * density
                paint.color = if (marker.done) look.checked else look.secondary
                paint.style = if (marker.done) Paint.Style.FILL else Paint.Style.STROKE
                paint.strokeWidth = 2 * density
                canvas.drawCircle(center, middle, (if (marker.done) 11 else 10) * density, paint)
                if (marker.done) {
                    paint.color = look.check
                    paint.strokeWidth = 2 * density
                    canvas.drawLine(center - 4 * density, middle, center - density, middle + 3 * density, paint)
                    canvas.drawLine(center - density, middle + 3 * density, center + 4 * density, middle - 3 * density, paint)
                }
            }
            Marker.Quote -> {
                paint.typeface = look.font(600, false, false)
                paint.textSize = minOf(style.size * textScale * 2.1f, 52 * density)
                canvas.drawText("“", right - 30 * density, baseline + 0.31f * paint.textSize, paint)
            }
            is Marker.Heading, is Marker.Section -> {
                val heading = marker as? Marker.Heading
                if (heading == null || heading.canFold) {
                    val cx = if (heading == null) right - 16 * density else x + 14 * density
                    val d = 4.5f * density
                    paint.color = look.secondary
                    paint.strokeWidth = 2 * density
                    val closed = heading?.folded ?: !(marker as Marker.Section).open
                    if (closed) {
                        canvas.drawLine(cx - d / 2, middle - d, cx + d / 2, middle, paint)
                        canvas.drawLine(cx + d / 2, middle, cx - d / 2, middle + d, paint)
                    } else {
                        canvas.drawLine(cx - d, middle - d / 2, cx, middle + d / 2, paint)
                        canvas.drawLine(cx, middle + d / 2, cx + d, middle - d / 2, paint)
                    }
                }
                if (heading?.number != null) {
                    val label = "${heading.number}."
                    paint.color = look.accent
                    paint.textSize = style.size * textScale
                    paint.typeface = look.font(700, false, false)
                    canvas.drawText(label, right - 8 * density - paint.measureText(label), baseline.toFloat(), paint)
                }
            }
        }
        paint.textSize = oldSize
        paint.strokeWidth = oldWidth
        paint.typeface = oldFace
        paint.color = color
        paint.style = old
    }
}

data class MarkSpan(val marks: List<Mark>, private val look: NoteLook) : MetricAffectingSpan(), NoteSpan {
    private fun has(name: String) = marks.any { it.type.name == name }
    override fun updateMeasureState(paint: TextPaint) {
        val weight = maxOf(paint.typeface?.weight ?: 400, if (has("bold")) 700 else 400)
        if (has("bold") || has("italic") || has("code")) paint.typeface = look.font(weight, has("italic"), has("code"))
        if (has("code")) paint.textSize *= 0.9f
        if (has("subscript") || has("superscript")) {
            paint.textSize *= 0.75f
            paint.baselineShift += (paint.textSize * if (has("subscript")) 0.2f else -0.45f).toInt()
        }
    }
    override fun updateDrawState(paint: TextPaint) {
        updateMeasureState(paint)
        if (has("strike")) paint.isStrikeThruText = true
        if (has("underline") || has("link")) paint.isUnderlineText = true
        foreground?.let { paint.color = it }
    }

    private val savedInk = marks.lastOrNull { it.type.name == "textStyle" }?.let { color(it, "color") }
    private val savedFill: Int? = marks.fold(if (has("code")) look.fill else null) { shown, mark ->
        when (mark.type.name) {
            "highlight" -> color(mark, "color") ?: look.highlight
            "textStyle" -> color(mark, "backgroundColor") ?: shown
            else -> shown
        }
    }
    // Resolve once per span. A color chosen on another device may be unreadable in this theme.
    private val foreground = savedInk?.let { if (savedFill == null) readableTint(it, look.page) else it }
        ?: look.accent.takeIf { has("link") || has("bodyTag") }

    /** [NoteEditText] draws this. Android would also fill the space around the paragraph. */
    val background = savedFill?.let { readableTint(it, foreground ?: look.ink) }

    private fun color(mark: Mark, key: String): Int? = (mark.attrs[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
        ?.takeIf { it.length == 7 && it[0] == '#' }?.drop(1)?.toIntOrNull(16)?.let { it or (0xFF shl 24) }
}

/** Space in the text that a table view covers. */
data class TableSpan(val height: Int) : ReplacementSpan(), NoteSpan {
    override fun getSize(paint: Paint, text: CharSequence, start: Int, end: Int, metrics: Paint.FontMetricsInt?): Int {
        metrics?.apply {
            ascent = -height
            descent = 0
            top = ascent
            bottom = 0
        }
        return 1
    }
    override fun draw(canvas: Canvas, text: CharSequence, start: Int, end: Int, x: Float, top: Int, y: Int, bottom: Int, paint: Paint) = Unit
}
data class LeafSpan(val label: String) : ReplacementSpan(), NoteSpan {
    private val shown = if (label == "horizontalRule") "――――――――" else "[$label]"
    override fun getSize(paint: Paint, text: CharSequence, start: Int, end: Int, metrics: Paint.FontMetricsInt?): Int {
        if (metrics != null) paint.getFontMetricsInt(metrics)
        return paint.measureText(shown).toInt()
    }
    override fun draw(canvas: Canvas, text: CharSequence, start: Int, end: Int, x: Float, top: Int, y: Int, bottom: Int, paint: Paint) =
        canvas.drawText(shown, x, y.toFloat(), paint)
}
