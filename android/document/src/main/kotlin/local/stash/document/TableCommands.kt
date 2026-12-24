package local.stash.document

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/*
 * Table editing, ported from prosemirror-tables so all apps change tables in the same way.
 */

/** [start] is where the table's content starts in the note. */
private class SelectedTable(val rect: TableMap.Rect, val map: TableMap, val table: Node, val start: Int) {
    fun cell(index: Int) = table.nodeAt(map.cells[index])!!
    fun isHeaderColumn(col: Int) = (0 until map.height).all { cell(col + it * map.width).isHeaderCell }
    fun isHeaderRow(row: Int) = (0 until map.width).all { cell(it + row * map.width).isHeaderCell }
}

val Transaction.isInTable: Boolean get() = selection.headPos.isInTable
private val Transaction.cellType get() = schema.node("tableCell")
private val Transaction.headerType get() = schema.node("tableHeader")

/** The cell that holds the selection. With several selected, the last one. */
private val Transaction.selectedCell: ResolvedPos? get() {
    val cells = selection.cells ?: return selection.headPos.cellAround?.let { doc.resolve(it) }
    return if (cells.anchor.pos > cells.head.pos) cells.anchor else cells.head
}
private val Transaction.selectedTable: SelectedTable? get() {
    val cell = (if (isInTable) selectedCell else null) ?: return null
    val start = cell.tableStart
    val map = TableMap(cell.table)
    val rect = selection.cells?.let { map.rect(it.anchor.pos - start, it.head.pos - start) } ?: map.rect(cell.pos - start)
    return SelectedTable(rect, map, cell.table, start)
}
/** The same table after some steps. */
private fun Transaction.reload(selected: SelectedTable): SelectedTable {
    val table = doc.nodeAt(selected.start - 1)!!
    return SelectedTable(selected.rect, TableMap(table), table, selected.start)
}

// Creating and deleting

fun Transaction.insertTable(rows: Int, columns: Int, headerRow: Boolean): Boolean {
    val content = List(rows) { row ->
        val cell = (if (headerRow && row == 0) headerType else cellType).createAndFill()!!
        schema.node("tableRow").create(null, Fragment(List(columns) { cell }))
    }
    val offset = selection.from + 1
    replaceSelection(schema.node("table").create(null, Fragment(content)), inheritMarks = false)
    selection = Selection.near(doc.resolve(offset))
    return true
}
fun Transaction.deleteTable(): Boolean {
    val position = selection.anchorPos
    val depth = position.innermost { it.isTable } ?: return false
    delete(position.before(depth), position.after(depth))
    return true
}

/** Delete with cells selected empties them, or removes the table when every cell is selected. */
internal fun Transaction.deleteCells(): Boolean {
    val cells = selection.cells ?: return false
    val table = cells.anchor.table
    if (table.content.children.sumOf { it.childCount } == cells.ranges.size) return deleteTable()
    val empty = cellType.createAndFill()!!.content
    val first = steps.size
    val start = cells.anchor.tableStart
    val map = TableMap(table)
    for (pos in map.cellsIn(map.rect(cells.anchor.pos - start, cells.head.pos - start))) {
        val cell = table.nodeAt(pos)!!
        if (cell.content == empty) continue
        val moved = mapping(first)
        replace(moved.map(start + pos + 1), moved.map(start + pos + cell.nodeSize - 1), Slice(empty, 0, 0))
    }
    return true
}
/** Puts content in the first selected cell and empties the others. */
internal fun Transaction.replaceCells(slice: Slice) {
    val original = selection
    val first = steps.size
    for ((index, range) in original.ranges.withIndex()) {
        val moved = mapping(first)
        replace(moved.map(range.from), moved.map(range.to), if (index == 0) slice else Slice.EMPTY)
    }
    Selection.find(doc.resolve(mapping(first).map(original.to)), -1)?.let { selection = it }
}
/** Empties the selected cells and puts the caret in the last one selected, ready to type. */
fun Transaction.clearCells(): Boolean {
    replaceCells(Slice.EMPTY)
    return true
}

