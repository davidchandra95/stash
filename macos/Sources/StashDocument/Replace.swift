extension Node {
  /// Replaces a range with a slice whose open sides already line up.
  func replace(_ from: Int, _ to: Int, _ slice: Slice) throws -> Node {
    let start = resolve(from), end = resolve(to)
    guard slice.openStart <= start.depth else {
      throw DocumentError.invalidReplacement("Inserted content is deeper than its destination")
    }
    guard start.depth - slice.openStart == end.depth - slice.openEnd else {
      throw DocumentError.invalidReplacement("Inconsistent open depths")
    }
    return try Self.replaceOuter(start, end, slice, 0)
  }

  private static func replaceOuter(_ from: ResolvedPos, _ to: ResolvedPos, _ slice: Slice, _ depth: Int)
    throws -> Node
  {
    let index = from.index(depth), node = from.node(depth)
    if index == to.index(depth) && depth < from.depth - slice.openStart {
      return node.copy(node.content.replaceChild(index, try replaceOuter(from, to, slice, depth + 1)))
    }
    if slice.content.size == 0 { return try close(node, twoWay(from, to, depth)) }
    if slice.openStart == 0 && slice.openEnd == 0 && from.depth == depth && to.depth == depth {
      return try close(
        node,
        node.content.cut(0, from.parentOffset).append(slice.content).append(node.content.cut(to.parentOffset)))
    }
    // Wrap the slice in the parents of the destination, so both sides have equal depth.
    let extra = from.depth - slice.openStart
    var wrapped = from.node(extra).copy(slice.content)
    for depth in stride(from: extra - 1, through: 0, by: -1) {
      wrapped = from.node(depth).copy(Fragment(wrapped))
    }
    return try close(
      node,
      threeWay(
        from, wrapped.resolve(slice.openStart + extra),
        wrapped.resolve(wrapped.content.size - slice.openEnd - extra), to, depth))
  }

  private static func checkJoin(_ main: Node, _ sub: Node) throws {
    guard sub.type.compatibleContent(main.type) else {
      throw DocumentError.invalidReplacement("Cannot join \(sub.type.name) onto \(main.type.name)")
    }
  }
  private static func joinable(_ before: ResolvedPos, _ after: ResolvedPos, _ depth: Int) throws -> Node {
    let node = before.node(depth)
    try checkJoin(node, after.node(depth))
    return node
  }
  private static func close(_ node: Node, _ content: Fragment) throws -> Node {
    guard node.type.validContent(content) else {
      throw DocumentError.invalidReplacement("Invalid content for node \(node.type.name)")
    }
    return node.copy(content)
  }
  private static func addRange(
    _ start: ResolvedPos?, _ end: ResolvedPos?, _ depth: Int, _ target: inout [Node]
  ) {
    let node = (end ?? start)!.node(depth)
    var startIndex = 0
    let endIndex = end?.index(depth) ?? node.childCount
    if let start {
      startIndex = start.index(depth)
      if start.depth > depth {
        startIndex += 1
      } else if start.textOffset > 0 {
        Fragment.add(start.nodeAfter!, to: &target)
        startIndex += 1
      }
    }
    if startIndex < endIndex {
      for index in startIndex..<endIndex { Fragment.add(node.child(index), to: &target) }
    }
    if let end, end.depth == depth, end.textOffset > 0 { Fragment.add(end.nodeBefore!, to: &target) }
  }
  private static func threeWay(
    _ from: ResolvedPos, _ start: ResolvedPos, _ end: ResolvedPos, _ to: ResolvedPos, _ depth: Int
  ) throws -> Fragment {
    let openStart = from.depth > depth ? try joinable(from, start, depth + 1) : nil
    let openEnd = to.depth > depth ? try joinable(end, to, depth + 1) : nil
    var content: [Node] = []
    addRange(nil, from, depth, &content)
    if let openStart, let openEnd, start.index(depth) == end.index(depth) {
      try checkJoin(openStart, openEnd)
      Fragment.add(try close(openStart, threeWay(from, start, end, to, depth + 1)), to: &content)
    } else {
      if let openStart { Fragment.add(try close(openStart, twoWay(from, start, depth + 1)), to: &content) }
      addRange(start, end, depth, &content)
      if let openEnd { Fragment.add(try close(openEnd, twoWay(end, to, depth + 1)), to: &content) }
    }
    addRange(to, nil, depth, &content)
    return Fragment(joined: content)
  }
  private static func twoWay(_ from: ResolvedPos, _ to: ResolvedPos, _ depth: Int) throws -> Fragment {
    var content: [Node] = []
    addRange(nil, from, depth, &content)
    if from.depth > depth {
      Fragment.add(try close(joinable(from, to, depth + 1), twoWay(from, to, depth + 1)), to: &content)
    }
    addRange(to, nil, depth, &content)
    return Fragment(joined: content)
  }
}
