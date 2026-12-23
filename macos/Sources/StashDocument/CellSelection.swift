/// Selected table cells: a rectangle between two cells of one table.
extension Selection {
  /// Positions are those of the cells themselves, just before each one.
  public static func cells(_ doc: Node, _ anchorCell: Int, _ headCell: Int? = nil) -> Selection {
    let anchor = doc.resolve(anchorCell), head = headCell.map { doc.resolve($0) } ?? anchor
    let table = anchor.table, start = anchor.tableStart, map = TableMap(table)
    let headPos = head.pos - start
    let others = map.cells(in: map.rect(anchor.pos - start, headPos)).filter { $0 != headPos }
    let ranges = ([headPos] + others).map { pos in
      let from = start + pos + 1
      return from..<from + table.nodeAt(pos)!.content.size
    }
    return Selection(
      .cells, doc.resolve(ranges[0].lowerBound), doc.resolve(ranges[0].upperBound),
      cells: Cells(anchor: anchor, head: head, ranges: ranges))
  }

  struct Cells {
    let anchor: ResolvedPos
    let head: ResolvedPos
    /// The content of each cell, with the head cell first.
    let ranges: [Range<Int>]
  }

  public var anchorCell: Int? { cells?.anchor.pos }
  public var headCell: Int? { cells?.head.pos }
  /// Positions of all selected cells.
  public var selectedCells: [Int] { cells?.ranges.map { $0.lowerBound - 1 } ?? [] }

  func mapCells(_ cells: Cells, _ doc: Node, _ mapping: Mapping) -> Selection {
    let anchor = doc.resolve(mapping.map(cells.anchor.pos)), head = doc.resolve(mapping.map(cells.head.pos))
    guard Self.sameTable(anchor, head) else { return .between(anchor, head) }
    if anchor.table !== cells.anchor.table {
      // A whole row or column stays whole when the table grows.
      if Self.coversRows(cells) { return .rows(doc, anchor.pos, head.pos) }
      if Self.coversColumns(cells) { return .columns(doc, anchor.pos, head.pos) }
    }
    return .cells(doc, anchor.pos, head.pos)
  }
  /// The same two cells, without growing to keep whole rows or columns selected.
  static func exactCells(_ doc: Node, _ anchor: Int, _ head: Int) -> Selection {
    let anchor = doc.resolve(anchor), head = doc.resolve(head)
    return sameTable(anchor, head) ? .cells(doc, anchor.pos, head.pos) : .near(head)
  }
  static func sameTable(_ a: ResolvedPos, _ b: ResolvedPos) -> Bool {
    a.pointsAtCell && b.pointsAtCell && a.depth == b.depth && a.pos >= b.start(b.depth - 1) && a.pos <= b.end(b.depth - 1)
  }

  static func coversColumns(_ cells: Cells) -> Bool {
    let anchorTop = cells.anchor.index(cells.anchor.depth - 1), headTop = cells.head.index(cells.head.depth - 1)
    return min(anchorTop, headTop) == 0
      && max(anchorTop + cells.anchor.nodeAfter!.rowspan, headTop + cells.head.nodeAfter!.rowspan)
        == cells.head.table.childCount
  }
  static func coversRows(_ cells: Cells) -> Bool {
    let map = TableMap(cells.anchor.table), start = cells.anchor.tableStart
    let anchorLeft = map.column(cells.anchor.pos - start), headLeft = map.column(cells.head.pos - start)
    return min(anchorLeft, headLeft) == 0
      && max(anchorLeft + cells.anchor.nodeAfter!.colspan, headLeft + cells.head.nodeAfter!.colspan) == map.width
  }
  public static func columns(_ doc: Node, _ anchorCell: Int, _ headCell: Int) -> Selection {
    let position = doc.resolve(anchorCell), start = position.tableStart, map = TableMap(position.table)
    let anchor = map.rect(anchorCell - start), head = map.rect(headCell - start)
    let top = { (rect: TableMap.Rect) in start + map.cells[rect.left] }
    let bottom = { (rect: TableMap.Rect) in start + map.cells[map.width * (map.height - 1) + rect.right - 1] }
    return anchor.top <= head.top
      ? .cells(doc, anchor.top > 0 ? top(anchor) : anchorCell, head.bottom < map.height ? bottom(head) : headCell)
      : .cells(doc, anchor.bottom < map.height ? bottom(anchor) : anchorCell, head.top > 0 ? top(head) : headCell)
  }
  public static func rows(_ doc: Node, _ anchorCell: Int, _ headCell: Int) -> Selection {
    let position = doc.resolve(anchorCell), start = position.tableStart, map = TableMap(position.table)
    let anchor = map.rect(anchorCell - start), head = map.rect(headCell - start)
    let left = { (rect: TableMap.Rect) in start + map.cells[rect.top * map.width] }
    let right = { (rect: TableMap.Rect) in start + map.cells[map.width * (rect.top + 1) - 1] }
    return anchor.left <= head.left
      ? .cells(doc, anchor.left > 0 ? left(anchor) : anchorCell, head.right < map.width ? right(head) : headCell)
      : .cells(doc, anchor.right < map.width ? right(anchor) : anchorCell, head.left > 0 ? left(head) : headCell)
  }

