/// Table editing, ported from prosemirror-tables so both apps change tables in the same way.
extension Transaction {
  struct SelectedTable {
    let rect: TableMap.Rect
    var map: TableMap
    var table: Node
    /// Where the table's content starts in the note.
    let start: Int
  }

  public var isInTable: Bool { selection.headPos.isInTable }
  private var cellType: NodeType { schema.nodes["tableCell"]! }
  private var headerType: NodeType { schema.nodes["tableHeader"]! }

  /// The cell that holds the selection. With several selected, the last one.
  private var selectedCell: ResolvedPos? {
    if let cells = selection.cells { return cells.anchor.pos > cells.head.pos ? cells.anchor : cells.head }
    return selection.headPos.cellAround.map { doc.resolve($0) }
  }
  private var selectedTable: SelectedTable? {
    guard isInTable, let cell = selectedCell else { return nil }
    let start = cell.tableStart, map = TableMap(cell.table)
    let rect = selection.cells.map { map.rect($0.anchor.pos - start, $0.head.pos - start) } ?? map.rect(cell.pos - start)
    return SelectedTable(rect: rect, map: map, table: cell.table, start: start)
  }

  // MARK: Creating and deleting

  public func insertTable(rows: Int, columns: Int, headerRow: Bool) throws -> Bool {
    let row = { (type: NodeType) in
      self.schema.nodes["tableRow"]!.create(nil, Fragment(Array(repeating: type.createAndFill()!, count: columns)))
    }
    let content = (0..<rows).map { row(headerRow && $0 == 0 ? headerType : cellType) }
    let offset = selection.from + 1
    try replaceSelection(with: schema.nodes["table"]!.create(nil, Fragment(content)), inheritMarks: false)
    setSelection(.near(doc.resolve(offset)))
    return true
  }
  public func deleteTable() throws -> Bool {
    let position = selection.anchorPos
    for depth in stride(from: position.depth, to: 0, by: -1) where position.node(depth).isTable {
      try delete(position.before(depth), position.after(depth))
      return true
    }
    return false
  }

  /// Delete with cells selected empties them, or removes the table when every cell is selected.
  func deleteCells() throws -> Bool {
    guard let cells = selection.cells else { return false }
    let all = cells.anchor.table.content.children.reduce(0) { $0 + $1.childCount }
    if all == cells.ranges.count { return try deleteTable() }
    let empty = cellType.createAndFill()!.content, first = steps.count
    let start = cells.anchor.tableStart, map = TableMap(cells.anchor.table)
    for pos in map.cells(in: map.rect(cells.anchor.pos - start, cells.head.pos - start)) {
      let cell = cells.anchor.table.nodeAt(pos)!
      if cell.content == empty { continue }
      let moved = mapping.slice(first)
      try replace(
        moved.map(start + pos + 1), moved.map(start + pos + cell.nodeSize - 1), Slice(empty, 0, 0))
    }
    return true
  }
  /// Puts content in the first selected cell and empties the others.
  func replaceCells(with slice: Slice) throws {
    let selection = selection, first = steps.count
    for (index, range) in selection.ranges.enumerated() {
      let moved = mapping.slice(first)
      try replace(moved.map(range.lowerBound), moved.map(range.upperBound), index == 0 ? slice : .empty)
    }
    if let found = Selection.find(doc.resolve(mapping.slice(first).map(selection.to)), -1) { setSelection(found) }
  }

  // MARK: Rows and columns

  public func addColumn(after: Bool) throws -> Bool {
    guard let selected = selectedTable else { return false }
    let map = selected.map, table = selected.table, first = steps.count
    let col = after ? selected.rect.right : selected.rect.left
    let isHeader = { (col: Int) in
      (0..<map.height).allSatisfy { table.nodeAt(map.cells[col + $0 * map.width])!.isHeaderCell }
    }
    // New cells copy the type of a neighbor, but a header column is never extended.
    var reference: Int? = col > 0 ? -1 : 0
    if isHeader(col + reference!) { reference = col == 0 || col == map.width ? nil : 0 }
    var row = 0
    while row < map.height {
      let index = row * map.width + col
      let moved = mapping.slice(first)
      if col > 0, col < map.width, map.cells[index - 1] == map.cells[index] {
        let pos = map.cells[index], cell = table.nodeAt(pos)!
        try setNodeMarkup(moved.map(selected.start + pos), nil, cell.addingColumns(col - map.column(pos)))
        row += cell.rowspan
      } else {
        let type = reference.map { table.nodeAt(map.cells[index + $0])!.type } ?? cellType
        try insert(moved.map(selected.start + map.position(row, col, table)), type.createAndFill()!)
        row += 1
      }
    }
    return true
  }

