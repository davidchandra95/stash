/// The caret, a range of text, one selected block, or a rectangle of table cells.
public struct Selection: Equatable {
  public enum Kind { case text, node, all, cells }
  public let kind: Kind
  let anchorPos: ResolvedPos
  let headPos: ResolvedPos
  let cells: Cells?

  public static func == (a: Selection, b: Selection) -> Bool {
    a.kind == b.kind && a.anchor == b.anchor && a.head == b.head
      && a.anchorCell == b.anchorCell && a.headCell == b.headCell
  }

  init(_ anchor: ResolvedPos, _ head: ResolvedPos) {
    kind = .text
    cells = nil
    anchorPos = anchor
    headPos = head
  }
  public static func text(_ doc: Node, _ anchor: Int, _ head: Int? = nil) -> Selection {
    let position = doc.resolve(anchor)
    return Selection(position, head.map { $0 == anchor ? position : doc.resolve($0) } ?? position)
  }
  public static func node(_ doc: Node, _ pos: Int) -> Selection {
    Selection(.node, doc.resolve(pos), doc.resolve(pos + (doc.nodeAt(pos)?.nodeSize ?? 0)))
  }
  public static func all(_ doc: Node) -> Selection {
    Selection(.all, doc.resolve(0), doc.resolve(doc.content.size))
  }
  init(_ kind: Kind, _ anchor: ResolvedPos, _ head: ResolvedPos, cells: Cells? = nil) {
    self.kind = kind
    self.cells = cells
    anchorPos = anchor
    headPos = head
  }

  public var anchor: Int { anchorPos.pos }
  public var head: Int { headPos.pos }
  public var from: Int { min(anchor, head) }
  public var to: Int { max(anchor, head) }
  public var start: ResolvedPos { anchor <= head ? anchorPos : headPos }
  public var end: ResolvedPos { anchor <= head ? headPos : anchorPos }
  public var isEmpty: Bool { anchor == head }
  /// Everything selected. Only table cells give more than one range.
  public var ranges: [Range<Int>] { cells?.ranges ?? [from..<to] }
  var cursor: ResolvedPos? { kind == .text && isEmpty ? headPos : nil }
  /// The selected block, when a whole block is selected.
  public var node: Node? { kind == .node ? anchorPos.nodeAfter : nil }

  func map(_ doc: Node, _ mapping: Mapping) -> Selection {
    switch kind {
    case .all: return .all(doc)
    case .cells: return mapCells(cells!, doc, mapping)
    case .node:
      let result = mapping.mapResult(anchor)
      let position = doc.resolve(result.pos)
      return result.deleted || position.nodeAfter == nil ? .near(position) : .node(doc, result.pos)
    case .text:
      let head = doc.resolve(mapping.map(self.head))
      if !head.parent.inlineContent { return .near(head) }
      let anchor = doc.resolve(mapping.map(self.anchor))
      return Selection(anchor.parent.inlineContent ? anchor : head, head)
    }
  }

  static func near(_ position: ResolvedPos, _ direction: Int = 1) -> Selection {
    find(position, direction) ?? find(position, -direction) ?? .all(position.doc)
  }
  /// The closest valid selection at or after (before) a position.
  static func find(_ position: ResolvedPos, _ direction: Int, textOnly: Bool = false) -> Selection? {
    if position.parent.inlineContent { return Selection(position, position) }
    let doc = position.doc
    if let inner = search(doc, position.parent, position.pos, position.index(), direction, textOnly) {
      return inner
    }
    for depth in stride(from: position.depth - 1, through: 0, by: -1) {
      let found =
        direction < 0
        ? search(doc, position.node(depth), position.before(depth + 1), position.index(depth), direction, textOnly)
        : search(
          doc, position.node(depth), position.after(depth + 1), position.index(depth) + 1, direction, textOnly)
      if let found { return found }
    }
    return nil
  }
  static func atStart(_ doc: Node) -> Selection { search(doc, doc, 0, 0, 1, false) ?? .all(doc) }
  static func atEnd(_ doc: Node) -> Selection {
    search(doc, doc, doc.content.size, doc.childCount, -1, false) ?? .all(doc)
  }

  private static func search(
    _ doc: Node, _ node: Node, _ pos: Int, _ index: Int, _ direction: Int, _ textOnly: Bool
  ) -> Selection? {
    if node.inlineContent { return .text(doc, pos) }
    var pos = pos
    var index = index - (direction > 0 ? 0 : 1)
    while let child = node.maybeChild(index) {
      if !child.isAtom {
        if let inner = search(
          doc, child, pos + direction, direction < 0 ? child.childCount : 0, direction, textOnly)
        {
          return inner
        }
      } else if !textOnly && child.isSelectable {
        return .node(doc, pos - (direction < 0 ? child.nodeSize : 0))
      }
      pos += child.nodeSize * direction
      index += direction
    }
    return nil
  }
}
