/// Finds a valid way to put a slice into a gap, opening, closing or wrapping blocks as needed.
///
/// `frontier` is the stack of blocks open at the left edge of the gap. Content moves from
/// `unplaced` to `placed` until the right edge can be joined again.
struct Fitter {
  private struct Fit {
    let sliceDepth: Int
    let frontierDepth: Int
    let parent: Node?
    var inject: Fragment?
    var wrap: [NodeType]?
  }
  private let from: ResolvedPos
  private let to: ResolvedPos
  private var unplaced: Slice
  private var frontier: [(type: NodeType, match: ContentMatch)] = []
  private var placed = Fragment.empty

  static func step(_ doc: Node, _ from: Int, _ to: Int, _ slice: Slice) -> Step? {
    if from == to && slice.size == 0 { return nil }
    let start = doc.resolve(from), end = doc.resolve(to)
    if fitsTrivially(start, end, slice) { return .replace(from: from, to: to, slice: slice) }
    var fitter = Fitter(start, end, slice)
    return fitter.fit()
  }
  static func fitsTrivially(_ from: ResolvedPos, _ to: ResolvedPos, _ slice: Slice) -> Bool {
    slice.openStart == 0 && slice.openEnd == 0 && from.start() == to.start()
      && from.parent.canReplace(from.index(), to.index(), slice.content)
  }

  private init(_ from: ResolvedPos, _ to: ResolvedPos, _ slice: Slice) {
    self.from = from
    self.to = to
    unplaced = slice
    for depth in 0...from.depth {
      let node = from.node(depth)
      frontier.append((node.type, node.contentMatchAt(from.indexAfter(depth))))
    }
    for depth in stride(from: from.depth, to: 0, by: -1) {
      placed = Fragment(from.node(depth).copy(placed))
    }
  }
  private var depth: Int { frontier.count - 1 }

  private mutating func fit() -> Step? {
    while unplaced.size > 0 {
      if let fit = findFit() { place(fit) } else if !openMore() { dropNode() }
    }
    // Inline content after the gap may have to move into the block before it.
    let moveInline = mustMoveInline()
    let placedSize = placed.size - depth - from.depth
    guard let end = close(moveInline.map { from.doc.resolve($0) } ?? to) else { return nil }
    var content = placed, openStart = from.depth, openEnd = end.depth
    while openStart > 0 && openEnd > 0 && content.childCount == 1 {
      content = content.first!.content
      openStart -= 1
      openEnd -= 1
    }
    let slice = Slice(content, openStart, openEnd)
    if let moveInline {
      return .replaceAround(
        from: from.pos, to: moveInline, gapFrom: to.pos, gapTo: to.end(), slice: slice, insert: placedSize)
    }
    return slice.size > 0 || from.pos != to.pos
      ? .replace(from: from.pos, to: end.pos, slice: slice) : nil
  }

  private func findFit() -> Fit? {
    var startDepth = unplaced.openStart
    var current = unplaced.content, openEnd = unplaced.openEnd
    for depth in 0..<startDepth {
      let node = current.first!
      if current.childCount > 1 { openEnd = 0 }
      if node.type.isolating && openEnd <= depth {
        startDepth = depth
        break
      }
      current = node.content
    }
    // Try to place content without wrapping it first.
    for pass in 1...2 {
      for sliceDepth in stride(from: pass == 1 ? startDepth : unplaced.openStart, through: 0, by: -1) {
        let parent = sliceDepth > 0 ? contentAt(unplaced.content, sliceDepth - 1).first : nil
        let first = (parent?.content ?? unplaced.content).first
        for frontierDepth in stride(from: depth, through: 0, by: -1) {
          let (type, match) = frontier[frontierDepth]
          if pass == 1 {
            if let first {
              if match.matchType(first.type) != nil {
                return Fit(sliceDepth: sliceDepth, frontierDepth: frontierDepth, parent: parent)
              }
              if let inject = match.fillBefore(Fragment(first)) {
                return Fit(sliceDepth: sliceDepth, frontierDepth: frontierDepth, parent: parent, inject: inject)
              }
            } else if let parent, type.compatibleContent(parent.type) {
              return Fit(sliceDepth: sliceDepth, frontierDepth: frontierDepth, parent: parent)
            }
          } else if let first, let wrap = match.findWrapping(first.type) {
            return Fit(sliceDepth: sliceDepth, frontierDepth: frontierDepth, parent: parent, wrap: wrap)
          }
          if let parent, match.matchType(parent.type) != nil { break }
        }
      }
    }
    return nil
  }