  public func addRow(after: Bool) throws -> Bool {
    guard let selected = selectedTable else { return false }
    let map = selected.map, table = selected.table, first = steps.count
    let row = after ? selected.rect.bottom : selected.rect.top
    let pos = selected.start + table.content.children[..<row].reduce(0) { $0 + $1.nodeSize }
    let isHeader = { (row: Int) in
      (0..<map.width).allSatisfy { table.nodeAt(map.cells[$0 + row * map.width])!.isHeaderCell }
    }
    var reference: Int? = row > 0 ? -1 : 0
    if isHeader(row + reference!) { reference = row == 0 || row == map.height ? nil : 0 }
    var cells: [Node] = []
    var col = 0
    while col < map.width {
      let index = map.width * row + col
      if row > 0, row < map.height, map.cells[index] == map.cells[index - map.width] {
        let cell = table.nodeAt(map.cells[index])!
        try setNodeMarkup(selected.start + map.cells[index], nil, cell.with(["rowspan": .int(cell.rowspan + 1)]))
        col += cell.colspan
      } else {
        let type = reference.map { table.nodeAt(map.cells[index + $0 * map.width])!.type } ?? cellType
        cells.append(type.createAndFill()!)
        col += 1
      }
    }
    try insert(mapping.slice(first).map(pos), schema.nodes["tableRow"]!.create(nil, Fragment(cells)))
    return true
  }

  /// Adds a row below and puts the caret in its first cell.
  func addRowAndEnter() throws -> Bool {
    guard let selected = selectedTable, try addRow(after: true) else { return false }
    let row = selected.start + selected.table.content.children[..<selected.rect.bottom].reduce(0) { $0 + $1.nodeSize }
    setSelection(.near(doc.resolve(row + 1)))
    return true
  }

  public func deleteColumn() throws -> Bool {
    guard var selected = selectedTable, selected.rect.left > 0 || selected.rect.right < selected.map.width else {
      return false
    }
    for col in (selected.rect.left..<selected.rect.right).reversed() {
      let map = selected.map, first = steps.count
      var row = 0
      while row < map.height {
        let index = row * map.width + col, pos = map.cells[index], cell = selected.table.nodeAt(pos)!
        let start = mapping.slice(first).map(selected.start + pos)
        if (col > 0 && map.cells[index - 1] == pos) || (col < map.width - 1 && map.cells[index + 1] == pos) {
          try setNodeMarkup(start, nil, cell.removingColumns(col - map.column(pos)))
        } else {
          try delete(start, start + cell.nodeSize)
        }
        row += cell.rowspan
      }
      reload(&selected)
    }
    keepCaret(in: selected)
    return true
  }
  public func deleteRow() throws -> Bool {
    guard var selected = selectedTable, selected.rect.top > 0 || selected.rect.bottom < selected.map.height else {
      return false
    }
    for row in (selected.rect.top..<selected.rect.bottom).reversed() {
      let map = selected.map, table = selected.table, first = steps.count
      let start = selected.start + table.content.children[..<row].reduce(0) { $0 + $1.nodeSize }
      try delete(start, start + table.child(row).nodeSize)
      var seen = Set<Int>()
      var col = 0
      while col < map.width {
        let index = row * map.width + col, pos = map.cells[index]
        col += 1
        guard seen.insert(pos).inserted else { continue }
        let cell = table.nodeAt(pos)!
        let shorter = cell.with(["rowspan": .int(cell.rowspan - 1)])
        if row > 0, pos == map.cells[index - map.width] {
          try setNodeMarkup(mapping.slice(first).map(pos + selected.start), nil, shorter)
          col += cell.colspan - 1
        } else if row + 1 < map.height, pos == map.cells[index + map.width] {
          // A cell that started in this row and reaches further down moves to the next row.
          let next = map.position(row + 1, col - 1, table)
          try insert(mapping.slice(first).map(selected.start + next), cell.type.create(shorter, cell.content))
          col += cell.colspan - 1
        }
      }
      reload(&selected)
    }
    keepCaret(in: selected)
    return true
  }
  private func reload(_ selected: inout SelectedTable) {
    selected.table = doc.nodeAt(selected.start - 1)!
    selected.map = TableMap(selected.table)
  }
  /// Deleting the last row or column would otherwise move the caret out of the table.
  private func keepCaret(in selected: SelectedTable) {
    let start = selection.start
    let depth = stride(from: start.depth, to: 0, by: -1).first { start.node($0).isTable }
    if let depth, start.before(depth) == selected.start - 1 { return }
    setSelection(.near(doc.resolve(selected.start + selected.table.content.size), -1))
  }

