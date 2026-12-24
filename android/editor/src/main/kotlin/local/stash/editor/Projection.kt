package local.stash.editor

import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.floatOrNull
import kotlinx.serialization.json.intOrNull
import local.stash.document.ListKind
import local.stash.document.Mark
import local.stash.document.Node
import local.stash.document.Selection
import local.stash.document.headings
import local.stash.document.isTable
import local.stash.document.listKind
import local.stash.document.listStart

fun Node.string(key: String) = (attrs[key] as? JsonPrimitive)?.contentOrNull
fun Node.int(key: String) = (attrs[key] as? JsonPrimitive)?.intOrNull
internal fun Node.number(key: String) = (attrs[key] as? JsonPrimitive)?.floatOrNull?.takeIf { it > 0 }
fun Node.isTrue(key: String) = (attrs[key] as? JsonPrimitive)?.booleanOrNull == true

sealed interface Marker {
    data class Bullet(val depth: Int) : Marker
    data class Label(val text: String) : Marker
    data class Heading(val number: Int?, val folded: Boolean, val canFold: Boolean) : Marker
    data class Task(val done: Boolean) : Marker
    data object Quote : Marker
    data class Section(val open: Boolean) : Marker
}

/** How a block looks. Sizes are in dp. */
data class BlockStyle(
    val kind: String,
    val level: Int = 0,
    val indent: Int = 0,
    val marker: Marker? = null,
    val quoted: Boolean = false,
    val done: Boolean = false,
    val panel: Int? = null,
    // The whole gap belongs above the following block. Android anchors its drag handles to the
    // line bottom, so the preferred trailing margin must stay out of the current line's descent.
    val before: Int = 0,
    val after: Int = 12,
    val cell: Boolean = false,
    val header: Boolean = false,
    val sectionTop: Boolean = false,
    val sectionBottom: Boolean = false,
) {
    val size: Float get() {
        val base = if (cell) 15.5f else 17f
        return when {
            level == 1 -> base * 1.6f
            level == 2 -> base * 1.3f
            level >= 3 -> base * 1.1f
            kind == "codeBlock" -> 14f
            quoted -> base * 1.12f
            else -> base
        }
    }
    val lineHeight: Float get() = lineHeight(1.6f)
    fun lineHeight(spacing: Float) = size * when {
        level == 2 -> 1.25f
        level > 0 -> 1.3f
        quoted -> 1.45f
        cell -> 1.5f
        else -> spacing
    }
    val bold: Boolean get() = level > 0 || quoted || header || marker is Marker.Section
}

class Block(val node: Node, var style: BlockStyle, val docStart: Int, val markerPos: Int) {
    var start = 0
    val isText get() = node.isTextblock
    val length get() = if (isText) node.content.size else 1
    val docLength get() = if (isText) node.content.size else node.nodeSize
    val end get() = start + length

    /** One character for each position, so that places in the text and the note always correspond. */
    val text: String get() {
        if (!isText) return OBJECT
        val only = node.content.children.singleOrNull()?.text
        return only ?: buildString {
            for (child in node.content.children) append(child.text ?: if (child.type.name == "hardBreak") "\n" else OBJECT)
        }
    }
    /** Formatted runs, by place in this block. */
    val runs: List<Run> get() {
        if (!isText) return emptyList()
        var at = 0
        return node.content.children.mapNotNull { child ->
            val from = at
            at += child.nodeSize
            val leaf = child.takeIf { it.text == null && it.type.name != "hardBreak" }
            if (child.marks.isEmpty() && leaf == null) null else Run(from, at, child.marks, leaf)
        }
    }
    data class Run(val from: Int, val to: Int, val marks: List<Mark>, val leaf: Node?)
}
const val OBJECT = "\uFFFC"

