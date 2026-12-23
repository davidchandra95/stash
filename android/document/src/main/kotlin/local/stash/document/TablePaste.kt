package local.stash.document

/*
 * Copying and pasting table cells, ported from prosemirror-tables.
 */

/** The selected cells as table rows. Merged cells that stick out are trimmed to fit. */
internal fun Selection.Cells.slice(): Slice {
    if (Selection.coversColumns(this) && Selection.coversRows(this)) return Slice(Fragment(anchor.table), 1, 1)
    val table = anchor.table
    val start = anchor.tableStart
    val map = TableMap(table)
    val rect = map.rect(anchor.pos - start, head.pos - start)
    val seen = HashSet<Int>()
    val rows = (rect.top until rect.bottom).map { row ->
        val cells = ArrayList<Node>()
        for (col in rect.left until rect.right) {
            val pos = map.cells[row * map.width + col]
            if (!seen.add(pos)) continue
            val own = map.rect(pos)
            var cell = table.nodeAt(pos)!!
            val left = rect.left - own.left
            val right = own.right - rect.right
            if (left > 0) cell = cell.type.createAndFill(cell.removingColumns(0, left))!!
            if (right > 0) cell = cell.type.create(cell.removingColumns(cell.colspan - right, right), cell.content)
            if (own.top < rect.top || own.bottom > rect.bottom) {
                val attrs = cell.attrs + rowspan(minOf(own.bottom, rect.bottom) - maxOf(own.top, rect.top))
                cell = if (own.top < rect.top) cell.type.createAndFill(attrs)!! else cell.type.create(attrs, cell.content)
            }
            cells += cell
        }
        table.child(row).copy(Fragment(cells))
    }
    return Slice(Fragment(rows), 1, 1)
}

private class CellGrid(val rows: List<Fragment>, val width: Int) {
    val height get() = rows.size

    /** Repeats or trims cells to fill an area of another size. */
    fun fitted(newWidth: Int, newHeight: Int): CellGrid {
        var result = rows
        if (width != newWidth) {
            val taken = HashMap<Int, Int>()
            result = rows.mapIndexed { row, source ->
                val cells = ArrayList<Node>()
                var col = taken[row] ?: 0
                var index = 0
                while (col < newWidth && source.childCount > 0) {
                    var cell = source.child(index % source.childCount)
                    if (col + cell.colspan > newWidth) {
                        cell = cell.type.create(cell.removingColumns(cell.colspan, col + cell.colspan - newWidth), cell.content)
                    }
                    cells += cell
                    col += cell.colspan
                    for (below in row + 1 until row + cell.rowspan) taken[below] = (taken[below] ?: 0) + cell.colspan
                    index++
                }
                Fragment(cells)
            }
        }
        if (height != newHeight) {
            val source = result
            result = List(newHeight) { row ->
                Fragment(
                    source[row % source.size].children.map { cell ->
                        if (row + cell.rowspan <= newHeight) cell
                        else cell.type.create(cell.attrs + rowspan(maxOf(1, newHeight - row)), cell.content)
                    },
                )
            }
        }
        return CellGrid(result, newWidth)
    }

    companion object {
        /** Fills short rows with empty cells. */
        fun of(rows: List<Fragment>, cellType: NodeType): CellGrid {
            val widths = ArrayList<Int>()
            for ((index, row) in rows.withIndex()) {
                for (cell in row.children) {
                    while (widths.size < index + cell.rowspan) widths += 0
                    for (r in index until index + cell.rowspan) widths[r] += cell.colspan
                }
            }
            while (widths.size < rows.size) widths += 0
            val width = widths.maxOrNull() ?: 0
            val filled = widths.mapIndexed { index, rowWidth ->
                val row = rows.getOrNull(index) ?: Fragment.EMPTY
                if (rowWidth < width) row.append(Fragment(List(width - rowWidth) { cellType.createAndFill()!! })) else row
            }
            return CellGrid(filled, width)
        }
    }
}

internal fun Transaction.pasteIntoTable(slice: Slice): Boolean {
    if (!isInTable) return false
    val cellType = schema.node("tableCell")
    val grid = cellsIn(slice)
    selection.cells?.let { cells ->
        val start = cells.anchor.tableStart
        val rect = TableMap(cells.anchor.table).rect(cells.anchor.pos - start, cells.head.pos - start)
        val content = grid ?: CellGrid.of(listOf(Fragment(fit(cellType, slice))), cellType)
        insertGrid(content.fitted(rect.width, rect.height), start, rect.top, rect.left)
        return true
    }
    val pos = selection.headPos.cellAround
    if (grid == null || pos == null) return false
    val cell = doc.resolve(pos)
    val rect = TableMap(cell.table).rect(pos - cell.tableStart)
    insertGrid(grid, cell.tableStart, rect.top, rect.left)
    return true
}

