package local.stash.document

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/**
 * Where every cell of a table sits once merged cells are taken into account.
 * Ported from prosemirror-tables. Cell positions count from the start of the table's content.
 */
class TableMap(table: Node) {
    data class Rect(val left: Int, val top: Int, val right: Int, val bottom: Int) {
        val width: Int get() = right - left
        val height: Int get() = bottom - top
    }
    internal sealed interface Problem {
        class Collision(val row: Int, val pos: Int, val count: Int) : Problem
        class Missing(val row: Int, val count: Int) : Problem
        class LongRowspan(val pos: Int, val count: Int) : Problem
        class WidthMismatch(val pos: Int, val widths: List<Int>) : Problem
        data object Empty : Problem
    }

    val width: Int = findWidth(table)
    val height: Int = table.childCount
    /** One entry per grid square, row by row. A merged cell appears in every square it covers. */
    val cells: List<Int>
    internal val problems: List<Problem>

    init {
        class Width(val value: Int, var count: Int)
        val map = IntArray(width * height)
        val problems = ArrayList<Problem>()
        val widths = arrayOfNulls<Width>(width)
        var mapPos = 0
        var pos = 0
        for ((row, rowNode) in table.content.children.withIndex()) {
            pos++
            for (cell in rowNode.content.children) {
                while (mapPos < map.size && map[mapPos] != 0) mapPos++
                val columns = cell.columnWidths
                for (h in 0 until cell.rowspan) {
                    if (h + row >= height) {
                        problems += Problem.LongRowspan(pos, cell.rowspan - h)
                        break
                    }
                    val start = mapPos + h * width
                    for (w in 0 until cell.colspan) {
                        if (start + w < map.size && map[start + w] == 0) {
                            map[start + w] = pos
                        } else {
                            problems += Problem.Collision(row, pos, cell.colspan - w)
                        }
                        val chosen = columns?.getOrNull(w) ?: 0
                        if (chosen <= 0) continue
                        val column = (start + w) % width
                        val known = widths[column]
                        if (known == null || (known.value != chosen && known.count == 1)) {
                            widths[column] = Width(chosen, 1)
                        } else if (known.value == chosen) {
                            known.count++
                        }
                    }
                }
                mapPos += cell.colspan
                pos += cell.nodeSize
            }
            while (mapPos < map.size && map[mapPos] != 0) mapPos++
            var missing = 0
            while (mapPos < (row + 1) * width) {
                if (map[mapPos] == 0) missing++
                mapPos++
            }
            if (missing > 0) problems += Problem.Missing(row, missing)
            pos++
        }
        if (width == 0 || height == 0) problems += Problem.Empty
        cells = map.asList()
        if (widths.any { it != null && it.count < height }) {
            for (cellPos in cells.distinct()) {
                if (cellPos == 0) continue
                val cell = table.nodeAt(cellPos)!!
                val index = cells.indexOf(cellPos)
                val current = cell.columnWidths
                val updated = (current ?: List(cell.colspan) { 0 }).toMutableList()
                var changed = false
                for (j in 0 until cell.colspan) {
                    val wanted = widths[(index + j) % width]?.value ?: continue
                    if (current != null && current.getOrNull(j) == wanted) continue
                    changed = true
                    if (j < updated.size) updated[j] = wanted
                }
                if (changed) problems.add(0, Problem.WidthMismatch(cellPos, updated))
            }
        }
        this.problems = problems
    }

    private fun findWidth(table: Node): Int {
        val rows = table.content.children
        return rows.indices.maxOfOrNull { row ->
            rows[row].content.children.sumOf { it.colspan } + (0 until row).sumOf { index ->
                rows[index].content.children.sumOf { if (index + it.rowspan > row) it.colspan else 0 }
            }
        } ?: 0
    }

    /** The grid squares one cell covers. */
    fun rect(pos: Int): Rect {
        val index = cells.indexOf(pos)
        require(index >= 0) { "No cell with offset $pos" }
        val left = index % width
        val top = index / width
        var right = left + 1
        var bottom = top + 1
        while (right < width && cells[top * width + right] == pos) right++
        while (bottom < height && cells[bottom * width + left] == pos) bottom++
        return Rect(left, top, right, bottom)
    }
    internal fun column(pos: Int) = cells.indexOf(pos) % width

