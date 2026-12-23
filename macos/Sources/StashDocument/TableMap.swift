/// Where every cell of a table sits once merged cells are taken into account.
/// Ported from prosemirror-tables. Cell positions count from the start of the table's content.
public struct TableMap {
  public struct Rect: Equatable {
    public var left: Int
    public var top: Int
    public var right: Int
    public var bottom: Int
  }
  enum Problem {
    case collision(row: Int, pos: Int, count: Int)
    case missing(row: Int, count: Int)
    case longRowspan(pos: Int, count: Int)
    case widthMismatch(pos: Int, widths: [Int])
    case empty
  }

  public let width: Int
  public let height: Int
  /// One entry per grid square, row by row. A merged cell appears in every square it covers.
  public let cells: [Int]
  private(set) var problems: [Problem] = []

  public init(_ table: Node) {
    let width = Self.width(table), height = table.childCount
    var map = [Int](repeating: 0, count: width * height)
    var mapPos = 0, pos = 0
    var widths = [(value: Int, count: Int)?](repeating: nil, count: width)
    for (row, rowNode) in table.content.children.enumerated() {
      pos += 1
      for cell in rowNode.content.children {
        while mapPos < map.count, map[mapPos] != 0 { mapPos += 1 }
        let colspan = cell.colspan, rowspan = cell.rowspan, columns = cell.columnWidths
        for h in 0..<rowspan {
          if h + row >= height {
            problems.append(.longRowspan(pos: pos, count: rowspan - h))
            break
          }
          let start = mapPos + h * width
          for w in 0..<colspan {
            if start + w < map.count, map[start + w] == 0 {
              map[start + w] = pos
            } else {
              problems.append(.collision(row: row, pos: pos, count: colspan - w))
            }
            guard let columns, w < columns.count, columns[w] > 0 else { continue }
            let column = (start + w) % width
            if widths[column] == nil || (widths[column]!.value != columns[w] && widths[column]!.count == 1) {
              widths[column] = (columns[w], 1)
            } else if widths[column]!.value == columns[w] {
              widths[column]!.count += 1
            }
          }
        }
        mapPos += colspan
        pos += cell.nodeSize
      }
      while mapPos < map.count, map[mapPos] != 0 { mapPos += 1 }
      var missing = 0
      while mapPos < (row + 1) * width {
        if map[mapPos] == 0 { missing += 1 }
        mapPos += 1
      }
      if missing > 0 { problems.append(.missing(row: row, count: missing)) }
      pos += 1
    }
    if width == 0 || height == 0 { problems.append(.empty) }
    self.width = width
    self.height = height
    cells = map
    if widths.contains(where: { $0.map { $0.count < height } ?? false }) { findBadWidths(widths.map { $0?.value }, table) }
  }

  private static func width(_ table: Node) -> Int {
    var width = 0
    for (row, rowNode) in table.content.children.enumerated() {
      var rowWidth = rowNode.content.children.reduce(0) { $0 + $1.colspan }
      for (index, previous) in table.content.children[..<row].enumerated() {
        for cell in previous.content.children where index + cell.rowspan > row { rowWidth += cell.colspan }
      }
      width = max(width, rowWidth)
    }
    return width
  }
  private mutating func findBadWidths(_ widths: [Int?], _ table: Node) {
    var seen = Set<Int>()
    for (index, pos) in cells.enumerated() where pos != 0 && seen.insert(pos).inserted {
      let cell = table.nodeAt(pos)!, current = cell.columnWidths
      var updated: [Int]?
      for j in 0..<cell.colspan {
        guard let width = widths[(index + j) % self.width], current == nil || current![safe: j] != width else { continue }
        if updated == nil { updated = current ?? Array(repeating: 0, count: cell.colspan) }
        if j < updated!.count { updated![j] = width }
      }
      if let updated { problems.insert(.widthMismatch(pos: pos, widths: updated), at: 0) }
    }
  }

