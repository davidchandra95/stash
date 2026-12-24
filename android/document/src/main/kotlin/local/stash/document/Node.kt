package local.stash.document

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject

data class Mark(val type: MarkType, val attrs: Attrs) {
    /** Adds this mark in schema order, respecting exclusions. */
    internal fun addToSet(set: List<Mark>): List<Mark> {
        if (this in set || set.any { !type.excludes(it.type) && it.type.excludes(type) }) return set
        val kept = set.filterNot { type.excludes(it.type) }
        val index = kept.indexOfFirst { it.type.rank > type.rank }.let { if (it < 0) kept.size else it }
        return kept.subList(0, index) + this + kept.subList(index, kept.size)
    }
    internal fun removeFromSet(set: List<Mark>) = set.filter { it != this }

    internal val json get() = buildJsonObject {
        put("type", JsonPrimitive(type.name))
        if (attrs.isNotEmpty()) put("attrs", JsonObject(attrs))
    }
}

/** A run of sibling nodes. The primary constructor expects neighboring text to be joined already; see [of]. */
class Fragment internal constructor(val children: List<Node>) {
    val size: Int = children.sumOf { it.nodeSize }
    val childCount: Int get() = children.size

    internal constructor(node: Node) : this(listOf(node))

    override fun equals(other: Any?) = this === other || other is Fragment && size == other.size && children == other.children
    override fun hashCode() = children.hashCode()

    fun child(index: Int): Node = children[index]
    internal val first get() = children.firstOrNull()
    internal val last get() = children.lastOrNull()
    internal fun maybeChild(index: Int) = children.getOrNull(index)

    internal fun append(other: Fragment): Fragment {
        if (other.children.isEmpty()) return this
        if (children.isEmpty()) return other
        val result = ArrayList<Node>(children.size + other.children.size)
        result += children
        result.addNode(other.children[0])
        result += other.children.subList(1, other.children.size)
        return Fragment(result)
    }
    internal fun cut(from: Int, to: Int = size): Fragment {
        if (from == 0 && to == size) return this
        val result = ArrayList<Node>()
        var position = 0
        for (child in children) {
            if (position >= to) break
            val end = position + child.nodeSize
            if (end > from) {
                result += when {
                    position >= from && end <= to -> child
                    child.isText -> child.cut(maxOf(0, from - position), minOf(child.nodeSize, to - position))
                    else -> child.cut(maxOf(0, from - position - 1), minOf(child.content.size, to - position - 1))
                }
            }
            position = end
        }
        return Fragment(result)
    }
    internal fun cutByIndex(from: Int, to: Int = children.size) = when {
        from >= to -> EMPTY
        from == 0 && to == children.size -> this
        else -> Fragment(children.subList(from, to).toList())
    }
    internal fun replaceChild(index: Int, node: Node): Fragment {
        if (children[index] === node) return this
        return Fragment(children.toMutableList().also { it[index] = node })
    }

    internal class Found(val index: Int, val offset: Int) {
        operator fun component1() = index
        operator fun component2() = offset
    }
    /** The child at or before a position, and where that child starts. */
    internal fun findIndex(position: Int): Found {
        if (position == 0) return Found(0, 0)
        if (position == size) return Found(children.size, position)
        var current = 0
        for (index in children.indices) {
            val end = current + children[index].nodeSize
            if (end == position) return Found(index + 1, end)
            if (end > position) return Found(index, current)
            current = end
        }
        error("Position $position outside of fragment")
    }

    internal fun nodesBetween(from: Int, to: Int, start: Int = 0, parent: Node?, visit: NodeVisitor) {
        var position = 0
        for ((index, child) in children.withIndex()) {
            if (position >= to) break
            val end = position + child.nodeSize
            if (end > from && visit(child, start + position, parent, index) && child.content.size > 0) {
                val inner = position + 1
                child.content.nodesBetween(
                    maxOf(0, from - inner), minOf(child.content.size, to - inner), start + inner, child, visit,
                )
            }
            position = end
        }
    }

    companion object {
        val EMPTY = Fragment(emptyList<Node>())

        /** Joins neighboring text that has the same formatting. */
        fun of(nodes: List<Node>) = Fragment(ArrayList<Node>(nodes.size).also { result -> nodes.forEach { result.addNode(it) } })
    }
}

internal fun MutableList<Node>.addNode(node: Node) {
    val last = lastOrNull()
    if (node.isText && last != null && last.sameMarkup(node)) {
        this[lastIndex] = last.withText(last.text!! + node.text!!)
    } else {
        add(node)
    }
}