/** The note, or one table cell, as flat text: one line per block, with no line ending after the last. */
class Projection(
    val container: Node, private val header: Boolean? = null, val folded: Set<Int> = emptySet(),
    val preview: Boolean = false,
) {
    val blocks = ArrayList<Block>()
    val length: Int

    private data class Context(
        val indent: Int = 0, val depth: Int = 0, val marker: Marker? = null, val markerPos: Int = 0,
        val quoted: Boolean = false, val done: Boolean = false, val panel: Int? = null, val tight: Boolean = false,
    )
    init {
        var pos = 0
        val headings = if (header == null) container.headings().associateBy { it.pos } else emptyMap()
        var hiddenUntil = 0
        for (child in container.content.children) {
            if (pos < hiddenUntil) {
                pos += child.nodeSize
                continue
            }
            var context = Context()
            val heading = headings[pos]
            if (heading != null) {
                val closed = !preview && pos in folded
                if (closed) hiddenUntil = heading.to
                val marker = Marker.Heading(heading.number, closed, heading.from < heading.to)
                val gutter = if (marker.canFold || marker.number != null) 32 else 0
                context = Context(indent = gutter, marker = marker, markerPos = pos)
            }
            add(child, pos, context)
            // Items sit close together, but not what comes after the list.
            blocks.last().let {
                if (it.style.level == 0 && !it.style.sectionBottom) it.style = it.style.copy(after = if (it.style.quoted) 23 else 12)
            }
            pos += child.nodeSize
        }
        var start = 0
        for (block in blocks) {
            block.start = start
            start = block.end + 1
        }
        length = maxOf(0, start - 1)
    }
    private fun add(node: Node, pos: Int, context: Context) {
        if (node.isTextblock || node.isAtom || node.isTable) {
            val name = node.type.name
            val level = if (name == "heading") node.int("level") ?: 1 else 0
            // Adjacent block margins share the larger gap, as in the phone editor.
            val gap = when {
                level in 1..2 -> 29
                level >= 3 -> 22
                context.marker == Marker.Quote -> 23
                else -> 0
            }
            val style = BlockStyle(
                if (node.isTextblock && name != "codeBlock") "text" else name, level,
                context.indent + if (name == "codeBlock") 14 else 0, context.marker, context.quoted, context.done,
                if (name == "codeBlock") context.panel ?: context.indent else context.panel,
                before = if (blocks.isEmpty()) 0 else maxOf(gap, blocks.last().style.after),
                after = when {
                    level in 1..2 -> 9
                    level >= 3 -> 6
                    context.tight -> 5
                    else -> 12
                },
                cell = header != null, header = header == true,
            )
            blocks += Block(node, style, if (node.isTextblock) pos + 1 else pos, context.markerPos)
            return
        }
        var inner = context
        if (node.type.name == "blockquote") {
            inner = inner.copy(
                quoted = true, indent = inner.indent + 30, marker = inner.marker ?: Marker.Quote,
                markerPos = if (inner.marker == null) pos else inner.markerPos,
            )
        }
        val section = node.type.name == "collapsible"
        val firstBlock = blocks.size
        val closed = section && !preview && node.isTrue("collapsed")
        if (section) inner = inner.copy(panel = inner.panel ?: context.indent, indent = inner.indent + 34, marker = Marker.Section(!closed), markerPos = pos)
        var number = node.listStart
        var at = pos + 1
        for ((index, child) in node.content.children.withIndex()) {
            var item = if (index > 0) inner.copy(marker = null) else inner
            when (child.listKind) {
                ListKind.BULLET -> item = item.copy(marker = Marker.Bullet(context.depth))
                ListKind.NUMBER -> item = item.copy(marker = Marker.Label("${number++}."))
                ListKind.TASK -> child.isTrue("checked").let { item = item.copy(marker = Marker.Task(it), done = it) }
                null -> Unit
            }
            if (child.listKind != null) {
                val indent = if (child.listKind == ListKind.TASK) 34 else 28
                item = item.copy(indent = item.indent + indent, depth = item.depth + 1, markerPos = at, tight = true)
            }
            // A closed section shows only its title.
            if (closed && index > 0) break
            add(child, at, item)
            at += child.nodeSize
        }
        if (section && blocks.size > firstBlock) {
            val first = blocks[firstBlock]
            first.style = first.style.copy(sectionTop = true, before = 10 + (blocks.getOrNull(firstBlock - 1)?.style?.after ?: 0))
            blocks.last().let { it.style = it.style.copy(sectionBottom = true, after = 20) }
        }
    }

    fun indexAtText(at: Int) = search { it.start <= at }
    fun indexAtDoc(pos: Int) = search { it.docStart <= pos }
    private inline fun search(isBefore: (Block) -> Boolean): Int {
        var low = 0
        var high = blocks.size - 1
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (isBefore(blocks[middle])) low = middle else high = middle - 1
        }
        return low
    }
    fun doc(at: Int): Int {
        val block = blocks[indexAtText(at)]
        if (!block.isText) return if (at > block.start) block.docStart + block.docLength else block.docStart
        return block.docStart + (at - block.start).coerceIn(0, block.length)
    }
    fun text(pos: Int): Int {
        val block = blocks[indexAtDoc(pos)]
        return block.start + (pos - block.docStart).coerceIn(0, block.length)
    }
    fun range(selection: Selection, base: Int): IntRange2 {
        if (selection.kind == Selection.Kind.ALL) return IntRange2(0, length)
        val range = selection.wholeTables
        return IntRange2(text(range.from - base), text(range.to - base))
    }
    fun substring(from: Int, to: Int): String = buildString {
        if (from >= to) return@buildString
        for (index in indexAtText(from)..indexAtText(to - 1)) {
            val block = blocks[index]
            append(block.text, (from - block.start).coerceIn(0, block.length), (to - block.start).coerceIn(0, block.length))
            if (index < blocks.size - 1 && to > block.end && from <= block.end) append('\n')
        }
    }
    fun allText(): String = blocks.joinToString("\n") { it.text }

    /** The selection in the note for one in the text. */
    fun selection(from: Int, to: Int, base: Int): Selection.() -> Selection = {
        val doc = document
        val first = blocks[indexAtText(from)]
        when {
            from == to && first.isText -> Selection.text(doc, base + doc(from))
            !first.isText && to <= first.end ->
                if (first.node.isTable && from == to) {
                    val start = base + first.docStart
                    if (head <= start) Selection.near(doc, start, 1) else Selection.near(doc, start + first.docLength, -1)
                } else {
                    Selection.node(doc, base + first.docStart)
                }
            else -> {
                val last = blocks[indexAtText(to)]
                val start = if (first.isText) base + doc(from) else Selection.near(doc, base + doc(from), 1).from
                val end = if (last.isText) base + doc(to) else Selection.near(doc, base + doc(to), -1).to
                Selection.text(doc, minOf(start, end), maxOf(start, end))
            }
        }
    }
}
/** The whole note a selection belongs to. */
val Selection.document: Node get() = start.node(0)
data class IntRange2(val from: Int, val to: Int)
