import Foundation

/// Editing commands shared by keys, menus and the toolbar.
///
/// Each returns whether it applied. A command that does not apply normally leaves the
/// transaction alone; the few that change it first match the TipTap editor, where a later
/// command then finishes the job.
extension Transaction {
  private func type(_ name: String) -> NodeType { schema.nodes[name]! }

  // MARK: Queries

  func isActive(_ type: NodeType, _ attrs: Attrs = [:]) -> Bool {
    let from = selection.from, to = selection.to
    var found = false
    var covered = 0
    doc.nodesBetween(from, to) { node, pos, _, _ in
      if node.type === type, attrs.allSatisfy({ node.attrs[$0.key] == $0.value }) {
        found = true
        covered += min(to, pos + node.nodeSize) - max(from, pos)
      }
      return true
    }
    return from == to ? found : covered >= to - from
  }
  public func isActive(_ name: String, _ attrs: Attrs = [:]) -> Bool { isActive(type(name), attrs) }

  public func isMarkActive(_ name: String) -> Bool {
    let type = schema.marks[name]!
    let from = selection.from, to = selection.to
    if from == to {
      return (storedMarks ?? selection.start.marks()).contains { $0.type === type }
    }
    var total = 0, matched = 0, excluded = 0
    for range in selection.ranges {
      doc.nodesBetween(range.lowerBound, range.upperBound) { node, pos, _, _ in
        if node.inlineContent && !node.type.allowsMark(type) { return false }
        guard node.isText || !node.marks.isEmpty else { return true }
        let size = min(range.upperBound, pos + node.nodeSize) - max(range.lowerBound, pos)
        total += size
        for mark in node.marks {
          if mark.type === type { matched += size } else if mark.type.excludes(type) { excluded += size }
        }
        return true
      }
    }
    return total > 0 && matched > 0 && matched + excluded >= total
  }

  // MARK: Marks

  public func toggleMark(_ name: String, _ attrs: Attrs = [:]) throws -> Bool {
    let type = schema.marks[name]!
    let selection = selection
    if isMarkActive(name) {
      if !selection.isEmpty {
        for range in selection.ranges { try removeMark(range.lowerBound, range.upperBound, type) }
      }
      ensureMarks((storedMarks ?? self.selection.headPos.marks()).filter { $0.type !== type })
      return true
    }
    guard !selection.isEmpty else {
      if let cursor = selection.cursor, cursor.parent.type.allowsMark(type) {
        ensureMarks(type.create(attrs).addToSet(storedMarks ?? cursor.marks()))
        return true
      }
      return false
    }
    for range in selection.ranges { try addMark(range.lowerBound, range.upperBound, type.create(attrs)) }
    return docChanged
  }

  // MARK: Blocks

  /// `attrs` leaves out defaults. Across several blocks that keeps matching blocks applicable,
  /// so setting a mixed selection never unwraps its lists.
  func canSetBlock(_ type: NodeType, _ attrs: Attrs) -> Bool {
    var applicable = false
    for range in selection.ranges {
      doc.nodesBetween(range.lowerBound, range.upperBound) { node, pos, _, _ in
        if applicable { return false }
        if !node.isTextblock || node.hasMarkup(type, attrs, node.marks) { return true }
        applicable = node.type === type || self.doc.canChangeType(pos, type)
        return true
      }
    }
    return applicable
  }
  public func setBlock(_ name: String, _ attrs: Attrs = [:]) throws -> Bool {
    let type = type(name)
    var attrs = attrs
    if selection.anchorPos.sameParent(selection.headPos) {
      let current = selection.anchorPos.parent
      attrs = (current.type === type ? current.attrs : type.ownAttributes(current.attrs))
        .merging(attrs) { $1 }
    }
    if !canSetBlock(type, attrs) { try clearNodes() }
    guard canSetBlock(type, attrs) else { return false }
    let first = steps.count
    for range in selection.ranges {
      let mapping = mapping.slice(first)
      try setBlockType(mapping.map(range.lowerBound), mapping.map(range.upperBound), type, attrs)
    }
    return true
  }
  public func toggleHeading(_ level: Int) throws -> Bool {
    try isActive("heading", ["level": .int(level)])
      ? setBlock("paragraph") : setBlock("heading", ["level": .int(level)])
  }
  public func toggleQuote() throws -> Bool {
    if isActive("blockquote") { return try liftSelection() }
    guard let range = selection.start.blockRange(selection.end),
      let wrapping = range.findWrapping(type("blockquote"))
    else { return false }
    try wrap(range, wrapping)
    return true
  }
  func liftSelection() throws -> Bool {
    guard let range = selection.start.blockRange(selection.end), let target = range.liftTarget else {
      return false
    }
    try lift(range, target)
    return true
  }

