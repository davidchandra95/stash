/// Copying and pasting table cells, ported from prosemirror-tables.
extension Selection.Cells {
  /// The selected cells as table rows. Merged cells that stick out are trimmed to fit.
  func slice() -> Slice {
    let table = anchor.table, start = anchor.tableStart, map = TableMap(table)
    let rect = map.rect(anchor.pos - start, head.pos - start)
    var seen = Set<Int>()
    let rows = (rect.top..<rect.bottom).map { row -> Node in
      var cells: [Node] = []
      for col in rect.left..<rect.right {
        let pos = map.cells[row * map.width + col]
        guard seen.insert(pos).inserted else { continue }
        let own = map.rect(pos)
        var cell = table.nodeAt(pos)!
        let left = rect.left - own.left, right = own.right - rect.right
        if left > 0 { cell = cell.type.createAndFill(cell.removingColumns(0, left))! }
        if right > 0 { cell = cell.type.create(cell.removingColumns(cell.colspan - right, right), cell.content) }
        if own.top < rect.top || own.bottom > rect.bottom {
          let attrs = cell.with(["rowspan": .int(min(own.bottom, rect.bottom) - max(own.top, rect.top))])
          cell = own.top < rect.top ? cell.type.createAndFill(attrs)! : cell.type.create(attrs, cell.content)
        }
        cells.append(cell)
      }
      return table.child(row).copy(Fragment(cells))
    }
    let whole = Selection.coversColumns(self) && Selection.coversRows(self)
    return Slice(whole ? Fragment(table) : Fragment(rows), 1, 1)
  }
}

private struct CellGrid {
  var rows: [Fragment]
  var width = 0
  var height: Int { rows.count }

  init(_ rows: [Fragment], _ cellType: NodeType) {
    var rows = rows
    var widths: [Int] = []
    for (index, row) in rows.enumerated() {
      for cell in row.children {
        while widths.count < index + cell.rowspan { widths.append(0) }
        for r in index..<index + cell.rowspan { widths[r] += cell.colspan }
      }
    }
    while widths.count < rows.count { widths.append(0) }
    width = widths.max() ?? 0
    for (index, rowWidth) in widths.enumerated() {
      if index >= rows.count { rows.append(.empty) }
      if rowWidth < width {
        rows[index] = rows[index].append(
          Fragment(Array(repeating: cellType.createAndFill()!, count: width - rowWidth)))
      }
    }
    self.rows = rows
  }

  /// Repeats or trims cells to fill an area of another size.
  func fitted(_ newWidth: Int, _ newHeight: Int) -> CellGrid {
    var result = self
    if width != newWidth {
      var taken: [Int: Int] = [:]
      result.rows = rows.enumerated().map { row, source in
        var cells: [Node] = []
        var col = taken[row] ?? 0, index = 0
        while col < newWidth, source.childCount > 0 {
          var cell = source.child(index % source.childCount)
          if col + cell.colspan > newWidth {
            cell = cell.type.create(cell.removingColumns(cell.colspan, col + cell.colspan - newWidth), cell.content)
          }
          cells.append(cell)
          col += cell.colspan
          for j in 1..<max(1, cell.rowspan) { taken[row + j, default: 0] += cell.colspan }
          index += 1
        }
        return Fragment(cells)
      }
      result.width = newWidth
    }
    if height != newHeight {
      let source = result.rows
      result.rows = (0..<newHeight).map { row in
        Fragment(
          source[row % source.count].children.map { cell in
            guard row + cell.rowspan > newHeight else { return cell }
            return cell.type.create(cell.with(["rowspan": .int(max(1, newHeight - row))]), cell.content)
          })
      }
    }
    return result
  }
}

extension Transaction {
  func pasteIntoTable(_ slice: Slice) throws -> Bool {
    guard isInTable else { return false }
    let cellType = schema.nodes["tableCell"]!
    var grid = try cells(in: slice)
    if let cells = selection.cells {
      let start = cells.anchor.tableStart
      let rect = TableMap(cells.anchor.table).rect(cells.anchor.pos - start, cells.head.pos - start)
      if grid == nil { grid = CellGrid([Fragment(try fit(cellType, slice))], cellType) }
      try insert(grid!.fitted(rect.right - rect.left, rect.bottom - rect.top), start, rect.top, rect.left)
      return true
    }
    guard let grid, let pos = selection.headPos.cellAround else { return false }
    let cell = doc.resolve(pos), rect = TableMap(cell.table).rect(pos - cell.tableStart)
    try insert(grid, cell.tableStart, rect.top, rect.left)
    return true
  }