  private mutating func openMore() -> Bool {
    if maxOpen(unplaced.content, atEnd: false) <= unplaced.openStart { return false }
    let openEnd =
      unplaced.size > 1 && maxOpen(unplaced.content, atEnd: true) > unplaced.openEnd
      ? unplaced.openEnd + 1 : unplaced.openEnd
    unplaced = Slice(unplaced.content, unplaced.openStart + 1, openEnd)
    return true
  }
  private mutating func dropNode() {
    let content = unplaced.content, open = unplaced.openStart
    let inner = contentAt(content, open)
    if inner.childCount <= 1 && open > 0 {
      let openAtEnd = content.size - open <= open + inner.size
      unplaced = Slice(drop(content, open - 1, 1), open - 1, openAtEnd ? open - 1 : unplaced.openEnd)
    } else {
      unplaced = Slice(drop(content, open, 1), open, unplaced.openEnd)
    }
  }

  private mutating func place(_ fit: Fit) {
    while depth > fit.frontierDepth { closeFrontier() }
    for type in fit.wrap ?? [] { openFrontier(type) }
    let slice = unplaced, fragment = fit.parent?.content ?? slice.content
    let openStart = slice.openStart - fit.sliceDepth
    var taken = 0, added: [Node] = []
    var (type, match) = frontier[fit.frontierDepth]
    if let inject = fit.inject {
      added.append(contentsOf: inject.children)
      match = match.matchFragment(inject)!
    }
    // How many nodes stay open at the end. Negative means none.
    var openEndCount = fragment.size + fit.sliceDepth - (slice.content.size - slice.openEnd)
    while taken < fragment.childCount {
      let next = fragment.child(taken)
      guard let matches = match.matchType(next.type) else { break }
      taken += 1
      if taken > 1 || openStart == 0 || next.content.size > 0 {
        match = matches
        added.append(
          closeStart(
            next.mark(type.allowedMarks(next.marks)), taken == 1 ? openStart : 0,
            taken == fragment.childCount ? openEndCount : -1))
      }
    }
    let toEnd = taken == fragment.childCount
    if !toEnd { openEndCount = -1 }
    placed = add(placed, fit.frontierDepth, Fragment(added))
    frontier[fit.frontierDepth].match = match

    if toEnd && openEndCount < 0, let parent = fit.parent, parent.type === frontier[depth].type,
      frontier.count > 1
    {
      closeFrontier()
    }
    var current = fragment
    for _ in 0..<max(0, openEndCount) {
      let node = current.last!
      frontier.append((node.type, node.contentMatchAt(node.childCount)))
      current = node.content
    }
    if !toEnd {
      unplaced = Slice(drop(slice.content, fit.sliceDepth, taken), slice.openStart, slice.openEnd)
    } else if fit.sliceDepth == 0 {
      unplaced = .empty
    } else {
      unplaced = Slice(
        drop(slice.content, fit.sliceDepth - 1, 1), fit.sliceDepth - 1,
        openEndCount < 0 ? slice.openEnd : fit.sliceDepth - 1)
    }
  }