  /// Turns every selected block into a plain, unnested paragraph.
  func clearNodes() throws {
    let first = steps.count
    var nodes: [(Node, Int)] = []
    for range in selection.ranges {
      doc.nodesBetween(range.lowerBound, range.upperBound) { node, pos, _, _ in
        if !node.isText { nodes.append((node, pos)) }
        return true
      }
    }
    for (node, pos) in nodes {
      let mapping = mapping.slice(first)
      let from = doc.resolve(mapping.map(pos)), to = doc.resolve(mapping.map(pos + node.nodeSize))
      guard let range = from.blockRange(to) else { continue }
      let target = range.liftTarget
      if node.type.isTextblock {
        try setNodeMarkup(range.start, from.parent.contentMatchAt(from.index()).defaultType, nil)
      }
      if let target { try lift(range, target) }
    }
  }

  // MARK: Line breaks

  func newlineInCode() throws -> Bool {
    guard selection.headPos.parent.type.code, selection.headPos.sameParent(selection.anchorPos) else {
      return false
    }
    try insertText("\n")
    return true
  }
  public func insertHardBreak() throws -> Bool {
    if try newlineInCode() { return true }
    guard !selection.start.parent.type.isolating else { return false }
    let marks = marksToKeep()
    let count = steps.count
    try replaceWith(selection.from, selection.to, Fragment(type("hardBreak").create()))
    selectInsertionEnd(max(count, steps.count - 1), -1)
    if let marks { ensureMarks(marks) }
    return true
  }
  /// Formatting that carries over to the next line. Links do not.
  private func marksToKeep() -> [Mark]? {
    (storedMarks ?? (selection.end.parentOffset > 0 ? selection.start.marks() : nil))?
      .filter { $0.type.name != "link" }
  }

  func createParagraphNear() throws -> Bool {
    let from = selection.start, to = selection.end
    if selection.kind == .all || from.parent.inlineContent || to.parent.inlineContent { return false }
    guard let type = to.parent.contentMatchAt(to.indexAfter()).defaultTextblock else { return false }
    let side = from.parentOffset == 0 && to.index() < to.parent.childCount ? from.pos : to.pos
    try insert(side, type.createAndFill()!)
    setSelection(.text(doc, side + 1))
    return true
  }
  func liftEmptyBlock() throws -> Bool {
    guard let cursor = selection.cursor, cursor.parent.content.size == 0 else { return false }
    if cursor.depth > 1 && cursor.after() != cursor.end(cursor.depth - 1) {
      let before = cursor.before()
      if doc.canSplit(before) {
        try split(before)
        return true
      }
    }
    guard let range = cursor.blockRange(), let target = range.liftTarget else { return false }
    try lift(range, target)
    return true
  }
  func splitBlock() throws -> Bool {
    let from = selection.start, to = selection.end
    if let node = selection.node, node.isBlock {
      guard from.parentOffset > 0, doc.canSplit(from.pos) else { return false }
      try split(from.pos)
      return true
    }
    guard from.parent.isBlock, from.depth > 0 else { return false }
    let atEnd = to.parentOffset == to.parent.content.size
    let fallback = from.node(from.depth - 1).contentMatchAt(from.indexAfter(from.depth - 1)).defaultTextblock
    let next = fallback.map { [($0, $0.ownAttributes(from.parent.attrs) as Attrs?)] as [(type: NodeType, attrs: Attrs?)?] }
    var types = atEnd ? next ?? [] : []
    var can = doc.canSplit(from.pos, 1, types)
    if types.isEmpty && !can, let fallback, doc.canSplit(from.pos, 1, [(fallback, nil)]) {
      can = true
      types = next ?? []
    }
    let marks = marksToKeep()
    if can {
      let count = steps.count
      if selection.kind == .text && !selection.isEmpty { try deleteSelection() }
      // Deleting across blocks can leave a different block here, so the split is checked again.
      let pos = mapping.slice(count).map(from.pos)
      if !doc.canSplit(pos, 1, types) {
        types = []
        guard doc.canSplit(pos) else { return true }
      }
      try split(pos, 1, types)
      if let fallback, !atEnd, from.parentOffset == 0, from.parent.type !== fallback {
        let first = doc.resolve(mapping.slice(count).map(from.before()))
        // Deleting across blocks can leave a list here, which cannot become a paragraph.
        if let node = first.nodeAfter, fallback.validContent(node.content),
          from.node(from.depth - 1).canReplaceWith(first.index(), first.index() + 1, fallback)
        {
          try setNodeMarkup(first.pos, fallback, nil)
        }
      }
    }
    if let marks { ensureMarks(marks) }
    return can
  }

