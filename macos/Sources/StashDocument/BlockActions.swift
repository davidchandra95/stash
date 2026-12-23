/// A top-level block or the innermost list item, including any nested content.
public struct WritingBlock {
  public let position: Int
  public let node: Node
  public var end: Int { position + node.nodeSize }
  public var isItem: Bool { node.isListItem }

  public init?(_ doc: Node, at pos: Int) {
    guard (0...doc.content.size).contains(pos) else { return nil }
    let place = doc.resolve(pos)
    if let depth = stride(from: place.depth, through: 1, by: -1).first(where: { place.node($0).isListItem }) {
      position = place.before(depth)
      node = place.node(depth)
    } else if place.depth > 0 {
      position = place.before(1)
      node = place.node(1)
    } else {
      guard let block = doc.nodeAt(pos) else { return nil }
      position = pos
      node = block
    }
  }

  public func textSelection(in doc: Node) -> Selection? {
    let limit = isItem ? position + 1 + node.child(0).nodeSize : end
    guard !node.isLeaf, let start = Selection.find(doc.resolve(position + 1), 1, textOnly: true),
      let finish = Selection.find(doc.resolve(limit - 1), -1, textOnly: true), start.from <= finish.to else { return nil }
    return .text(doc, start.from, finish.to)
  }

  fileprivate func removal(in doc: Node) -> Range<Int> {
    var range = position..<end
    var place = doc.resolve(position)
    while place.depth > 0 && place.parent.childCount == 1 {
      range = place.before()..<place.after()
      place = doc.resolve(range.lowerBound)
    }
    return range
  }

  public enum Action { case up, down, duplicate, delete, below }
}

extension Transaction {
  public func changeBlock(_ block: WritingBlock, _ action: WritingBlock.Action) throws -> Bool {
    let pos = block.position, end = block.end
    guard pos < doc.content.size, doc.nodeAt(pos) === block.node else { return false }
    let place = doc.resolve(pos)
    switch action {
    case .duplicate:
      try insert(end, block.node.duplicated())
      setSelection(.near(doc.resolve(end)))
    case .below:
      let at = place.depth == 0 ? end : place.after(1)
      try insert(at, schema.nodes["paragraph"]!.create())
      setSelection(.text(doc, at + 1))
    case .delete:
      let range = block.removal(in: doc)
      if range.count == doc.content.size {
        try replaceWith(0, range.upperBound, Fragment(schema.nodes["paragraph"]!.create()))
      } else { try delete(range.lowerBound, range.upperBound) }
      setSelection(.near(doc.resolve(min(range.lowerBound, doc.content.size))))
    case .up, .down:
      let index = place.index() + (action == .up ? -1 : 1)
      guard index >= 0 && index < place.parent.childCount else { return false }
      let size = place.parent.child(index).nodeSize
      return try moveBlock(block, to: action == .up ? pos - size : end + size)
    }
    return true
  }

  public func moveBlock(_ block: WritingBlock, to target: Int) throws -> Bool {
    guard block.position < doc.content.size, doc.nodeAt(block.position) === block.node,
      (0...doc.content.size).contains(target), !(block.position...block.end).contains(target) else { return false }
    let destination = doc.resolve(target)
    let wrap = block.isItem && destination.depth == 0
    let node = wrap ? schema.nodes["mixedList"]!.create(doc.resolve(block.position).parent.attrs, Fragment(block.node)) : block.node
    let gap = destination.index()
    guard (destination.depth == 0 || destination.parent.isList),
      destination.parent.canReplace(gap, gap, Fragment(node)) else { return false }
    let range = block.removal(in: doc)
    guard !(range.lowerBound...range.upperBound).contains(target) else { return false }
    let previous = selection
    try delete(range.lowerBound, range.upperBound)
    let at = target > range.upperBound ? target - range.count : target
    try insert(at, node)
    if previous.kind == .text, previous.from > block.position, previous.to < block.end {
      let shift = at - block.position + (wrap ? 1 : 0)
      setSelection(.text(doc, previous.anchor + shift, previous.head + shift))
    } else { setSelection(.near(doc.resolve(at))) }
    return true
  }
}