/** Receives a node, its position, its parent and its index. Return false to skip the node's children. */
typealias NodeVisitor = (node: Node, position: Int, parent: Node?, index: Int) -> Boolean

/**
 * An immutable piece of a note. Edits build new nodes and reuse unchanged ones.
 *
 * Positions count UTF-16 units inside text and one unit for each node boundary, matching both
 * ProseMirror and Kotlin strings.
 */
class Node private constructor(
    val type: NodeType,
    val attrs: Attrs,
    val content: Fragment,
    val marks: List<Mark>,
    val text: String?,
) {
    val nodeSize: Int = text?.length ?: if (type.isLeaf) 1 else content.size + 2

    internal constructor(type: NodeType, attrs: Attrs, content: Fragment, marks: List<Mark>) :
        this(type, attrs, content, marks, null)
    internal constructor(type: NodeType, text: String, marks: List<Mark>) :
        this(type, emptyMap(), Fragment.EMPTY, marks, text)

    override fun equals(other: Any?) = this === other || other is Node && nodeSize == other.nodeSize &&
        sameMarkup(other) && text == other.text && content == other.content
    override fun hashCode() = 31 * (31 * type.hashCode() + nodeSize) + text.hashCode()
    override fun toString() = json.toString()

    internal fun sameMarkup(other: Node) = hasMarkup(other.type, other.attrs, other.marks)
    internal fun hasMarkup(type: NodeType, attrs: Attrs, marks: List<Mark> = emptyList()) =
        this.type === type && this.attrs == attrs && this.marks == marks

    val isText: Boolean get() = text != null
    val isTextblock: Boolean get() = type.isTextblock
    val isInline: Boolean get() = type.isInline
    val isBlock: Boolean get() = type.isBlock
    val isLeaf: Boolean get() = type.isLeaf
    val isAtom: Boolean get() = type.isAtom
    val inlineContent: Boolean get() = type.inlineContent
    val childCount: Int get() = content.childCount
    fun child(index: Int): Node = content.children[index]
    internal fun maybeChild(index: Int) = content.maybeChild(index)
    internal val firstChild get() = content.first
    internal val lastChild get() = content.last
    internal val isSelectable get() = !isText && type.selectable

    val textContent: String get() = text ?: content.children.joinToString("") { it.textContent }

    /** Drawings are edited by ID. A copy must not share that ID with the original. */
    fun duplicated(): Node = when {
        type.name == "drawing" -> Node(type, attrs + ("id" to JsonPrimitive(java.util.UUID.randomUUID().toString())), content, marks)
        content.children.all { it.isText } -> this
        else -> copy(Fragment(content.children.map { it.duplicated() }))
    }

    internal fun copy(content: Fragment) = Node(type, attrs, content, marks)
    internal fun withText(text: String) = Node(type, text, marks)
    internal fun mark(marks: List<Mark>) = if (marks == this.marks) this else Node(type, attrs, content, marks, text)
    internal fun cut(from: Int, to: Int? = null): Node {
        if (text == null) return copy(content.cut(from, to ?: content.size))
        val end = to ?: nodeSize
        return if (from == 0 && end == nodeSize) this else withText(text.substring(from, end))
    }

    internal fun slice(from: Int, to: Int): Slice {
        if (from == to) return Slice.EMPTY
        val start = resolve(from)
        val end = resolve(to)
        val depth = start.sharedDepth(to)
        val base = start.start(depth)
        return Slice(start.node(depth).content.cut(from - base, to - base), start.depth - depth, end.depth - depth)
    }
    fun nodeAt(position: Int): Node? {
        var node = this
        var rest = position
        while (true) {
            val (index, offset) = node.content.findIndex(rest)
            val child = node.maybeChild(index) ?: return null
            if (offset == rest || child.isText) return child
            rest -= offset + 1
            node = child
        }
    }
    /** Visits the nodes that touch a range. */
    fun nodesBetween(from: Int, to: Int, visit: NodeVisitor) = content.nodesBetween(from, to, 0, this, visit)
    fun descendants(visit: NodeVisitor) = nodesBetween(0, content.size, visit)

    internal fun contentMatchAt(index: Int): ContentMatch =
        checkNotNull(type.contentMatch.matchFragment(content, 0, index)) { "Invalid content in ${type.name}" }
    /** Whether children [from] until [to] can be replaced by [replacement]. */
    internal fun canReplace(from: Int, to: Int, replacement: Fragment = Fragment.EMPTY) =
        contentMatchAt(from).matchFragment(replacement)?.matchFragment(content, to)?.validEnd == true &&
            replacement.children.all { type.allowsMarks(it.marks) }
    internal fun canReplaceWith(from: Int, to: Int, type: NodeType, marks: List<Mark> = emptyList()) =
        this.type.allowsMarks(marks) && contentMatchAt(from).matchType(type)?.matchFragment(content, to)?.validEnd == true

    /** Throws when this node or anything inside it breaks the note format. */
    fun check() {
        if (!type.validContent(content)) {
            throw DocumentError("Invalid content: ${type.name} containing ${content.children.map { it.type.name }}")
        }
        content.children.forEach { it.check() }
    }

    fun resolve(position: Int) = ResolvedPos(this, position)

    val json: JsonObject get() = buildJsonObject {
        put("type", JsonPrimitive(type.name))
        if (attrs.isNotEmpty()) put("attrs", JsonObject(attrs))
        if (content.childCount > 0) put("content", JsonArray(content.children.map { it.json }))
        if (marks.isNotEmpty()) put("marks", JsonArray(marks.map { it.json }))
        if (text != null) put("text", JsonPrimitive(text))
    }

    companion object {
        /** Throws for a block or format this version does not know, so the note is never saved without it. */
        fun read(json: JsonElement, schema: Schema = Schema.notes): Node {
            val name = json["type"].string ?: throw DocumentError("Invalid content: A block has no type")
            val type = schema.nodes[name] ?: throw DocumentError("This note contains an unsupported block: $name")
            val marks = json["marks"].array.orEmpty().map { mark ->
                val markName = mark["type"].string.orEmpty()
                val markType = schema.marks[markName]
                    ?: throw DocumentError("This note contains unsupported formatting: $markName")
                markType.create(mark["attrs"]?.normalized().obj)
            }
            if (type.isText) {
                val text = json["text"].string
                if (text.isNullOrEmpty()) throw DocumentError("Invalid content: Empty text")
                return Node(type, text, marks)
            }
            val children = json["content"].array.orEmpty().map { read(it, schema) }
            return Node(type, type.attributes(json["attrs"]?.normalized().obj), Fragment.of(children), marks)
        }
    }
}