  /// The grid squares one cell covers.
  public func rect(_ pos: Int) -> Rect {
    guard let index = cells.firstIndex(of: pos) else { preconditionFailure("No cell with offset \(pos)") }
    let left = index % width, top = index / width
    var right = left + 1, bottom = top + 1
    while right < width, cells[top * width + right] == pos { right += 1 }
    while bottom < height, cells[bottom * width + left] == pos { bottom += 1 }
    return Rect(left: left, top: top, right: right, bottom: bottom)
  }
  func column(_ pos: Int) -> Int { cells.firstIndex(of: pos)! % width }

  func rect(_ a: Int, _ b: Int) -> Rect {
    let a = rect(a), b = rect(b)
    return Rect(
      left: min(a.left, b.left), top: min(a.top, b.top), right: max(a.right, b.right),
      bottom: max(a.bottom, b.bottom))
  }
  /// Cells whose top left square is inside the rectangle.
  func cells(in rect: Rect) -> [Int] {
    var result: [Int] = []
    var seen = Set<Int>()
    for row in rect.top..<rect.bottom {
      for col in rect.left..<rect.right {
        let index = row * width + col, pos = cells[index]
        guard seen.insert(pos).inserted else { continue }
        if col == rect.left && col > 0 && cells[index - 1] == pos { continue }
        if row == rect.top && row > 0 && cells[index - width] == pos { continue }
        result.append(pos)
      }
    }
    return result
  }
  func next(_ pos: Int, vertical: Bool, _ direction: Int) -> Int? {
    let rect = rect(pos)
    if vertical {
      if direction < 0 ? rect.top == 0 : rect.bottom == height { return nil }
      return cells[rect.left + width * (direction < 0 ? rect.top - 1 : rect.bottom)]
    }
    if direction < 0 ? rect.left == 0 : rect.right == width { return nil }
    return cells[rect.top * width + (direction < 0 ? rect.left - 1 : rect.right)]
  }
  /// Where a cell for this square is, or would be inserted.
  func position(_ row: Int, _ col: Int, _ table: Node) -> Int {
    let start = table.content.children[..<row].reduce(0) { $0 + $1.nodeSize }
    var index = col + row * width
    let end = (row + 1) * width
    while index < end, cells[index] < start { index += 1 }
    return index == end ? start + table.child(row).nodeSize - 1 : cells[index]
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension Node {
  public var isTable: Bool { type.name == "table" }
  var isRow: Bool { type.name == "tableRow" }
  public var isHeaderCell: Bool { type.name == "tableHeader" }
  public var isCell: Bool { type.name == "tableCell" || isHeaderCell }
  public var colspan: Int { max(1, attrs["colspan"]?.int ?? 1) }
  public var rowspan: Int { max(1, attrs["rowspan"]?.int ?? 1) }
  /// Column widths chosen by the user. Zero means automatic.
  public var columnWidths: [Int]? { attrs["colwidth"]?.array?.map { $0.int ?? 0 } }

  func removingColumns(_ pos: Int, _ count: Int = 1) -> Attrs {
    var result = attrs
    result["colspan"] = .int(colspan - count)
    if var widths = columnWidths {
      widths.removeSubrange(min(pos, widths.count)..<min(pos + count, widths.count))
      result["colwidth"] = widths.contains { $0 > 0 } ? .array(widths.map { .int($0) }) : .null
    }
    return result
  }
  func addingColumns(_ pos: Int, _ count: Int = 1) -> Attrs {
    var result = attrs
    result["colspan"] = .int(colspan + count)
    if var widths = columnWidths {
      widths.insert(contentsOf: Array(repeating: 0, count: max(0, count)), at: min(pos, widths.count))
      result["colwidth"] = .array(widths.map { .int($0) })
    }
    return result
  }
  func with(_ attrs: Attrs) -> Attrs { self.attrs.merging(attrs) { $1 } }
}

extension ResolvedPos {
  /// The position of the table cell that holds this position.
  public var cellAround: Int? {
    for depth in stride(from: depth - 1, to: 0, by: -1) where node(depth).isRow { return before(depth + 1) }
    return nil
  }
  var isInTable: Bool { (0...depth).contains { node($0).isRow } }
  var pointsAtCell: Bool { parent.isRow && nodeAfter != nil }
  /// For a position just before a cell.
  var table: Node { node(depth - 1) }
  var tableStart: Int { start(depth - 1) }
}