// Rows and columns

fun Transaction.addColumn(after: Boolean): Boolean {
    val selected = selectedTable ?: return false
    val map = selected.map
    val first = steps.size
    val col = if (after) selected.rect.right else selected.rect.left
    // New cells copy the type of a neighbor, but a header column is never extended.
    var reference: Int? = if (col > 0) -1 else 0
    if (selected.isHeaderColumn(if (col > 0) col - 1 else 0)) reference = if (col == 0 || col == map.width) null else 0
    var row = 0
    while (row < map.height) {
        val index = row * map.width + col
        val moved = mapping(first)
        if (col > 0 && col < map.width && map.cells[index - 1] == map.cells[index]) {
            val pos = map.cells[index]
            val cell = selected.cell(index)
            setNodeMarkup(moved.map(selected.start + pos), null, cell.addingColumns(col - map.column(pos)))
            row += cell.rowspan
        } else {
            val type = reference?.let { selected.cell(index + it).type } ?: cellType
            insert(moved.map(selected.start + map.position(row, col, selected.table)), type.createAndFill()!!)
            row++
        }
    }
    return true
}

fun Transaction.addRow(after: Boolean): Boolean {
    val selected = selectedTable ?: return false
    val map = selected.map
    val first = steps.size
    val row = if (after) selected.rect.bottom else selected.rect.top
    val pos = selected.start + selected.table.rowStart(row)
    var reference: Int? = if (row > 0) -1 else 0
    if (selected.isHeaderRow(if (row > 0) row - 1 else 0)) reference = if (row == 0 || row == map.height) null else 0
    val cells = ArrayList<Node>()
    var col = 0
    while (col < map.width) {
        val index = map.width * row + col
        if (row > 0 && row < map.height && map.cells[index] == map.cells[index - map.width]) {
            val cell = selected.cell(index)
            setNodeMarkup(selected.start + map.cells[index], null, cell.attrs + rowspan(cell.rowspan + 1))
            col += cell.colspan
        } else {
            val type = reference?.let { selected.cell(index + it * map.width).type } ?: cellType
            cells += type.createAndFill()!!
            col++
        }
    }
    insert(mapping(first).map(pos), schema.node("tableRow").create(null, Fragment(cells)))
    return true
}

/** Enters the first new cell. A merged cell may extend into the new row. */
fun Transaction.addRowAndEnter(after: Boolean = true): Boolean {
    val selected = selectedTable ?: return false
    if (!addRow(after)) return false
    val row = if (after) selected.rect.bottom else selected.rect.top
    val next = reload(selected)
    selection = Selection.near(doc, next.start + next.table.rowStart(row) + 1)
    return true
}

/** Enter the new column on the same row, including when the old cell spans columns. */
fun Transaction.addColumnAndEnter(after: Boolean): Boolean {
    val selected = selectedTable ?: return false
    if (!addColumn(after)) return false
    val column = if (after) selected.rect.right else selected.rect.left
    val next = reload(selected)
    selection = Selection.near(doc, next.start + next.map.cells[selected.rect.top * next.map.width + column])
    return true
}

/** Keep at least one row and column. Only Remove table should remove the whole table. */
val Transaction.canDeleteColumn: Boolean get() = selectedTable?.run { rect.width < map.width } == true
val Transaction.canDeleteRow: Boolean get() = selectedTable?.run { rect.height < map.height } == true