  private func fit(_ type: NodeType, _ slice: Slice) throws -> Node {
    let node = type.createAndFill()!
    let transform = Transform(node)
    try transform.replace(0, node.content.size, slice)
    return transform.doc
  }
  /// The rows of cells in copied content, or nil when it is not part of a table.
  private func cells(in slice: Slice) throws -> CellGrid? {
    if slice.size == 0 { return nil }
    var content = slice.content, openStart = slice.openStart, openEnd = slice.openEnd
    while content.childCount == 1, (openStart > 0 && openEnd > 0) || content.child(0).isTable {
      openStart -= 1
      openEnd -= 1
      content = content.child(0).content
    }
    guard let first = content.first else { return nil }
    let row = schema.nodes["tableRow"]!, cellType = schema.nodes["tableCell"]!
    if first.isRow {
      let rows = try content.children.enumerated().map { index, node -> Fragment in
        let left = index == 0 ? max(0, openStart - 1) : 0
        let right = index == content.childCount - 1 ? max(0, openEnd - 1) : 0
        return left > 0 || right > 0 ? try fit(row, Slice(node.content, left, right)).content : node.content
      }
      return CellGrid(rows, cellType)
    }
    guard first.isCell else { return nil }
    let cells = openStart > 0 || openEnd > 0 ? try fit(row, Slice(content, openStart, openEnd)).content : content
    return CellGrid([cells], cellType)
  }

  private func insert(_ grid: CellGrid, _ start: Int, _ top: Int, _ left: Int) throws {
    let right = left + grid.width, bottom = top + grid.height
    var table = doc.nodeAt(start - 1)!, map = TableMap(table), first = steps.count
    let reload = {
      table = self.doc.nodeAt(start - 1)!
      map = TableMap(table)
      first = self.steps.count
    }
    try grow(table, map, start, right, bottom, first)
    reload()
    for edge in [top, bottom] {
      try splitAcross(row: edge, left, right, table, map, start, first)
      reload()
    }
    for edge in [left, right] {
      try splitAcross(column: edge, top, bottom, table, map, start, first)
      reload()
    }
    for row in top..<bottom {
      let moved = mapping.slice(first)
      try replace(
        moved.map(map.position(row, left, table) + start), moved.map(map.position(row, right, table) + start),
        Slice(grid.rows[row - top], 0, 0))
    }
    reload()
    setSelection(
      .cells(doc, start + map.position(top, left, table), start + map.position(bottom - 1, right - 1, table)))
  }
  private func grow(_ table: Node, _ map: TableMap, _ start: Int, _ width: Int, _ height: Int, _ first: Int) throws {
    let cell = schema.nodes["tableCell"]!, header = schema.nodes["tableHeader"]!
    if width > map.width {
      var end = 0
      for row in table.content.children {
        end += row.nodeSize
        let type = row.lastChild?.isHeaderCell == true ? header : cell
        let pos = mapping.slice(first).map(end - 1 + start)
        try replaceWith(pos, pos, Fragment(Array(repeating: type.createAndFill()!, count: width - map.width)))
      }
    }
    if height > map.height {
      let last = (map.height - 1) * map.width
      let cells = (0..<max(map.width, width)).map { col in
        (col < map.width && table.nodeAt(map.cells[last + col])!.isHeaderCell ? header : cell).createAndFill()!
      }
      let row = schema.nodes["tableRow"]!.create(nil, Fragment(cells))
      let pos = mapping.slice(first).map(start + table.nodeSize - 2)
      try replaceWith(pos, pos, Fragment(Array(repeating: row, count: height - map.height)))
    }
  }
  /// Cuts merged cells that cross a row or column edge, so pasted cells line up.
  private func splitAcross(
    row: Int, _ left: Int, _ right: Int, _ table: Node, _ map: TableMap, _ start: Int, _ first: Int
  ) throws {
    if row == 0 || row == map.height { return }
    var col = left
    while col < right {
      let index = row * map.width + col, pos = map.cells[index]
      col += 1
      guard map.cells[index - map.width] == pos else { continue }
      let cell = table.nodeAt(pos)!, rect = map.rect(pos)
      try setNodeMarkup(mapping.slice(first).map(pos + start), nil, cell.with(["rowspan": .int(row - rect.top)]))
      try insert(
        mapping.slice(first).map(start + map.position(row, rect.left, table)),
        cell.type.createAndFill(cell.with(["rowspan": .int(rect.top + cell.rowspan - row)]))!)
      col += cell.colspan - 1
    }
  }
  private func splitAcross(
    column: Int, _ top: Int, _ bottom: Int, _ table: Node, _ map: TableMap, _ start: Int, _ first: Int
  ) throws {
    if column == 0 || column == map.width { return }
    var row = top
    while row < bottom {
      let index = row * map.width + column, pos = map.cells[index]
      row += 1
      guard map.cells[index - 1] == pos else { continue }
      let cell = table.nodeAt(pos)!, left = map.column(pos)
      let target = mapping.slice(first).map(pos + start)
      try setNodeMarkup(target, nil, cell.removingColumns(column - left, cell.colspan - (column - left)))
      try insert(target + cell.nodeSize, cell.type.createAndFill(cell.removingColumns(0, column - left))!)
      row += cell.rowspan - 1
    }
  }
}
