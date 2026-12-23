package local.stash.editortest

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.LeadingMarginSpan
import android.text.style.LineBackgroundSpan
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import kotlinx.serialization.json.JsonPrimitive
import local.stash.document.Mark

const val INK = 0xFF0C0C0D.toInt()
const val SECONDARY = 0xFF5C5C61.toInt()
const val FILL = 0xFFF3F3F4.toInt()
const val LINE = 0xFFD5D5DA.toInt()
const val ACCENT = 0xFF1B4DFF.toInt()
const val HIGHLIGHT = 0xFFFFE27A.toInt()

interface NoteSpan
private val fonts = HashMap<Int, Typeface>()
private fun font(weight: Int, italic: Boolean, code: Boolean) = fonts.getOrPut(weight * 4 + (if (italic) 2 else 0) + if (code) 1 else 0) {
    Typeface.create(if (code) Typeface.MONOSPACE else Typeface.SANS_SERIF, weight, italic)
}

/** The size, margins, marker and background of a block. */
data class BlockSpan(val style: BlockStyle, val density: Float) :
    MetricAffectingSpan(), NoteSpan, LeadingMarginSpan, LineHeightSpan.WithDensity, LineBackgroundSpan {
    override fun updateMeasureState(paint: TextPaint) {
        paint.textSize = style.size * density
        paint.typeface = font(if (style.level > 0) 700 else if (style.bold) 600 else 400, false, style.kind == "codeBlock")
    }
    override fun updateDrawState(paint: TextPaint) {
        updateMeasureState(paint)
        paint.color = if (style.done) SECONDARY else INK
        paint.isStrikeThruText = style.done
    }
    override fun getLeadingMargin(first: Boolean) = (style.indent * density).toInt()

    override fun chooseHeight(text: CharSequence, start: Int, end: Int, spanTop: Int, top: Int, metrics: Paint.FontMetricsInt, paint: TextPaint) =
        chooseHeight(text, start, end, spanTop, top, metrics)
    override fun chooseHeight(text: CharSequence, start: Int, end: Int, spanTop: Int, top: Int, metrics: Paint.FontMetricsInt) {
        text as Spanned
        val height = (style.lineHeight * density).toInt()
        val extra = height - (metrics.descent - metrics.ascent)
        if (extra > 0) {
            metrics.ascent -= extra / 2
            metrics.descent += extra - extra / 2
        }
        if (start <= text.getSpanStart(this)) metrics.ascent -= (style.before * density).toInt()
        if (end >= text.getSpanEnd(this)) metrics.descent += (style.after * density).toInt()
        metrics.top = metrics.ascent
        metrics.bottom = metrics.descent
    }

    override fun drawBackground(
        canvas: Canvas, paint: Paint, left: Int, right: Int, top: Int, baseline: Int, bottom: Int, text: CharSequence, start: Int, end: Int, line: Int,
    ) {
        val panel = style.panel ?: return
        val color = paint.color
        paint.color = FILL
        canvas.drawRect(left + panel * density, top.toFloat(), right.toFloat(), bottom.toFloat(), paint)
        paint.color = color
    }

    override fun drawLeadingMargin(
        canvas: Canvas, paint: Paint, x: Int, direction: Int, top: Int, baseline: Int, bottom: Int, text: CharSequence, start: Int, end: Int,
        first: Boolean, layout: Layout,
    ) {
        val marker = style.marker ?: return
        val isFirst = first && start == (text as Spanned).getSpanStart(this)
        if (!isFirst && marker != Marker.Quote) return
        val color = paint.color
        val old = paint.style
        paint.style = Paint.Style.FILL
        paint.color = INK
        val right = x + style.indent * density
        // The middle of small letters.
        val middle = baseline - style.size * density * 0.27f
        when (marker) {
            is Marker.Bullet -> {
                paint.style = if (marker.depth % 2 == 0) Paint.Style.FILL else Paint.Style.STROKE
                canvas.drawCircle(right - 15 * density, middle, 2.8f * density, paint)
            }
            is Marker.Label -> {
                paint.textSize = style.size * density
                canvas.drawText(marker.text, right - 8 * density - paint.measureText(marker.text), baseline.toFloat(), paint)
            }
            is Marker.Task -> {
                val center = right - 16 * density
                paint.color = if (marker.done) ACCENT else SECONDARY
                paint.style = if (marker.done) Paint.Style.FILL else Paint.Style.STROKE
                paint.strokeWidth = 1.6f * density
                canvas.drawCircle(center, middle, 9 * density, paint)
                if (marker.done) {
                    paint.color = Color.WHITE
                    paint.strokeWidth = 2 * density
                    canvas.drawLine(center - 4 * density, middle, center - density, middle + 3 * density, paint)
                    canvas.drawLine(center - density, middle + 3 * density, center + 4 * density, middle - 3 * density, paint)
                }
            }
            Marker.Quote -> canvas.drawRect(right - 16 * density, top.toFloat(), right - 13 * density, bottom.toFloat(), paint)
            is Marker.Section -> canvas.drawText(if (marker.open) "▾" else "▸", right - 22 * density, baseline.toFloat(), paint)
        }
        paint.color = color
        paint.style = old
    }
}

data class MarkSpan(val marks: List<Mark>) : MetricAffectingSpan(), NoteSpan {
    private fun has(name: String) = marks.any { it.type.name == name }
    override fun updateMeasureState(paint: TextPaint) {
        val weight = maxOf(paint.typeface?.weight ?: 400, if (has("bold")) 700 else 400)
        if (has("bold") || has("italic") || has("code")) paint.typeface = font(weight, has("italic"), has("code"))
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
        if (has("link") || has("bodyTag")) paint.color = ACCENT
        if (has("code")) paint.bgColor = FILL
        for (mark in marks) {
            if (mark.type.name == "highlight") paint.bgColor = color(mark, "color") ?: HIGHLIGHT
            if (mark.type.name != "textStyle") continue
            color(mark, "color")?.let { paint.color = it }
            color(mark, "backgroundColor")?.let { paint.bgColor = it }
        }
    }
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