fun Transaction.deleteColumn(): Boolean {
    var selected = selectedTable ?: return false
    if (selected.rect.width == selected.map.width) return false
    for (col in selected.rect.right - 1 downTo selected.rect.left) {
        val map = selected.map
        val first = steps.size
        var row = 0
        while (row < map.height) {
            val index = row * map.width + col
            val pos = map.cells[index]
            val cell = selected.cell(index)
            val start = mapping(first).map(selected.start + pos)
            if ((col > 0 && map.cells[index - 1] == pos) || (col < map.width - 1 && map.cells[index + 1] == pos)) {
                setNodeMarkup(start, null, cell.removingColumns(col - map.column(pos)))
            } else {
                delete(start, start + cell.nodeSize)
            }
            row += cell.rowspan
        }
        selected = reload(selected)
    }
    keepCaretIn(selected)
    return true
}
fun Transaction.deleteRow(): Boolean {
    var selected = selectedTable ?: return false
    if (selected.rect.height == selected.map.height) return false
    for (row in selected.rect.bottom - 1 downTo selected.rect.top) {
        val map = selected.map
        val table = selected.table
        val first = steps.size
        val start = selected.start + table.rowStart(row)
        delete(start, start + table.child(row).nodeSize)
        val seen = HashSet<Int>()
        var col = 0
        while (col < map.width) {
            val index = row * map.width + col
            val pos = map.cells[index]
            col++
            if (!seen.add(pos)) continue
            val cell = table.nodeAt(pos)!!
            val shorter = cell.attrs + rowspan(cell.rowspan - 1)
            if (row > 0 && pos == map.cells[index - map.width]) {
                setNodeMarkup(mapping(first).map(pos + selected.start), null, shorter)
                col += cell.colspan - 1
            } else if (row + 1 < map.height && pos == map.cells[index + map.width]) {
                // A cell that started in this row and reaches further down moves to the next row.
                val next = map.position(row + 1, col - 1, table)
                insert(mapping(first).map(selected.start + next), cell.type.create(shorter, cell.content))
                col += cell.colspan - 1
            }
        }
        selected = reload(selected)
    }
    keepCaretIn(selected)
    return true
}
/** Deleting the last row or column would otherwise move the caret out of the table. */
private fun Transaction.keepCaretIn(selected: SelectedTable) {
    val start = selection.start
    val depth = start.innermost { it.isTable }
    if (depth != null && start.before(depth) == selected.start - 1) return
    selection = Selection.near(doc.resolve(selected.start + selected.table.content.size), -1)
}

// Cells

/** Information for the table menu, computed only when it opens. */
data class TableOptions(
    val headerRow: Boolean, val headerColumn: Boolean, val headerCell: Boolean,
    val color: String?, val width: Int?, val canRemoveRow: Boolean, val canRemoveColumn: Boolean,
)