  /// The selected range. A table with only one end of the selection inside is covered whole,
  /// because half a table cannot be removed or copied.
  public var wholeTables: Range<Int> {
    guard kind == .text else { return from..<to }
    let shared = start.sharedDepth(to)
    let table = { (pos: ResolvedPos) in
      stride(from: shared + 1, through: pos.depth, by: 1).first { pos.node($0).isTable }
    }
    return (table(start).map { start.before($0) } ?? from)..<(table(end).map { end.after($0) } ?? to)
  }

  /// A text selection as close as possible to two positions that may not be in text.
  static func between(_ anchor: ResolvedPos, _ head: ResolvedPos) -> Selection {
    let bias = anchor.pos >= head.pos ? 1 : -1
    var newHead = head, newAnchor = anchor
    if !head.parent.inlineContent {
      guard let found = find(head, bias, textOnly: true) ?? find(head, -bias, textOnly: true) else {
        return near(head, bias)
      }
      newHead = found.headPos
    }
    if !anchor.parent.inlineContent {
      if anchor.pos == head.pos {
        newAnchor = newHead
      } else {
        newAnchor = (find(anchor, -bias, textOnly: true) ?? find(anchor, bias, textOnly: true))!.anchorPos
        if (newAnchor.pos < newHead.pos) != (anchor.pos < head.pos) { newAnchor = newHead }
      }
    }
    return Selection(newAnchor, newHead)
  }

  /// The selection to use instead of one that cuts through a table in a way that cannot be edited.
  func normalized(in doc: Node) -> Selection? {
    if kind == .node, let node {
      if node.isCell { return .cells(doc, from) }
      if node.isRow { return node.childCount > 0 ? .rows(doc, from + 1, from + 1) : nil }
      if node.isTable {
        let map = TableMap(node)
        return map.cells.last.map { .cells(doc, from + 2, from + 1 + $0) }
      }
      return nil
    }
    guard kind == .text, !isEmpty else { return nil }
    if endsAtCellBoundary { return .text(doc, from) }
    let cell = { (pos: ResolvedPos) in (0...pos.depth).last { pos.node($0).isCell }.map { pos.before($0) } }
    if end.parentOffset == 0, cell(start) != cell(end) { return .text(doc, start.start(), start.end()) }
    return nil
  }
  /// Whether nothing but the edges of cells is selected.
  private var endsAtCellBoundary: Bool {
    let from = start, to = end
    if from.pos < to.pos - 6 { return false }
    guard let depth = stride(from: from.depth, through: 0, by: -1).first(where: { from.after($0 + 1) < from.end($0) }),
      ["tableRow", "table"].contains(from.node(depth).type.name)
    else { return false }
    let toDepth = stride(from: to.depth, through: 0, by: -1).first { to.before($0 + 1) > to.start($0) } ?? -1
    return from.pos + from.depth - depth == to.pos - (to.depth - toDepth)
  }
}
