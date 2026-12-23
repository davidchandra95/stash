/// A position together with every node that contains it.
public struct ResolvedPos {
  struct Level {
    let node: Node
    let index: Int
    /// Absolute position of the child at `index`.
    let offset: Int
  }
  public let pos: Int
  let path: [Level]
  /// Distance from the start of the innermost node.
  public let parentOffset: Int

  init(_ doc: Node, _ pos: Int) {
    precondition(pos >= 0 && pos <= doc.content.size, "Position \(pos) out of range")
    var path: [Level] = []
    var start = 0
    var parentOffset = pos
    var node = doc
    while true {
      let (index, offset) = node.content.findIndex(parentOffset)
      let remaining = parentOffset - offset
      path.append(Level(node: node, index: index, offset: start + offset))
      if remaining == 0 { break }
      node = node.child(index)
      if node.isText { break }
      parentOffset = remaining - 1
      start += offset + 1
    }
    self.pos = pos
    self.path = path
    self.parentOffset = parentOffset
  }

  public var depth: Int { path.count - 1 }
  var doc: Node { path[0].node }
  public var parent: Node { path[depth].node }
  public func node(_ depth: Int) -> Node { path[depth].node }
  public func index(_ depth: Int? = nil) -> Int { path[depth ?? self.depth].index }
  func indexAfter(_ depth: Int? = nil) -> Int {
    let depth = depth ?? self.depth
    return index(depth) + (depth == self.depth && textOffset == 0 ? 0 : 1)
  }
  public func start(_ depth: Int? = nil) -> Int {
    let depth = depth ?? self.depth
    return depth == 0 ? 0 : path[depth - 1].offset + 1
  }
  public func end(_ depth: Int? = nil) -> Int {
    let depth = depth ?? self.depth
    return start(depth) + node(depth).content.size
  }
  public func before(_ depth: Int? = nil) -> Int {
    let depth = depth ?? self.depth
    precondition(depth > 0, "There is no position before the top-level node")
    return depth == self.depth + 1 ? pos : path[depth - 1].offset
  }
  public func after(_ depth: Int? = nil) -> Int {
    let depth = depth ?? self.depth
    precondition(depth > 0, "There is no position after the top-level node")
    return depth == self.depth + 1 ? pos : path[depth - 1].offset + path[depth].node.nodeSize
  }

  var textOffset: Int { pos - path[depth].offset }
  public var nodeAfter: Node? {
    guard let child = parent.maybeChild(index()) else { return nil }
    return textOffset > 0 ? child.cut(textOffset) : child
  }
  public var nodeBefore: Node? {
    if textOffset > 0 { return parent.child(index()).cut(0, textOffset) }
    return index() == 0 ? nil : parent.child(index() - 1)
  }

  /// Formatting that newly typed text gets here.
  public func marks() -> [Mark] {
    let index = index()
    if parent.content.size == 0 { return [] }
    if textOffset > 0 { return parent.child(index).marks }
    var main = parent.maybeChild(index - 1)
    var other = parent.maybeChild(index)
    if main == nil { swap(&main, &other) }
    return Self.inclusive(main!.marks, other)
  }
  func marksAcross(_ end: ResolvedPos) -> [Mark]? {
    guard let after = parent.maybeChild(index()), after.isInline else { return nil }
    return Self.inclusive(after.marks, end.parent.maybeChild(end.index()))
  }
  private static func inclusive(_ marks: [Mark], _ next: Node?) -> [Mark] {
    marks.filter { $0.type.inclusive || next?.marks.contains($0) == true }
  }

  func sharedDepth(_ pos: Int) -> Int {
    var depth = depth
    while depth > 0 {
      if start(depth) <= pos && end(depth) >= pos { return depth }
      depth -= 1
    }
    return 0
  }
  func sameParent(_ other: ResolvedPos) -> Bool { pos - parentOffset == other.pos - other.parentOffset }

  /// The block-level range that covers this position and another.
  func blockRange(_ other: ResolvedPos? = nil, where matches: ((Node) -> Bool)? = nil) -> NodeRange? {
    let other = other ?? self
    if other.pos < pos { return other.blockRange(self, where: matches) }
    var depth = self.depth - (parent.inlineContent || pos == other.pos ? 1 : 0)
    while depth >= 0 {
      if other.pos <= end(depth), matches?(node(depth)) ?? true { return NodeRange(self, other, depth) }
      depth -= 1
    }
    return nil
  }
}

/// A run of sibling nodes.
struct NodeRange {
  let from: ResolvedPos
  let to: ResolvedPos
  let depth: Int
  init(_ from: ResolvedPos, _ to: ResolvedPos, _ depth: Int) {
    self.from = from
    self.to = to
    self.depth = depth
  }
  var start: Int { from.before(depth + 1) }
  var end: Int { to.after(depth + 1) }
  var parent: Node { from.node(depth) }
  var startIndex: Int { from.index(depth) }
  var endIndex: Int { to.indexAfter(depth) }
}