private fun fit(type: NodeType, slice: Slice): Node {
    val node = type.createAndFill()!!
    return Transform(node).apply { replace(0, node.content.size, slice) }.doc
}
/** The rows of cells in copied content, or null when it is not part of a table. */
private fun Transaction.cellsIn(slice: Slice): CellGrid? {
    if (slice.size == 0) return null
    var content = slice.content
    var openStart = slice.openStart
    var openEnd = slice.openEnd
    while (content.childCount == 1 && ((openStart > 0 && openEnd > 0) || content.child(0).isTable)) {
        openStart--
        openEnd--
        content = content.child(0).content
    }
    val first = content.first ?: return null
    val row = schema.node("tableRow")
    val cellType = schema.node("tableCell")
    if (first.isRow) {
        val rows = content.children.mapIndexed { index, node ->
            val left = if (index == 0) maxOf(0, openStart - 1) else 0
            val right = if (index == content.childCount - 1) maxOf(0, openEnd - 1) else 0
            if (left > 0 || right > 0) fit(row, Slice(node.content, left, right)).content else node.content
        }
        return CellGrid.of(rows, cellType)
    }
    if (!first.isCell) return null
    val cells = if (openStart > 0 || openEnd > 0) fit(row, Slice(content, openStart, openEnd)).content else content
    return CellGrid.of(listOf(cells), cellType)
}

/** A table being changed. [first] is the step after which [table] was read. */
private class PasteTarget(edit: Transaction, val start: Int) {
    val table = edit.doc.nodeAt(start - 1)!!
    val map = TableMap(table)
    val first = edit.steps.size
}

private fun Transaction.insertGrid(grid: CellGrid, start: Int, top: Int, left: Int) {
    val right = left + grid.width
    val bottom = top + grid.height
    grow(PasteTarget(this, start), right, bottom)
    for (row in listOf(top, bottom)) splitAcrossRow(row, left, right, PasteTarget(this, start))
    for (column in listOf(left, right)) splitAcrossColumn(column, top, bottom, PasteTarget(this, start))
    val target = PasteTarget(this, start)
    for (row in top until bottom) {
        val moved = mapping(target.first)
        val from = moved.map(target.map.position(row, left, target.table) + start)
        val to = moved.map(target.map.position(row, right, target.table) + start)
        replace(from, to, Slice(grid.rows[row - top], 0, 0))
    }
    val done = PasteTarget(this, start)
    selection = Selection.cells(
        doc, start + done.map.position(top, left, done.table), start + done.map.position(bottom - 1, right - 1, done.table),
    )
}
private fun Transaction.grow(target: PasteTarget, width: Int, height: Int) {
    val map = target.map
    fun cell(header: Boolean) = schema.node(if (header) "tableHeader" else "tableCell").createAndFill()!!
    if (width > map.width) {
        var end = target.start
        for (row in target.table.content.children) {
            end += row.nodeSize
            val added = cell(row.lastChild?.isHeaderCell == true)
            val pos = mapping(target.first).map(end - 1)
            replaceWith(pos, pos, Fragment(List(width - map.width) { added }))
        }
    }
    if (height > map.height) {
        val last = (map.height - 1) * map.width
        val cells = List(maxOf(map.width, width)) { col ->
            cell(col < map.width && target.table.nodeAt(map.cells[last + col])!!.isHeaderCell)
        }
        val row = schema.node("tableRow").create(null, Fragment(cells))
        val pos = mapping(target.first).map(target.start + target.table.nodeSize - 2)
        replaceWith(pos, pos, Fragment(List(height - map.height) { row }))
    }
}
/** Cuts merged cells that cross a row edge, so pasted cells line up. */
private fun Transaction.splitAcrossRow(row: Int, left: Int, right: Int, target: PasteTarget) {
    val map = target.map
    if (row == 0 || row == map.height) return
    var col = left
    while (col < right) {
        val index = row * map.width + col
        val pos = map.cells[index]
        col++
        if (map.cells[index - map.width] != pos) continue
        val cell = target.table.nodeAt(pos)!!
        val rect = map.rect(pos)
        setNodeMarkup(mapping(target.first).map(pos + target.start), null, cell.attrs + rowspan(row - rect.top))
        insert(
            mapping(target.first).map(target.start + map.position(row, rect.left, target.table)),
            cell.type.createAndFill(cell.attrs + rowspan(rect.top + cell.rowspan - row))!!,
        )
        col += cell.colspan - 1
    }
}
private fun Transaction.splitAcrossColumn(column: Int, top: Int, bottom: Int, target: PasteTarget) {
    val map = target.map
    if (column == 0 || column == map.width) return
    var row = top
    while (row < bottom) {
        val index = row * map.width + column
        val pos = map.cells[index]
        row++
        if (map.cells[index - 1] != pos) continue
        val cell = target.table.nodeAt(pos)!!
        val kept = column - map.column(pos)
        val at = mapping(target.first).map(pos + target.start)
        setNodeMarkup(at, null, cell.removingColumns(kept, cell.colspan - kept))
        insert(at + cell.nodeSize, cell.type.createAndFill(cell.removingColumns(0, kept))!!)
        row += cell.rowspan - 1
    }
}