  private func mustMoveInline() -> Int? {
    guard to.parent.isTextblock else { return nil }
    let top = frontier[depth]
    guard top.type.isTextblock, contentAfterFits(to, to.depth, top.type, top.match, false) != nil else {
      return nil
    }
    if to.depth == depth, let level = findCloseLevel(to), level.depth == depth { return nil }
    var depth = to.depth
    var after = to.after(depth)
    while depth > 1 {
      depth -= 1
      if after != to.end(depth) { break }
      after += 1
    }
    return after
  }
  private func findCloseLevel(_ to: ResolvedPos) -> (depth: Int, fit: Fragment, move: ResolvedPos)? {
    scan: for index in stride(from: min(depth, to.depth), through: 0, by: -1) {
      let (type, match) = frontier[index]
      let dropInner = index < to.depth && to.end(index + 1) == to.pos + (to.depth - (index + 1))
      guard let fit = contentAfterFits(to, index, type, match, dropInner) else { continue }
      for outer in stride(from: index - 1, through: 0, by: -1) {
        let (type, match) = frontier[outer]
        guard let matches = contentAfterFits(to, outer, type, match, true), matches.childCount == 0 else {
          continue scan
        }
      }
      return (index, fit, dropInner ? to.doc.resolve(to.after(index + 1)) : to)
    }
    return nil
  }
  private mutating func close(_ to: ResolvedPos) -> ResolvedPos? {
    guard let close = findCloseLevel(to) else { return nil }
    while depth > close.depth { closeFrontier() }
    if close.fit.childCount > 0 { placed = add(placed, close.depth, close.fit) }
    let to = close.move
    if close.depth < to.depth {
      for depth in (close.depth + 1)...to.depth {
        let node = to.node(depth)
        let fill = node.type.contentMatch.fillBefore(node.content, toEnd: true, startIndex: to.index(depth))
        openFrontier(node.type, node.attrs, fill ?? .empty)
      }
    }
    return to
  }
  private mutating func openFrontier(_ type: NodeType, _ attrs: Attrs? = nil, _ content: Fragment = .empty) {
    // While closing, the destination's remaining siblings were already checked and may not match here.
    if let match = frontier[depth].match.matchType(type) { frontier[depth].match = match }
    placed = add(placed, depth, Fragment(type.create(attrs, content)))
    frontier.append((type, type.contentMatch))
  }
  private mutating func closeFrontier() {
    let open = frontier.removeLast()
    let fill = open.match.fillBefore(.empty, toEnd: true)!
    if fill.childCount > 0 { placed = add(placed, frontier.count, fill) }
  }

  private func drop(_ fragment: Fragment, _ depth: Int, _ count: Int) -> Fragment {
    if depth == 0 { return fragment.cutByIndex(count) }
    return fragment.replaceChild(0, fragment.first!.copy(drop(fragment.first!.content, depth - 1, count)))
  }
  private func add(_ fragment: Fragment, _ depth: Int, _ content: Fragment) -> Fragment {
    if depth == 0 { return fragment.append(content) }
    return fragment.replaceChild(
      fragment.childCount - 1, fragment.last!.copy(add(fragment.last!.content, depth - 1, content)))
  }
  private func contentAt(_ fragment: Fragment, _ depth: Int) -> Fragment {
    (0..<depth).reduce(fragment) { fragment, _ in fragment.first!.content }
  }
  private func maxOpen(_ fragment: Fragment, atEnd: Bool) -> Int {
    var count = 0
    var fragment = fragment
    while let child = atEnd ? fragment.last : fragment.first, !child.isAtom {
      count += 1
      fragment = child.content
    }
    return count
  }
  private func closeStart(_ node: Node, _ openStart: Int, _ openEnd: Int) -> Node {
    if openStart <= 0 { return node }
    var fragment = node.content
    if openStart > 1 {
      fragment = fragment.replaceChild(
        0, closeStart(fragment.first!, openStart - 1, fragment.childCount == 1 ? openEnd - 1 : 0))
    }
    fragment = node.type.contentMatch.fillBefore(fragment)!.append(fragment)
    if openEnd <= 0 {
      fragment = fragment.append(
        node.type.contentMatch.matchFragment(fragment)!.fillBefore(.empty, toEnd: true)!)
    }
    return node.copy(fragment)
  }
  private func contentAfterFits(
    _ to: ResolvedPos, _ depth: Int, _ type: NodeType, _ match: ContentMatch, _ open: Bool
  ) -> Fragment? {
    let node = to.node(depth), index = open ? to.indexAfter(depth) : to.index(depth)
    if index == node.childCount && !type.compatibleContent(node.type) { return nil }
    guard let fit = match.fillBefore(node.content, toEnd: true, startIndex: index),
      node.content.children[index...].allSatisfy({ type.allowsMarks($0.marks) })
    else { return nil }
    return fit
  }
}