  // MARK: Joining and deleting

  private func cutBefore(_ position: ResolvedPos) -> ResolvedPos? {
    if position.parent.type.isolating { return nil }
    for depth in stride(from: position.depth - 1, through: 0, by: -1) {
      if position.index(depth) > 0 { return doc.resolve(position.before(depth + 1)) }
      if position.node(depth).type.isolating { break }
    }
    return nil
  }
  private func cutAfter(_ position: ResolvedPos) -> ResolvedPos? {
    if position.parent.type.isolating { return nil }
    for depth in stride(from: position.depth - 1, through: 0, by: -1) {
      if position.index(depth) + 1 < position.node(depth).childCount {
        return doc.resolve(position.after(depth + 1))
      }
      if position.node(depth).type.isolating { break }
    }
    return nil
  }
  private static func textblock(_ node: Node, atEnd: Bool, only: Bool = false) -> Bool {
    var current: Node? = node
    while let node = current {
      if node.isTextblock { return true }
      if only && node.childCount != 1 { return false }
      current = atEnd ? node.lastChild : node.firstChild
    }
    return false
  }

  func deleteSelectionIfAny() throws -> Bool {
    if selection.isEmpty { return false }
    try deleteRange(selection.from, selection.to)
    if !selection.isEmpty { setSelection(.near(selection.start)) }
    return true
  }

  func joinBackward() throws -> Bool {
    guard let cursor = selection.cursor, cursor.parentOffset == 0 else { return false }
    guard let cut = cutBefore(cursor) else {
      guard let range = cursor.blockRange(), let target = range.liftTarget else { return false }
      try lift(range, target)
      return true
    }
    let before = cut.nodeBefore!
    if try deleteBarrier(cut, -1) { return true }
    if cursor.parent.content.size == 0 && (Self.textblock(before, atEnd: true) || before.isSelectable) {
      for depth in stride(from: cursor.depth, to: 0, by: -1) {
        let from = cursor.before(depth), to = cursor.after(depth)
        if try deleteShrinking(from, to) {
          if Self.textblock(before, atEnd: true) {
            let pos = mapping.maps.last!.map(cut.pos, -1)
            if let found = Selection.find(doc.resolve(pos), -1) { setSelection(found) }
          } else {
            setSelection(.node(doc, cut.pos - before.nodeSize))
          }
          return true
        }
        if depth == 1 || cursor.node(depth - 1).childCount > 1 { break }
      }
    }
    if before.isAtom && cut.depth == cursor.depth - 1 {
      try delete(cut.pos - before.nodeSize, cut.pos)
      return true
    }
    return false
  }
  func joinForward() throws -> Bool {
    guard let cursor = selection.cursor, cursor.parentOffset == cursor.parent.content.size,
      let cut = cutAfter(cursor)
    else { return false }
    let after = cut.nodeAfter!
    if try deleteBarrier(cut, 1) { return true }
    if cursor.parent.content.size == 0 && (Self.textblock(after, atEnd: false) || after.isSelectable) {
      if try deleteShrinking(cursor.before(), cursor.after()) {
        let pos = mapping.maps.last!.map(cut.pos)
        if Self.textblock(after, atEnd: false) {
          if let found = Selection.find(doc.resolve(pos), 1) { setSelection(found) }
        } else {
          setSelection(.node(doc, pos))
        }
        return true
      }
    }
    if after.isAtom && cut.depth == cursor.depth - 1 {
      try delete(cut.pos, cut.pos + after.nodeSize)
      return true
    }
    return false
  }
  private func deleteShrinking(_ from: Int, _ to: Int) throws -> Bool {
    guard let step = Fitter.step(doc, from, to, .empty) else { return false }
    let size: (Int, Int) =
      switch step {
      case .replace(let from, let to, let slice, _): (slice.size, to - from)
      case .replaceAround(let from, let to, _, _, let slice, _, _): (slice.size, to - from)
      default: (0, 0)
      }
    guard size.0 < size.1 else { return false }
    try self.step(step)
    return true
  }