  // MARK: Cells

  public var canMergeCells: Bool {
    guard let cells = selection.cells, cells.anchor.pos != cells.head.pos, let selected = selectedTable else {
      return false
    }
    // The rectangle must not cut through a merged cell.
    let rect = selected.rect, map = selected.map
    return !(rect.top..<rect.bottom).contains { row in
      let left = row * map.width + rect.left, right = row * map.width + rect.right - 1
      return (rect.left > 0 && map.cells[left] == map.cells[left - 1])
        || (rect.right < map.width && map.cells[right] == map.cells[right + 1])
    }
      && !(rect.left..<rect.right).contains { col in
        let top = rect.top * map.width + col, bottom = (rect.bottom - 1) * map.width + col
        return (rect.top > 0 && map.cells[top] == map.cells[top - map.width])
          || (rect.bottom < map.height && map.cells[bottom] == map.cells[bottom + map.width])
      }
  }
  public func mergeCells() throws -> Bool {
    guard canMergeCells, let selected = selectedTable else { return false }
    let rect = selected.rect, map = selected.map, first = steps.count
    let isEmpty = { (cell: Node) in cell.childCount == 1 && cell.child(0).isTextblock && cell.child(0).childCount == 0 }
    let merged = map.cells[rect.top * map.width + rect.left], cell = selected.table.nodeAt(merged)!
    var seen: Set = [merged]
    var content = Fragment.empty
    for row in rect.top..<rect.bottom {
      for col in rect.left..<rect.right {
        let pos = map.cells[row * map.width + col]
        guard seen.insert(pos).inserted else { continue }
        let other = selected.table.nodeAt(pos)!
        if !isEmpty(other) { content = content.append(other.content) }
        let start = mapping.slice(first).map(pos + selected.start)
        try delete(start, start + other.nodeSize)
      }
    }
    let start = selected.start + merged
    var attrs = cell.addingColumns(cell.colspan, rect.right - rect.left - cell.colspan)
    attrs["rowspan"] = .int(rect.bottom - rect.top)
    try setNodeMarkup(start, nil, attrs)
    if content.size > 0 {
      let end = start + 1 + cell.content.size
      try replaceWith(isEmpty(cell) ? start + 1 : end, end, content)
    }
    setSelection(.cells(doc, start))
    return true
  }

  private var cellToSplit: (pos: Int, node: Node)? {
    if let cells = selection.cells {
      return cells.anchor.pos == cells.head.pos ? (cells.anchor.pos, cells.anchor.nodeAfter!) : nil
    }
    return selection.start.cellAround.map { ($0, doc.nodeAt($0)!) }
  }
  public var canSplitCell: Bool { cellToSplit.map { $0.node.colspan > 1 || $0.node.rowspan > 1 } ?? false }
  public func splitCell() throws -> Bool {
    guard canSplitCell, let (pos, cell) = cellToSplit, let selected = selectedTable else { return false }
    let rect = selected.rect, widths = cell.columnWidths, first = steps.count
    let attrs = (0..<rect.right - rect.left).map { index -> Attrs in
      var attrs = cell.with(["rowspan": .int(1), "colspan": .int(1)])
      if let widths { attrs["colwidth"] = index < widths.count && widths[index] > 0 ? .array([.int(widths[index])]) : .null }
      return attrs
    }
    let wasCells = selection.cells != nil
    var last: Int?
    for row in rect.top..<rect.bottom {
      var target = selected.map.position(row, rect.left, selected.table)
      if row == rect.top { target += cell.nodeSize }
      for (index, col) in (rect.left..<rect.right).enumerated() where col != rect.left || row != rect.top {
        last = mapping.slice(first).map(target + selected.start)
        try insert(last!, cell.type.createAndFill(attrs[index])!)
      }
    }
    try setNodeMarkup(pos, nil, attrs[0])
    if wasCells { setSelection(.cells(doc, pos, last)) }
    return true
  }

