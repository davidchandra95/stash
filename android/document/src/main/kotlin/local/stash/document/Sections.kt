package local.stash.document

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/** The range under a heading ends before the next heading at its level or higher. */
data class Heading(
    val pos: Int, val from: Int, val to: Int, val level: Int, val title: String, val number: Int?, val key: String,
)

fun Node.headings(): List<Heading> {
    val result = mutableListOf<Heading>()
    val counts = IntArray(7)
    val seen = mutableMapOf<String, Int>()
    var pos = 0
    for (child in content.children) {
        if (child.type.name == "heading") {
            val level = (child.attrs["level"].int ?: 1).coerceIn(1, 6)
            counts.fill(0, level + 1)
            val number = if (child.isNumbered) {
                counts[level] = child.attrs["numberStart"].int?.takeIf { it > 0 } ?: counts[level] + 1
                counts[level]
            } else null
            val title = child.textContent.trim()
            val base = "$level:$title"
            val occurrence = seen[base] ?: 0
            seen[base] = occurrence + 1
            result += Heading(pos, pos + child.nodeSize, content.size, level, title, number, "$base:$occurrence")
        }
        pos += child.nodeSize
    }
    val next = IntArray(7) { content.size }
    for (index in result.indices.reversed()) {
        val heading = result[index]
        result[index] = heading.copy(to = next[heading.level])
        next.fill(heading.pos, heading.level)
    }
    return result
}

/** Folds belong to this open note, outside its document and undo history. */
class HeadingFolds {
    var positions: Set<Int> = emptySet()
        private set
    private var keys: Set<String> = emptySet()
    private var save: (Set<String>) -> Unit = {}

    fun restore(doc: Node, saved: Set<String>, write: (Set<String>) -> Unit) {
        keys = saved
        save = write
        positions = emptySet()
        if (saved.isNotEmpty()) {
            val headings = doc.headings()
            update(headings, headings.filter { it.key in saved }.map { it.pos }.toSet())
        }
    }

    private fun update(headings: List<Heading>, wanted: Set<Int>) {
        val folded = headings.filter { it.pos in wanted && it.from < it.to }
        positions = folded.map { it.pos }.toSet()
        val current = folded.map { it.key }.toSet()
        if (current != keys) {
            keys = current
            save(keys)
        }
    }

    internal fun set(doc: Node, wanted: Set<Int>) = update(doc.headings(), wanted)

    internal fun covering(doc: Node, from: Int, to: Int): Set<Int> =
        if (positions.isEmpty()) emptySet() else doc.headings().filter {
            it.pos in positions && it.from < to && it.to > from
        }.map { it.pos }.toSet()

    internal fun follow(changes: List<Transaction>, state: EditorState) {
        if (positions.isEmpty()) return
        val mapped = positions.map { start ->
            changes.fold(start + 1) { pos, edit -> edit.mapping(0).map(pos, -1) } - 1
        }.toSet()
        val headings = state.doc.headings()
        val selection = state.selection
        val hidden = headings.filter { it.from <= selection.to && it.to > selection.from }
        update(headings, mapped - hidden.map { it.pos }.toSet())
    }
}

internal fun Transaction.headingAfter(heading: Heading): Boolean {
    val type = schema.node("heading")
    insert(heading.to, type.create(mapOf("level" to JsonPrimitive(heading.level))))
    selection = Selection.text(doc, heading.to + 1)
    return true
}

/** Insert after nonempty text so a tap on Insert can never replace the current paragraph. */
fun Transaction.insertSection(): Boolean {
    val from = selection.start
    if (from.depth == 0 || isInTable) return false
    val empty = from.depth == 1 && from.parent.type.name == "paragraph" && from.parent.content.size == 0
    val pos = if (empty) from.before() else from.after(1)
    val title = schema.node("paragraph").create(null, Fragment(schema.text("Section")))
    val header = schema.node("collapsibleHeader").create(null, Fragment(title))
    val body = schema.node("collapsibleBody").createAndFill()!!
    val section = schema.node("collapsible").create(null, Fragment(listOf(header, body)))
    replaceWith(pos, if (empty) from.after() else pos, Fragment(section))
    selection = Selection.text(doc, pos + 3, pos + 3 + title.content.size)
    return true
}

val Transaction.isNumberedHeading: Boolean get() = selection.start.depth == 1 &&
    selection.start.parent.type.name == "heading" && selection.start.parent.isNumbered

val Transaction.inSection: Boolean get() = selection.start.innermost { it.type.name == "collapsible" } != null

fun Transaction.unwrapSection(): Boolean {
    val from = selection.start
    val depth = from.innermost { it.type.name == "collapsible" } ?: return false
    val section = from.node(depth)
    val pos = from.before(depth)
    replaceWith(pos, from.after(depth), section.child(0).content.append(section.child(1).content))
    selection = Selection.near(doc, pos)
    return true
}

fun Transaction.toggleSection(pos: Int): Boolean {
    val section = doc.nodeAt(pos)?.takeIf { it.type.name == "collapsible" } ?: return false
    val closing = section.attrs["collapsed"].bool != true
    if (closing && selection.to >= pos + 1 + section.child(0).nodeSize && selection.from < pos + section.nodeSize) {
        selection = Selection.near(doc, pos + 1 + section.child(0).nodeSize, -1)
    }
    return setAttributes(pos, mapOf("collapsed" to JsonPrimitive(closing)))
}

data class NumberOptions(val current: Int, val canContinue: Boolean, val continued: Int? = null)

fun Node.numberOptions(pos: Int): NumberOptions? {
    val item = nodeAt(pos) ?: return null
    if (item.type.name == "heading") {
        val value = headings().find { it.pos == pos }?.number ?: return null
        return NumberOptions(value, item.attrs["numberStart"].int != null)
    }
    val at = resolve(pos)
    val list = at.parent
    if (!list.isList || item.listKind != ListKind.NUMBER) return null
    val current = list.listStart + list.numberedItems(at.index())
    if (at.index() != 0) return NumberOptions(current, false, current)
    val before = resolve(at.before())
    val prior = (before.index() - 1 downTo 0).map { before.parent.child(it) }.firstOrNull { it.isList && it.numberedItems() > 0 }
    val continued = if (prior == null) 1 else prior.listStart + prior.numberedItems()
    return NumberOptions(current, continued != current, continued)
}

/** Null resumes automatic numbering. A new start affects the following items too. */
fun Transaction.setNumberStart(pos: Int, start: Int?): Boolean {
    val info = doc.numberOptions(pos) ?: return false
    if (start != null && start < 1) return false
    if (info.continued == null) return setAttributes(pos, mapOf("numberStart" to (start?.let(::JsonPrimitive) ?: JsonNull)))
    val at = doc.resolve(pos)
    val list = at.parent
    val value = start ?: info.continued
    val attrs = list.attrs + ("start" to JsonPrimitive(value))
    if (at.index() > 0) split(pos, 1, listOf(Typed(list.type, attrs)))
    else {
        val listPos = at.before()
        setNodeMarkup(listPos, null, attrs)
        val previous = doc.resolve(listPos).nodeBefore
        if (previous?.type === list.type && previous.listStart + previous.numberedItems() == value && doc.canJoin(listPos)) join(listPos)
    }
    return true
}