    internal fun rect(first: Int, second: Int): Rect {
        val a = rect(first)
        val b = rect(second)
        return Rect(minOf(a.left, b.left), minOf(a.top, b.top), maxOf(a.right, b.right), maxOf(a.bottom, b.bottom))
    }
    /** Cells whose top left square is inside the rectangle. */
    internal fun cellsIn(rect: Rect): List<Int> {
        val result = ArrayList<Int>()
        val seen = HashSet<Int>()
        for (row in rect.top until rect.bottom) {
            for (col in rect.left until rect.right) {
                val index = row * width + col
                val pos = cells[index]
                if (!seen.add(pos)) continue
                if (col == rect.left && col > 0 && cells[index - 1] == pos) continue
                if (row == rect.top && row > 0 && cells[index - width] == pos) continue
                result += pos
            }
        }
        return result
    }
    internal fun next(pos: Int, vertical: Boolean, direction: Int): Int? {
        val rect = rect(pos)
        val row = if (!vertical) rect.top else if (direction < 0) rect.top - 1 else rect.bottom
        val col = if (vertical) rect.left else if (direction < 0) rect.left - 1 else rect.right
        return if (row in 0 until height && col in 0 until width) cells[row * width + col] else null
    }
    /** Where a cell for this square is, or would be inserted. */
    internal fun position(row: Int, col: Int, table: Node): Int {
        val start = table.rowStart(row)
        val index = (row * width + col until (row + 1) * width).firstOrNull { cells[it] >= start }
        return if (index == null) start + table.child(row).nodeSize - 1 else cells[index]
    }
}

val Node.isTable: Boolean get() = type.name == "table"
internal val Node.isRow get() = type.name == "tableRow"
val Node.isHeaderCell: Boolean get() = type.name == "tableHeader"
val Node.isCell: Boolean get() = type.name == "tableCell" || isHeaderCell
val Node.colspan: Int get() = maxOf(1, attrs["colspan"].int ?: 1)
val Node.rowspan: Int get() = maxOf(1, attrs["rowspan"].int ?: 1)
/** Column widths chosen by the user. Zero means automatic. */
val Node.columnWidths: List<Int>? get() = attrs["colwidth"].array?.map { it.int ?: 0 }
/** Where a row of this table starts, counted from the start of the table's content. */
internal fun Node.rowStart(row: Int) = content.children.subList(0, row).sumOf { it.nodeSize }

internal fun columnWidths(widths: List<Int>): Attrs = mapOf("colwidth" to JsonArray(widths.map { JsonPrimitive(it) }))
internal fun rowspan(count: Int): Attrs = mapOf("rowspan" to JsonPrimitive(count))
private fun colspan(count: Int): Attrs = mapOf("colspan" to JsonPrimitive(count))

internal fun Node.removingColumns(pos: Int, count: Int = 1): Attrs {
    val widths = columnWidths?.filterIndexed { index, _ -> index < pos || index >= pos + count }
    val change = when {
        widths == null -> emptyMap()
        widths.any { it > 0 } -> columnWidths(widths)
        else -> mapOf("colwidth" to JsonNull)
    }
    return attrs + colspan(colspan - count) + change
}
internal fun Node.addingColumns(pos: Int, count: Int = 1): Attrs {
    val widths = columnWidths ?: return attrs + colspan(colspan + count)
    return attrs + colspan(colspan + count) + columnWidths(widths.take(pos) + List(maxOf(0, count)) { 0 } + widths.drop(pos))
}

/** The position of the table cell that holds this position. */
val ResolvedPos.cellAround: Int? get() = (depth - 1 downTo 1).firstOrNull { node(it).isRow }?.let { before(it + 1) }
internal val ResolvedPos.isInTable get() = (0..depth).any { node(it).isRow }
internal val ResolvedPos.pointsAtCell get() = parent.isRow && nodeAfter != null
/** For a position just before a cell. */
internal val ResolvedPos.table get() = node(depth - 1)
internal val ResolvedPos.tableStart get() = start(depth - 1)