  public enum HeaderPart { case row, column, cell }
  public func toggleHeader(_ part: HeaderPart) throws -> Bool {
    guard let selected = selectedTable else { return false }
    let map = selected.map
    let cells = { (rect: TableMap.Rect) in map.cells(in: rect).map { ($0, selected.table.nodeAt($0)!) } }
    let firstRow = TableMap.Rect(left: 0, top: 0, right: map.width, bottom: 1)
    let firstColumn = TableMap.Rect(left: 0, top: 0, right: 1, bottom: map.height)
    let rowOn = cells(firstRow).allSatisfy { $0.1.isHeaderCell }
    let columnOn = cells(firstColumn).allSatisfy { $0.1.isHeaderCell }
    var changed: [(Int, Node)]
    let turnOff: Bool
    switch part {
    case .row:
      // The corner belongs to the header column when there is one.
      var rect = firstRow
      if columnOn { rect.left = 1 }
      (changed, turnOff) = (cells(rect), rowOn)
    case .column:
      var rect = firstColumn
      if rowOn { rect.top = 1 }
      (changed, turnOff) = (cells(rect), columnOn)
    case .cell:
      changed = cells(selected.rect)
      let headers = changed.filter { $0.1.isHeaderCell }
      turnOff = !headers.isEmpty
      if turnOff { changed = headers }
    }
    for (pos, cell) in changed {
      try setNodeMarkup(selected.start + pos, turnOff ? cellType : headerType, cell.attrs)
    }
    return true
  }
  /// Sets the background of the selected cells. Nil removes it.
  public func setCellColor(_ color: String?) throws -> Bool {
    guard isInTable, let cell = selectedCell else { return false }
    let value = color.map { JSONValue.string($0) } ?? .null
    for pos in selection.cells.map({ $0.ranges.map { $0.lowerBound - 1 } }) ?? [cell.pos] {
      let node = doc.nodeAt(pos)!
      if node.attrs["backgroundColor"] != value { try setNodeMarkup(pos, nil, node.with(["backgroundColor": value])) }
    }
    return true
  }
  /// Fixes the width of one column. `table` is the position of the table itself.
  public func setColumnWidth(table: Int, column: Int, width: Int) throws -> Bool {
    guard let node = doc.nodeAt(table), node.isTable else { return false }
    let map = TableMap(node)
    guard column < map.width else { return false }
    for pos in Set((0..<map.height).map { map.cells[$0 * map.width + column] }).sorted() {
      let cell = node.nodeAt(pos)!
      var widths = cell.columnWidths ?? Array(repeating: 0, count: cell.colspan)
      let index = column - map.column(pos)
      guard index < widths.count, widths[index] != width else { continue }
      widths[index] = width
      try setNodeMarkup(table + 1 + pos, nil, cell.with(["colwidth": .array(widths.map { .int($0) })]))
    }
    return true
  }

  // MARK: Moving

  /// Selects the text of the next or previous cell.
  func moveToCell(_ direction: Int) -> Bool {
    guard let cell = selectedCell, isInTable else { return false }
    let table = cell.table, row = cell.index(cell.depth - 1)
    var target: Int?
    if direction < 0 {
      if let before = cell.nodeBefore {
        target = cell.pos - before.nodeSize
      } else {
        var end = cell.before()
        for previous in table.content.children[..<row].reversed() {
          if let last = previous.lastChild {
            target = end - 1 - last.nodeSize
            break
          }
          end -= previous.nodeSize
        }
      }
    } else if cell.index() < cell.parent.childCount - 1 {
      target = cell.pos + cell.nodeAfter!.nodeSize
    } else {
      var start = cell.after()
      for next in table.content.children[(row + 1)...] {
        if next.childCount > 0 {
          target = start + 1
          break
        }
        start += next.nodeSize
      }
    }
    guard let target else { return false }
    setSelection(.between(doc.resolve(target), doc.resolve(target + doc.nodeAt(target)!.nodeSize)))
    return true
  }