fun Transaction.tableOptions(): TableOptions? {
    val selected = selectedTable ?: return null
    val cell = selected.cell(selected.rect.top * selected.map.width + selected.rect.left)
    return TableOptions(
        selected.isHeaderRow(0), selected.isHeaderColumn(0), cell.isHeaderCell,
        (cell.attrs["backgroundColor"] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content,
        cell.columnWidths?.firstOrNull()?.takeIf { it > 0 },
        selected.rect.height < selected.map.height, selected.rect.width < selected.map.width,
    )
}

fun Transaction.resizeColumn(width: Int): Boolean {
    val selected = selectedTable ?: return false
    return setColumnWidth(selected.start - 1, selected.rect.left, width)
}

/** A second tap sets the opposite corner. Never join cells belonging to different tables. */
fun Transaction.selectCellsTo(position: Int? = null): Boolean {
    val anchor = selection.anchorCell ?: selection.headPos.cellAround ?: return false
    val target = position ?: anchor
    if (doc.nodeAt(target)?.isCell != true || doc.resolve(anchor).tableStart != doc.resolve(target).tableStart) return false
    selection = Selection.cells(doc, anchor, target)
    return true
}

fun Transaction.finishCellSelection(): Boolean {
    val head = selection.headCell ?: return false
    selection = Selection.near(doc, head)
    return true
}

val Transaction.canMergeCells: Boolean get() {
    val cells = selection.cells ?: return false
    if (cells.anchor.pos == cells.head.pos) return false
    val selected = selectedTable ?: return false
    val rect = selected.rect
    val map = selected.map
    fun at(row: Int, col: Int) = map.cells[row * map.width + col]
    // The rectangle must not cut through a merged cell.
    return (rect.top until rect.bottom).none { row ->
        (rect.left > 0 && at(row, rect.left) == at(row, rect.left - 1)) ||
            (rect.right < map.width && at(row, rect.right - 1) == at(row, rect.right))
    } && (rect.left until rect.right).none { col ->
        (rect.top > 0 && at(rect.top, col) == at(rect.top - 1, col)) ||
            (rect.bottom < map.height && at(rect.bottom - 1, col) == at(rect.bottom, col))
    }
}
fun Transaction.mergeCells(): Boolean {
    if (!canMergeCells) return false
    val selected = selectedTable ?: return false
    val rect = selected.rect
    val map = selected.map
    val first = steps.size
    fun isEmpty(cell: Node) = cell.childCount == 1 && cell.child(0).isTextblock && cell.child(0).childCount == 0
    val merged = map.cells[rect.top * map.width + rect.left]
    val cell = selected.table.nodeAt(merged)!!
    val seen = hashSetOf(merged)
    var content = Fragment.EMPTY
    for (row in rect.top until rect.bottom) {
        for (col in rect.left until rect.right) {
            val pos = map.cells[row * map.width + col]
            if (!seen.add(pos)) continue
            val other = selected.table.nodeAt(pos)!!
            if (!isEmpty(other)) content = content.append(other.content)
            val start = mapping(first).map(pos + selected.start)
            delete(start, start + other.nodeSize)
        }
    }
    val start = selected.start + merged
    setNodeMarkup(start, null, cell.addingColumns(cell.colspan, rect.width - cell.colspan) + rowspan(rect.height))
    if (content.size > 0) {
        val end = start + 1 + cell.content.size
        replaceWith(if (isEmpty(cell)) start + 1 else end, end, content)
    }
    selection = Selection.cells(doc, start)
    return true
}

/** The position of the one selected cell. */
private val Transaction.cellToSplit: Int? get() {
    val cells = selection.cells ?: return selection.start.cellAround
    return cells.anchor.pos.takeIf { it == cells.head.pos }
}
val Transaction.canSplitCell: Boolean get() {
    val cell = doc.nodeAt(cellToSplit ?: return false)!!
    return cell.colspan > 1 || cell.rowspan > 1
}
fun Transaction.splitCell(): Boolean {
    if (!canSplitCell) return false
    val pos = cellToSplit!!
    val cell = doc.nodeAt(pos)!!
    val selected = selectedTable ?: return false
    val rect = selected.rect
    val first = steps.size
    val attrs = List(rect.width) { index ->
        val width = cell.columnWidths?.let { widths ->
            val own = widths.getOrNull(index) ?: 0
            mapOf("colwidth" to if (own > 0) JsonArray(listOf(JsonPrimitive(own))) else JsonNull)
        }
        cell.attrs + mapOf("rowspan" to JsonPrimitive(1), "colspan" to JsonPrimitive(1)) + width.orEmpty()
    }
    val wasCells = selection.cells != null
    var last = pos
    for (row in rect.top until rect.bottom) {
        val target = selected.start + selected.map.position(row, rect.left, selected.table) +
            if (row == rect.top) cell.nodeSize else 0
        for (index in (if (row == rect.top) 1 else 0) until rect.width) {
            last = mapping(first).map(target)
            insert(last, cell.type.createAndFill(attrs[index])!!)
        }
    }
    setNodeMarkup(pos, null, attrs[0])
    if (wasCells) selection = Selection.cells(doc, pos, last)
    return true
}

enum class HeaderPart { ROW, COLUMN, CELL }
fun Transaction.toggleHeader(part: HeaderPart): Boolean {
    val selected = selectedTable ?: return false
    val map = selected.map
    fun cells(rect: TableMap.Rect) = map.cellsIn(rect).map { it to selected.table.nodeAt(it)!! }
    val firstRow = TableMap.Rect(0, 0, map.width, 1)
    val firstColumn = TableMap.Rect(0, 0, 1, map.height)
    val rowOn = cells(firstRow).all { it.second.isHeaderCell }
    val columnOn = cells(firstColumn).all { it.second.isHeaderCell }
    val turnOff: Boolean
    var changed: List<Pair<Int, Node>>
    when (part) {
        // The corner belongs to the header column when there is one.
        HeaderPart.ROW -> {
            changed = cells(if (columnOn) firstRow.copy(left = 1) else firstRow)
            turnOff = rowOn
        }
        HeaderPart.COLUMN -> {
            changed = cells(if (rowOn) firstColumn.copy(top = 1) else firstColumn)
            turnOff = columnOn
        }
        HeaderPart.CELL -> {
            changed = cells(selected.rect)
            val headers = changed.filter { it.second.isHeaderCell }
            turnOff = headers.isNotEmpty()
            if (turnOff) changed = headers
        }
    }
    for ((pos, cell) in changed) setNodeMarkup(selected.start + pos, if (turnOff) cellType else headerType, cell.attrs)
    return true
}
/** Sets the background of the selected cells. Null removes it. */
fun Transaction.setCellColor(color: String?): Boolean {
    val cell = (if (isInTable) selectedCell else null) ?: return false
    val value = JsonPrimitive(color)
    for (pos in selection.selectedCells.ifEmpty { listOf(cell.pos) }) {
        val node = doc.nodeAt(pos)!!
        if (node.attrs["backgroundColor"] != value) setNodeMarkup(pos, null, node.attrs + ("backgroundColor" to value))
    }
    return true
}
/** Fixes the width of one column. [table] is the position of the table itself. */
fun Transaction.setColumnWidth(table: Int, column: Int, width: Int): Boolean {
    val node = doc.nodeAt(table)
    if (node == null || !node.isTable) return false
    val map = TableMap(node)
    if (column !in 0 until map.width || width < 0) return false
    for (pos in (0 until map.height).map { map.cells[it * map.width + column] }.distinct()) {
        val cell = node.nodeAt(pos)!!
        val widths = (cell.columnWidths ?: List(cell.colspan) { 0 }).toMutableList()
        val index = column - map.column(pos)
        if (index >= widths.size || widths[index] == width) continue
        widths[index] = width
        setNodeMarkup(table + 1 + pos, null, cell.attrs + columnWidths(widths))
    }
    return true
}

// Moving

/** Selects the text of the next or previous cell. */
fun Transaction.moveToCell(direction: Int): Boolean {
    val cell = (if (isInTable) selectedCell else null) ?: return false
    val rows = cell.table.content.children
    val starts = rows.runningFold(cell.tableStart) { start, row -> start + row.nodeSize }
    val cells = rows.flatMapIndexed { index, row ->
        row.content.children.runningFold(starts[index] + 1) { start, child -> start + child.nodeSize }.dropLast(1)
    }
    val target = cells.getOrNull(cells.indexOf(cell.pos) + direction) ?: return false
    selection = Selection.between(doc.resolve(target), doc.resolve(target + doc.nodeAt(target)!!.nodeSize))
    return true
}

/** Moves the caret out of a cell. The view calls this when the caret is at that edge of the cell. */
fun Transaction.leaveCell(vertical: Boolean, direction: Int): Boolean {
    selection.cells?.let {
        selection = Selection.near(it.head, direction)
        return true
    }
    val pos = selection.headPos.cellAround ?: return false
    if (!vertical) {
        selection = Selection.near(doc, selection.head + direction, direction)
        return true
    }
    val cell = doc.resolve(pos)
    val start = cell.tableStart
    val next = TableMap(cell.table).next(pos - start, vertical = true, direction)
    selection = if (next != null) {
        Selection.near(doc.resolve(start + next))
    } else {
        Selection.near(doc.resolve(if (direction < 0) cell.before(cell.depth - 1) else cell.after(cell.depth - 1)), direction)
    }
    return true
}
/** Extends the selection by a whole cell. */
fun Transaction.extendCells(vertical: Boolean, direction: Int): Boolean {
    val anchor = selection.anchorCell ?: selection.headPos.cellAround ?: return false
    val head = selection.headCell ?: selection.headPos.cellAround ?: return false
    val cell = doc.resolve(head)
    val start = cell.tableStart
    val next = TableMap(cell.table).next(head - start, vertical, direction) ?: return false
    selection = Selection.cells(doc, anchor, start + next)
    return true
}

// Repairing

/** Keeps changed tables rectangular, adding or trimming cells where an edit left a gap or overlap. */
internal fun Transaction.repairTables(changedFrom: Node?) {
    val tables = ArrayList<Pair<Node, Int>>()
    changedNodes(changedFrom ?: doc.copy(Fragment.EMPTY), doc, 0) { node, pos -> if (node.isTable) tables += node to pos }
    val first = steps.size
    for ((table, pos) in tables) repair(table, pos, first)
}
private fun changedNodes(old: Node, new: Node, start: Int, visit: (Node, Int) -> Unit) {
    var offset = start
    var oldIndex = 0
    for ((index, child) in new.content.children.withIndex()) {
        val same = (oldIndex until minOf(old.childCount, index + 3)).firstOrNull { old.child(it) === child }
        if (same != null) {
            oldIndex = same + 1
        } else if (!child.isText) {
            visit(child, offset)
            if (oldIndex < old.childCount && old.child(oldIndex).sameMarkup(child)) {
                changedNodes(old.child(oldIndex), child, offset + 1, visit)
            } else {
                child.content.nodesBetween(0, child.content.size, offset + 1, child) { node, pos, _, _ ->
                    visit(node, pos)
                    true
                }
            }
        }
        offset += child.nodeSize
    }
}
private fun Transaction.repair(table: Node, tablePos: Int, first: Int) {
    val map = TableMap(table)
    if (map.problems.isEmpty()) return
    val missing = IntArray(map.height)
    fun update(pos: Int, attrs: (Node) -> Attrs) {
        val cell = table.nodeAt(pos) ?: return
        setNodeMarkup(mapping(first).map(tablePos + 1 + pos), null, attrs(cell))
    }
    for (problem in map.problems) {
        when (problem) {
            is TableMap.Problem.Collision -> {
                val cell = table.nodeAt(problem.pos) ?: continue
                for (row in problem.row until minOf(problem.row + cell.rowspan, map.height)) missing[row] += problem.count
                update(problem.pos) { it.removingColumns(it.colspan - problem.count, problem.count) }
            }
            is TableMap.Problem.Missing -> missing[problem.row] += problem.count
            is TableMap.Problem.LongRowspan -> update(problem.pos) { it.attrs + rowspan(it.rowspan - problem.count) }
            is TableMap.Problem.WidthMismatch -> update(problem.pos) { it.attrs + columnWidths(problem.widths) }
            TableMap.Problem.Empty -> {
                val pos = mapping(first).map(tablePos)
                return delete(pos, pos + table.nodeSize)
            }
        }
    }
    val firstMissing = missing.indexOfFirst { it > 0 }
    val lastMissing = missing.indexOfLast { it > 0 }
    var pos = tablePos + 1
    for ((index, row) in table.content.children.withIndex()) {
        val end = pos + row.nodeSize
        if (missing[index] > 0) {
            val cell = (row.firstChild?.type ?: cellType).createAndFill()!!
            val atStart = (index == 0 || firstMissing == index - 1) && lastMissing == index
            val target = mapping(first).map(if (atStart) pos + 1 else end - 1)
            replaceWith(target, target, Fragment(List(missing[index]) { cell }))
        }
        pos = end
    }
}
