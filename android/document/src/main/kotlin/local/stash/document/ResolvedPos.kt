package local.stash.document

/** A position together with every node that contains it. */
class ResolvedPos internal constructor(doc: Node, val pos: Int) {
    /** [offset] is the absolute position of the child at [index]. */
    private class Level(val node: Node, val index: Int, val offset: Int)

    private val path = ArrayList<Level>()
    /** Distance from the start of the innermost node. */
    val parentOffset: Int

    init {
        require(pos in 0..doc.content.size) { "Position $pos out of range" }
        var start = 0
        var inner = pos
        var node = doc
        while (true) {
            val (index, offset) = node.content.findIndex(inner)
            val remaining = inner - offset
            path += Level(node, index, start + offset)
            if (remaining == 0) break
            node = node.child(index)
            if (node.isText) break
            inner = remaining - 1
            start += offset + 1
        }
        parentOffset = inner
    }

    val depth: Int get() = path.size - 1
    internal val doc get() = path[0].node
    val parent: Node get() = path[depth].node
    fun node(depth: Int): Node = path[depth].node
    fun index(depth: Int = this.depth): Int = path[depth].index
    internal fun indexAfter(depth: Int = this.depth) =
        index(depth) + if (depth == this.depth && textOffset == 0) 0 else 1
    fun start(depth: Int = this.depth): Int = if (depth == 0) 0 else path[depth - 1].offset + 1
    fun end(depth: Int = this.depth): Int = start(depth) + node(depth).content.size
    fun before(depth: Int = this.depth): Int {
        require(depth > 0) { "There is no position before the top-level node" }
        return if (depth == this.depth + 1) pos else path[depth - 1].offset
    }
    fun after(depth: Int = this.depth): Int {
        require(depth > 0) { "There is no position after the top-level node" }
        return if (depth == this.depth + 1) pos else path[depth - 1].offset + path[depth].node.nodeSize
    }

    internal val textOffset get() = pos - path[depth].offset
    internal val nodeAfter: Node? get() {
        val child = parent.maybeChild(index()) ?: return null
        return if (textOffset > 0) child.cut(textOffset) else child
    }
    internal val nodeBefore: Node? get() = when {
        textOffset > 0 -> parent.child(index()).cut(0, textOffset)
        index() == 0 -> null
        else -> parent.child(index() - 1)
    }

    /** Formatting that newly typed text gets here. */
    fun marks(): List<Mark> {
        val index = index()
        if (parent.content.size == 0) return emptyList()
        if (textOffset > 0) return parent.child(index).marks
        val before = parent.maybeChild(index - 1)
        val after = parent.maybeChild(index)
        return if (before != null) inclusive(before.marks, after) else inclusive(after!!.marks, null)
    }
    internal fun marksAcross(end: ResolvedPos): List<Mark>? {
        val after = parent.maybeChild(index())
        if (after == null || !after.isInline) return null
        return inclusive(after.marks, end.parent.maybeChild(end.index()))
    }
    private fun inclusive(marks: List<Mark>, next: Node?) =
        marks.filter { it.type.inclusive || next?.marks?.contains(it) == true }

    internal fun sharedDepth(pos: Int) = (depth downTo 1).firstOrNull { start(it) <= pos && end(it) >= pos } ?: 0
    internal fun sameParent(other: ResolvedPos) = pos - parentOffset == other.pos - other.parentOffset
    /** The innermost depth above zero whose node matches. */
    internal inline fun innermost(matches: (Node) -> Boolean): Int? = (depth downTo 1).firstOrNull { matches(node(it)) }

    /** The block-level range that covers this position and another. */
    internal fun blockRange(other: ResolvedPos = this, matches: (Node) -> Boolean = { true }): NodeRange? {
        if (other.pos < pos) return other.blockRange(this, matches)
        val inner = depth - if (parent.inlineContent || pos == other.pos) 1 else 0
        return (inner downTo 0).firstOrNull { other.pos <= end(it) && matches(node(it)) }?.let { NodeRange(this, other, it) }
    }
}

/** A run of sibling nodes. */
internal class NodeRange(val from: ResolvedPos, val to: ResolvedPos, val depth: Int) {
    val start get() = from.before(depth + 1)
    val end get() = to.after(depth + 1)
    val parent get() = from.node(depth)
    val startIndex get() = from.index(depth)
    val endIndex get() = to.indexAfter(depth)
}
