package local.stash.document

/** A range of positions. [to] is not part of it. */
data class Span(val from: Int, val to: Int)

/** The caret, a range of text, one selected block, or a rectangle of table cells. */
class Selection private constructor(
    val kind: Kind,
    internal val anchorPos: ResolvedPos,
    internal val headPos: ResolvedPos,
    internal val cells: Cells? = null,
) {
    enum class Kind { TEXT, NODE, ALL, CELLS }

    /** [ranges] is the content of each cell, with the head cell first. */
    internal class Cells(val anchor: ResolvedPos, val head: ResolvedPos, val ranges: List<Span>)

    val anchor: Int get() = anchorPos.pos
    val head: Int get() = headPos.pos
    val from: Int get() = minOf(anchor, head)
    val to: Int get() = maxOf(anchor, head)
    val start: ResolvedPos get() = if (anchor <= head) anchorPos else headPos
    val end: ResolvedPos get() = if (anchor <= head) headPos else anchorPos
    val isEmpty: Boolean get() = anchor == head
    /** Everything selected. Only table cells give more than one range. */
    val ranges: List<Span> get() = cells?.ranges ?: listOf(Span(from, to))
    internal val cursor get() = if (kind == Kind.TEXT && isEmpty) headPos else null
    /** The selected block, when a whole block is selected. */
    val node: Node? get() = if (kind == Kind.NODE) anchorPos.nodeAfter else null

    val anchorCell: Int? get() = cells?.anchor?.pos
    val headCell: Int? get() = cells?.head?.pos
    /** Positions of all selected cells. */
    val selectedCells: List<Int> get() = cells?.ranges.orEmpty().map { it.from - 1 }

    override fun equals(other: Any?) = other is Selection && kind == other.kind && anchor == other.anchor &&
        head == other.head && anchorCell == other.anchorCell && headCell == other.headCell
    override fun hashCode() = 31 * anchor + head
    override fun toString() = when (kind) {
        Kind.ALL -> "all"
        Kind.CELLS -> "cells $anchorCell-$headCell"
        Kind.NODE -> "node $anchor"
        Kind.TEXT -> "$anchor-$head"
    }

    internal fun map(doc: Node, mapping: Mapping): Selection = when (kind) {
        Kind.ALL -> all(doc)
        Kind.CELLS -> mapCells(cells!!, doc, mapping)
        Kind.NODE -> {
            val result = mapping.mapResult(anchor)
            val position = doc.resolve(result.pos)
            if (result.deleted || position.nodeAfter == null) near(position) else node(doc, result.pos)
        }
        Kind.TEXT -> {
            val head = doc.resolve(mapping.map(head))
            if (!head.parent.inlineContent) near(head) else {
                val anchor = doc.resolve(mapping.map(anchor))
                text(if (anchor.parent.inlineContent) anchor else head, head)
            }
        }
    }
    private fun mapCells(cells: Cells, doc: Node, mapping: Mapping): Selection {
        val anchor = doc.resolve(mapping.map(cells.anchor.pos))
        val head = doc.resolve(mapping.map(cells.head.pos))
        if (!sameTable(anchor, head)) return between(anchor, head)
        if (anchor.table !== cells.anchor.table) {
            // A whole row or column stays whole when the table grows.
            if (coversRows(cells)) return rows(doc, anchor.pos, head.pos)
            if (coversColumns(cells)) return columns(doc, anchor.pos, head.pos)
        }
        return cells(doc, anchor.pos, head.pos)
    }

    /**
     * The selected range. A table with only one end of the selection inside is covered whole,
     * because half a table cannot be removed or copied.
     */
    val wholeTables: Span get() {
        if (kind != Kind.TEXT) return Span(from, to)
        val shared = start.sharedDepth(to)
        fun table(pos: ResolvedPos) = (shared + 1..pos.depth).firstOrNull { pos.node(it).isTable }
        return Span(table(start)?.let { start.before(it) } ?: from, table(end)?.let { end.after(it) } ?: to)
    }

    /** The selection to use instead of one that cuts through a table in a way that cannot be edited. */
    internal fun normalized(doc: Node): Selection? {
        node?.let { node ->
            return when {
                node.isCell -> cells(doc, from)
                node.isRow -> if (node.childCount > 0) rows(doc, from + 1, from + 1) else null
                node.isTable -> TableMap(node).cells.lastOrNull()?.let { cells(doc, from + 2, from + 1 + it) }
                else -> null
            }
        }
        if (kind != Kind.TEXT || isEmpty) return null
        if (endsAtCellBoundary) return text(doc, from)
        fun cell(pos: ResolvedPos) = pos.innermost { it.isCell }?.let { pos.before(it) }
        return if (end.parentOffset == 0 && cell(start) != cell(end)) text(doc, start.start(), start.end()) else null
    }
    /** Whether nothing but the edges of cells is selected. */
    private val endsAtCellBoundary: Boolean get() {
        val from = start
        val to = end
        if (from.pos < to.pos - 6) return false
        val depth = (from.depth downTo 0).firstOrNull { from.after(it + 1) < from.end(it) } ?: return false
        if (!from.node(depth).isRow && !from.node(depth).isTable) return false
        val toDepth = (to.depth downTo 0).firstOrNull { to.before(it + 1) > to.start(it) } ?: -1
        return from.pos + from.depth - depth == to.pos - (to.depth - toDepth)
    }

    companion object {
        internal fun text(anchor: ResolvedPos, head: ResolvedPos) = Selection(Kind.TEXT, anchor, head)
        fun text(doc: Node, anchor: Int, head: Int = anchor): Selection {
            val position = doc.resolve(anchor)
            return text(position, if (head == anchor) position else doc.resolve(head))
        }
        fun node(doc: Node, pos: Int) =
            Selection(Kind.NODE, doc.resolve(pos), doc.resolve(pos + (doc.nodeAt(pos)?.nodeSize ?: 0)))
        fun all(doc: Node) = Selection(Kind.ALL, doc.resolve(0), doc.resolve(doc.content.size))

        /** The closest place the caret can go. */
        fun near(doc: Node, pos: Int, direction: Int = 1) =
            near(doc.resolve(pos.coerceIn(0, doc.content.size)), direction)
        internal fun near(position: ResolvedPos, direction: Int = 1) =
            find(position, direction) ?: find(position, -direction) ?: all(position.doc)
        /** The closest valid selection at or after (before) a position. */
        internal fun find(position: ResolvedPos, direction: Int, textOnly: Boolean = false): Selection? {
            if (position.parent.inlineContent) return text(position, position)
            val doc = position.doc
            search(doc, position.parent, position.pos, position.index(), direction, textOnly)?.let { return it }
            for (depth in position.depth - 1 downTo 0) {
                val found = if (direction < 0) {
                    search(doc, position.node(depth), position.before(depth + 1), position.index(depth), direction, textOnly)
                } else {
                    search(doc, position.node(depth), position.after(depth + 1), position.index(depth) + 1, direction, textOnly)
                }
                if (found != null) return found
            }
            return null
        }
        internal fun atStart(doc: Node) = search(doc, doc, 0, 0, 1, false) ?: all(doc)
        internal fun atEnd(doc: Node) = search(doc, doc, doc.content.size, doc.childCount, -1, false) ?: all(doc)

        private fun search(doc: Node, node: Node, from: Int, fromIndex: Int, direction: Int, textOnly: Boolean): Selection? {
            if (node.inlineContent) return text(doc, from)
            var pos = from
            var index = fromIndex - if (direction > 0) 0 else 1
            while (true) {
                val child = node.maybeChild(index) ?: return null
                if (!child.isAtom) {
                    search(doc, child, pos + direction, if (direction < 0) child.childCount else 0, direction, textOnly)
                        ?.let { return it }
                } else if (!textOnly && child.isSelectable) {
                    return node(doc, pos - if (direction < 0) child.nodeSize else 0)
                }
                pos += child.nodeSize * direction
                index += direction
            }
        }

        /** A text selection as close as possible to two positions that may not be in text. */
        internal fun between(anchor: ResolvedPos, head: ResolvedPos): Selection {
            val bias = if (anchor.pos >= head.pos) 1 else -1
            var newHead = head
            var newAnchor = anchor
            if (!head.parent.inlineContent) {
                newHead = (find(head, bias, true) ?: find(head, -bias, true) ?: return near(head, bias)).headPos
            }
            if (!anchor.parent.inlineContent) {
                if (anchor.pos == head.pos) {
                    newAnchor = newHead
                } else {
                    newAnchor = (find(anchor, -bias, true) ?: find(anchor, bias, true))!!.anchorPos
                    if ((newAnchor.pos < newHead.pos) != (anchor.pos < head.pos)) newAnchor = newHead
                }
            }
            return text(newAnchor, newHead)
        }

        // Table cells

        /** A rectangle between two cells of one table. Positions are just before each cell. */
        fun cells(doc: Node, anchorCell: Int, headCell: Int = anchorCell): Selection {
            val anchor = doc.resolve(anchorCell)
            val head = if (headCell == anchorCell) anchor else doc.resolve(headCell)
            val table = anchor.table
            val start = anchor.tableStart
            val map = TableMap(table)
            val headOffset = head.pos - start
            val others = map.cellsIn(map.rect(anchor.pos - start, headOffset)).filter { it != headOffset }
            val ranges = (listOf(headOffset) + others).map { offset ->
                val from = start + offset + 1
                Span(from, from + table.nodeAt(offset)!!.content.size)
            }
            return Selection(
                Kind.CELLS, doc.resolve(ranges[0].from), doc.resolve(ranges[0].to), Cells(anchor, head, ranges),
            )
        }
        /** The same two cells, without growing to keep whole rows or columns selected. */
        internal fun exactCells(doc: Node, anchorCell: Int, headCell: Int): Selection {
            val anchor = doc.resolve(anchorCell)
            val head = doc.resolve(headCell)
            return if (sameTable(anchor, head)) cells(doc, anchorCell, headCell) else near(head)
        }
        private fun sameTable(a: ResolvedPos, b: ResolvedPos) = a.pointsAtCell && b.pointsAtCell && a.depth == b.depth &&
            a.pos >= b.start(b.depth - 1) && a.pos <= b.end(b.depth - 1)

        internal fun coversColumns(cells: Cells): Boolean {
            val anchorTop = cells.anchor.index(cells.anchor.depth - 1)
            val headTop = cells.head.index(cells.head.depth - 1)
            return minOf(anchorTop, headTop) == 0 &&
                maxOf(anchorTop + cells.anchor.nodeAfter!!.rowspan, headTop + cells.head.nodeAfter!!.rowspan) ==
                cells.head.table.childCount
        }
        internal fun coversRows(cells: Cells): Boolean {
            val map = TableMap(cells.anchor.table)
            val start = cells.anchor.tableStart
            val anchorLeft = map.column(cells.anchor.pos - start)
            val headLeft = map.column(cells.head.pos - start)
            return minOf(anchorLeft, headLeft) == 0 &&
                maxOf(anchorLeft + cells.anchor.nodeAfter!!.colspan, headLeft + cells.head.nodeAfter!!.colspan) == map.width
        }
        fun columns(doc: Node, anchorCell: Int, headCell: Int): Selection {
            val position = doc.resolve(anchorCell)
            val start = position.tableStart
            val map = TableMap(position.table)
            val anchor = map.rect(anchorCell - start)
            val head = map.rect(headCell - start)
            fun top(rect: TableMap.Rect) = start + map.cells[rect.left]
            fun bottom(rect: TableMap.Rect) = start + map.cells[map.width * (map.height - 1) + rect.right - 1]
            return if (anchor.top <= head.top) {
                cells(doc, if (anchor.top > 0) top(anchor) else anchorCell, if (head.bottom < map.height) bottom(head) else headCell)
            } else {
                cells(doc, if (anchor.bottom < map.height) bottom(anchor) else anchorCell, if (head.top > 0) top(head) else headCell)
            }
        }
        fun rows(doc: Node, anchorCell: Int, headCell: Int): Selection {
            val position = doc.resolve(anchorCell)
            val start = position.tableStart
            val map = TableMap(position.table)
            val anchor = map.rect(anchorCell - start)
            val head = map.rect(headCell - start)
            fun left(rect: TableMap.Rect) = start + map.cells[rect.top * map.width]
            fun right(rect: TableMap.Rect) = start + map.cells[map.width * (rect.top + 1) - 1]
            return if (anchor.left <= head.left) {
                cells(doc, if (anchor.left > 0) left(anchor) else anchorCell, if (head.right < map.width) right(head) else headCell)
            } else {
                cells(doc, if (anchor.right < map.width) right(anchor) else anchorCell, if (head.left > 0) left(head) else headCell)
            }
        }
    }
}