  private func deleteBarrier(_ cut: ResolvedPos, _ direction: Int) throws -> Bool {
    let before = cut.nodeBefore!, after = cut.nodeAfter!
    let isolated = before.type.isolating || after.type.isolating
    if try !isolated && joinOrClear(cut) { return true }

    let canDeleteAfter = !isolated && cut.parent.canReplace(cut.index(), cut.index() + 1)
    if canDeleteAfter {
      let match = before.contentMatchAt(before.childCount)
      if let wrapping = match.findWrapping(after.type),
        match.matchType(wrapping.first ?? after.type)?.validEnd == true
      {
        let end = cut.pos + after.nodeSize
        let wrap = wrapping.reversed().reduce(Fragment.empty) { Fragment($1.create(nil, $0)) }
        try step(
          .replaceAround(
            from: cut.pos - 1, to: end, gapFrom: cut.pos, gapTo: end,
            slice: Slice(Fragment(before.copy(wrap)), 1, 0), insert: wrapping.count, structure: true))
        let joinAt = doc.resolve(end + 2 * wrapping.count)
        if joinAt.nodeAfter?.type === before.type && doc.canJoin(joinAt.pos) { try join(joinAt.pos) }
        return true
      }
    }

    let following = after.type.isolating || (direction > 0 && isolated) ? nil : Selection.find(cut, 1)
    if let following, let range = following.start.blockRange(following.end), let target = range.liftTarget,
      target >= cut.depth
    {
      try lift(range, target)
      return true
    }

    if canDeleteAfter && Self.textblock(after, atEnd: false, only: true) && Self.textblock(before, atEnd: true) {
      var at = before
      var wrap = [before]
      while !at.isTextblock {
        at = at.lastChild!
        wrap.append(at)
      }
      var afterText = after, afterDepth = 1
      while !afterText.isTextblock {
        afterText = afterText.firstChild!
        afterDepth += 1
      }
      if at.canReplace(at.childCount, at.childCount, afterText.content) {
        let end = wrap.reversed().reduce(Fragment.empty) { Fragment($1.copy($0)) }
        try step(
          .replaceAround(
            from: cut.pos - wrap.count, to: cut.pos + after.nodeSize, gapFrom: cut.pos + afterDepth,
            gapTo: cut.pos + after.nodeSize - afterDepth, slice: Slice(end, wrap.count, 0), insert: 0,
            structure: true))
        return true
      }
    }
    return false
  }
  private func joinOrClear(_ cut: ResolvedPos) throws -> Bool {
    guard let before = cut.nodeBefore, let after = cut.nodeAfter,
      before.type.compatibleContent(after.type)
    else { return false }
    let index = cut.index()
    if before.content.size == 0 && cut.parent.canReplace(index - 1, index) {
      try delete(cut.pos - before.nodeSize, cut.pos)
      return true
    }
    guard cut.parent.canReplace(index, index + 1), after.isTextblock || doc.canJoin(cut.pos) else {
      return false
    }
    try join(cut.pos)
    return true
  }

  func selectNode(_ direction: Int) -> Bool {
    guard selection.isEmpty else { return false }
    let head = selection.headPos
    var cut: ResolvedPos? = head
    if head.parent.isTextblock {
      guard direction < 0 ? head.parentOffset == 0 : head.parentOffset == head.parent.content.size else {
        return false
      }
      cut = direction < 0 ? cutBefore(head) : cutAfter(head)
    }
    guard let cut, let node = direction < 0 ? cut.nodeBefore : cut.nodeAfter, node.isSelectable else {
      return false
    }
    setSelection(.node(doc, direction < 0 ? cut.pos - node.nodeSize : cut.pos))
    return true
  }
  /// Removes the empty block that holds the caret.
  func deleteCurrentNode() throws -> Bool {
    let position = selection.anchorPos
    guard position.parent.content.size == 0, position.depth > 0 else { return false }
    try delete(position.before(), position.after())
    return true
  }
}
