package local.stash.editor

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.text.Layout
import android.widget.HorizontalScrollView
import android.widget.ScrollView

/** One snapshot per text field. Only read the projections and labels on the search thread. */
class FindText(val projection: Projection, val base: Int, val labels: Map<Int, String> = emptyMap())

class Match(val field: Int, val from: Int, val to: Int, val position: Int)

/** Match visible text across styles, never across paragraphs, pictures or separate cells. */
fun findMatches(fields: List<FindText>, query: String): List<Match> {
    if (query.isEmpty() || OBJECT in query) return emptyList()
    val matches = ArrayList<Match>()
    for ((index, field) in fields.withIndex()) {
        for (block in field.projection.blocks) {
            if (!block.isText) continue
            val text = block.text
            var at = text.indexOf(query, ignoreCase = true)
            while (at >= 0) {
                val start = block.start + at
                matches.add(Match(index, start, start + query.length, field.base + block.docStart + at))
                at = text.indexOf(query, at + 1, ignoreCase = true)
            }
        }
        // A note or task link is a single character in the editor, regardless of its label.
        for ((at, label) in field.labels) {
            if (label.contains(query, ignoreCase = true)) matches.add(Match(index, at, at + 1, field.base + field.projection.doc(at)))
        }
    }
    matches.sortBy { it.position }
    return matches
}

/** Draw over the existing backgrounds without changing the note, its styles or the selection. */
internal class FindHighlights(val matches: List<Match>) {
    var current: Match? = null
    private val path = Path()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    fun draw(canvas: Canvas, layout: Layout, clip: Rect, view: NoteEditText) {
        if (!canvas.getClipBounds(clip)) return
        val first = layout.getLineForVertical(clip.top)
        val last = layout.getLineForVertical(clip.bottom)
        val from = layout.getLineStart(first)
        val to = layout.getLineEnd(last)
        val look = view.host.look
        // Match ends increase within each field, including overlapping results.
        var index = matches.binarySearch { if (it.to <= from) -1 else 1 }.inv()
        while (index < matches.size) {
            val match = matches[index++]
            if (match.from >= to) break
            if (match.to > layout.text.length) continue
            val block = view.projection.blocks[view.projection.indexAtText(match.from)]
            val size = block.style.size * look.textScale
            layout.getSelectionPath(match.from, match.to, path)
            val startLine = maxOf(first, layout.getLineForOffset(match.from))
            val endLine = minOf(last, layout.getLineForOffset(match.to - 1))
            for (line in startLine..endLine) {
                // The full line may include paragraph spacing or a tall inline picture.
                val baseline = layout.getLineBaseline(line)
                val top = maxOf(layout.getLineTop(line).toFloat(), baseline - size)
                val bottom = minOf(layout.getLineBottom(line).toFloat(), baseline + size * 0.35f)
                canvas.save()
                canvas.clipRect(0f, top, layout.width.toFloat(), bottom)
                paint.color = look.highlight
                canvas.drawPath(path, paint)
                canvas.restore()
            }
        }
        // Draw last so an overlapping match cannot cover the active underline.
        val selected = current ?: return
        if (selected.to <= from || selected.from >= to || selected.to > layout.text.length) return
        layout.getSelectionPath(selected.from, selected.to, path)
        paint.color = look.accent
        for (line in layout.getLineForOffset(selected.from)..layout.getLineForOffset(selected.to - 1)) {
            val bottom = layout.getLineBaseline(line) + 5 * look.density
            canvas.save()
            canvas.clipRect(0f, bottom - 2 * look.density, layout.width.toFloat(), bottom)
            canvas.drawPath(path, paint)
            canvas.restore()
        }
    }
}

/** A separate field for each cell lets the table scroll sideways to the current result. */
class NoteSearch internal constructor(private val fields: List<NoteEditText>) {
    private val texts = fields.map { field ->
        val text = field.text
        val labels = text.getSpans(0, text.length, ReferenceSpan::class.java).associate { text.getSpanStart(it) to it.title }
        FindText(field.projection, field.base, labels)
    }
    private var current: Match? = null

    fun find(query: String) = findMatches(texts, query)

    fun highlight(matches: List<Match>) {
        for ((index, group) in matches.groupBy { it.field }) {
            fields[index].highlights = FindHighlights(group)
        }
    }

    fun clear() {
        current = null
        for (field in fields) if (field.highlights != null) field.highlights = null
    }

    fun show(match: Match, page: ScrollView?) {
        current?.let { fields[it.field].apply { highlights?.current = null; invalidate() } }
        current = match
        val field = fields[match.field]
        field.highlights?.current = match
        field.invalidate()
        if (page == null) return
        field.host.editor.reveal(match.position)
        val layout = field.layout ?: return
        if (match.to > layout.text.length || !field.isAttachedToWindow) return
        val line = layout.getLineForOffset(match.from)
        val rect = Rect(0, layout.getLineTop(line), field.width, layout.getLineBottom(line))
        val table = field.parent?.parent as? HorizontalScrollView
        if (table != null) {
            val cell = Rect(rect)
            table.offsetDescendantRectToMyCoords(field, cell)
            if (cell.left < table.scrollX || cell.right > table.scrollX + table.width) {
                table.scrollTo(cell.centerX() - table.width / 2, 0)
            }
        }
        page.offsetDescendantRectToMyCoords(field, rect)
        page.scrollTo(0, rect.centerY() - page.height / 2)
    }
}