/** A piece cut out of a note. Open depths count the nodes that were cut through at each side. */
class Slice internal constructor(val content: Fragment, internal val openStart: Int, internal val openEnd: Int) {
    internal val size get() = content.size - openStart - openEnd

    internal fun insertAt(position: Int, fragment: Fragment): Slice? =
        insert(content, position + openStart, fragment, openStart + 1, openEnd + 1, null)
            ?.let { Slice(it, openStart, openEnd) }
    internal fun removeBetween(from: Int, to: Int) =
        Slice(remove(content, from + openStart, to + openStart), openStart, openEnd)

    val json: JsonObject get() = buildJsonObject {
        put("content", JsonArray(content.children.map { it.json }))
        put("openStart", JsonPrimitive(openStart))
        put("openEnd", JsonPrimitive(openEnd))
    }

    companion object {
        val EMPTY = Slice(Fragment.EMPTY, 0, 0)

        fun read(json: JsonElement, schema: Schema = Schema.notes) = Slice(
            Fragment.of(json["content"].array.orEmpty().map { Node.read(it, schema) }),
            json["openStart"].int ?: 0, json["openEnd"].int ?: 0,
        )

        private fun remove(content: Fragment, from: Int, to: Int): Fragment {
            val (index, offset) = content.findIndex(from)
            val (indexTo, offsetTo) = content.findIndex(to)
            val child = content.maybeChild(index)
            if (offset == from || child?.isText == true) {
                if (offsetTo != to && !content.child(indexTo).isText) invalidEdit("Removing non-flat range")
                return content.cut(0, from).append(content.cut(to))
            }
            if (index != indexTo || child == null) invalidEdit("Removing non-flat range")
            return content.replaceChild(index, child.copy(remove(child.content, from - offset - 1, to - offset - 1)))
        }
        private fun insert(
            content: Fragment, distance: Int, insert: Fragment, openStart: Int, openEnd: Int, parent: Node?,
        ): Fragment? {
            val (index, offset) = content.findIndex(distance)
            val child = content.maybeChild(index)
            if (offset == distance || child?.isText == true) {
                if (parent != null && openStart <= 0 && openEnd <= 0 && !parent.canReplace(index, index, insert)) return null
                return content.cut(0, distance).append(insert).append(content.cut(distance))
            }
            val inner = insert(
                (child ?: return null).content, distance - offset - 1, insert, if (index == 0) openStart - 1 else 0,
                if (index == content.childCount - 1) openEnd - 1 else 0, child,
            ) ?: return null
            return content.replaceChild(index, child.copy(inner))
        }
    }
}

internal fun invalidEdit(detail: String): Nothing = throw DocumentError("Invalid edit: $detail")