  /// Moves the caret out of a cell. The view calls this when the caret is at that edge of the cell.
  public func leaveCell(vertical: Bool, _ direction: Int) -> Bool {
    if let cells = selection.cells {
      setSelection(.near(cells.head, direction))
      return true
    }
    guard let pos = selection.headPos.cellAround else { return false }
    if !vertical {
      setSelection(.near(doc, selection.head + direction, direction))
      return true
    }
    let cell = doc.resolve(pos), start = cell.tableStart
    if let next = TableMap(cell.table).next(pos - start, vertical: true, direction) {
      setSelection(.near(doc.resolve(start + next)))
    } else {
      let depth = cell.depth - 1
      setSelection(.near(doc.resolve(direction < 0 ? cell.before(depth) : cell.after(depth)), direction))
    }
    return true
  }
  /// Extends the selection by a whole cell.
  public func extendCells(vertical: Bool, _ direction: Int) -> Bool {
    let anchor = selection.anchorCell ?? selection.headPos.cellAround
    guard let anchor, let head = selection.headCell ?? selection.headPos.cellAround else { return false }
    let cell = doc.resolve(head), start = cell.tableStart
    guard let next = TableMap(cell.table).next(head - start, vertical: vertical, direction) else { return false }
    setSelection(.cells(doc, anchor, start + next))
    return true
  }

  // MARK: Repairing

  /// Keeps changed tables rectangular, adding or trimming cells where an edit left a gap or overlap.
  func repairTables(changedFrom before: Node? = nil) throws {
    var tables: [(Node, Int)] = []
    Self.changedNodes(before ?? doc.copy(.empty), doc, 0) { node, pos in if node.isTable { tables.append((node, pos)) } }
    let first = steps.count
    for (table, pos) in tables { try repair(table, pos, first) }
  }
  private static func changedNodes(_ old: Node, _ new: Node, _ offset: Int, _ visit: (Node, Int) -> Void) {
    var offset = offset, oldIndex = 0
    for (index, child) in new.content.children.enumerated() {
      let end = min(old.childCount, index + 3)
      if oldIndex < end, let same = (oldIndex..<end).first(where: { old.child($0) === child }) {
        oldIndex = same + 1
      } else if !child.isText {
        visit(child, offset)
        if oldIndex < old.childCount, old.child(oldIndex).sameMarkup(child) {
          changedNodes(old.child(oldIndex), child, offset + 1, visit)
        } else {
          child.content.nodesBetween(0, child.content.size, start: offset + 1, parent: child) { node, pos, _, _ in
            visit(node, pos)
            return true
          }
        }
      }
      offset += child.nodeSize
    }
  }
  private func repair(_ table: Node, _ tablePos: Int, _ first: Int) throws {
    let map = TableMap(table)
    if map.problems.isEmpty { return }
    var missing = [Int](repeating: 0, count: map.height)
    let update = { (pos: Int, attrs: (Node) -> Attrs) in
      guard let cell = table.nodeAt(pos) else { return }
      try self.setNodeMarkup(self.mapping.slice(first).map(tablePos + 1 + pos), nil, attrs(cell))
    }
    for problem in map.problems {
      switch problem {
      case .collision(let row, let pos, let count):
        guard let cell = table.nodeAt(pos) else { continue }
        for j in 0..<cell.rowspan where row + j < map.height { missing[row + j] += count }
        try update(pos) { $0.removingColumns($0.colspan - count, count) }
      case .missing(let row, let count): missing[row] += count
      case .longRowspan(let pos, let count): try update(pos) { $0.with(["rowspan": .int($0.rowspan - count)]) }
      case .widthMismatch(let pos, let widths):
        try update(pos) { $0.with(["colwidth": .array(widths.map { .int($0) })]) }
      case .empty:
        let pos = mapping.slice(first).map(tablePos)
        try delete(pos, pos + table.nodeSize)
        return
      }
    }
    let firstMissing = missing.firstIndex { $0 > 0 }, lastMissing = missing.lastIndex { $0 > 0 }
    var pos = tablePos + 1
    for (index, row) in table.content.children.enumerated() {
      let end = pos + row.nodeSize
      if missing[index] > 0 {
        let type = row.firstChild?.type ?? cellType
        let atStart = (index == 0 || firstMissing == index - 1) && lastMissing == index
        let target = mapping.slice(first).map(atStart ? pos + 1 : end - 1)
        try replaceWith(
          target, target, Fragment(Array(repeating: type.createAndFill()!, count: missing[index])))
      }
      pos = end
    }
  }
}

extension Transaction {
  /// Empties the selected cells and puts the caret in the last one selected, ready to type.
  public func clearCells() throws -> Bool {
    try replaceCells(with: .empty)
    return true
  }
}
