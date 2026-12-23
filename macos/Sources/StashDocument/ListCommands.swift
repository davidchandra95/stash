import Foundation

public enum ListKind: String, CaseIterable { case bullet, number, task }

extension Node {
  var isList: Bool { type.name == "mixedList" }
  var isListItem: Bool { type.name == "mixedListItem" }
  public var listKind: ListKind? { attrs["kind"]?.string.flatMap(ListKind.init) }
  public var listStart: Int { attrs["start"]?.int ?? 1 }

  func numberedItems(_ end: Int? = nil) -> Int {
    content.children.prefix(end ?? childCount).count { $0.listKind == .number }
  }
  /// Nothing but spaces and line breaks.
  var looksEmpty: Bool {
    content.children.allSatisfy { child in
      child.type.name == "hardBreak"
        || child.text?.unicodeScalars.allSatisfy {
          $0.properties.isWhitespace || $0 == "\u{200B}" || $0 == "\u{FEFF}"
        } == true
    }
  }
}

/// Bullets, numbers and tasks share one list, so a single list can mix them.
extension Transaction {
  private var listType: NodeType { schema.nodes["mixedList"]! }
  private var itemType: NodeType { schema.nodes["mixedListItem"]! }
  private static let plain: Attrs = ["checked": .bool(false), "doing": .bool(false)]

  private func targets() -> (items: [Int], blocks: [Int]) {
    var items: [Int] = [], blocks: [Int] = []
    doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ in
      guard node.isTextblock else { return true }
      let position = self.doc.resolve(pos + 1)
      if let depth = (1...position.depth).last(where: { position.node($0).isListItem }) {
        let item = position.before(depth)
        if !items.contains(item) { items.append(item) }
      } else if node.type.name == "paragraph" || node.type.name == "heading" {
        blocks.append(pos)
      }
      return false
    }
    return (items, blocks)
  }

  public func setListKind(_ kind: ListKind, start: Int? = nil) throws -> Bool {
    let (items, blocks) = targets()
    if items.isEmpty && blocks.isEmpty { return false }
    let first = steps.count
    let original = selection
    let mapped = { (pos: Int) in self.mapping.slice(first).map(pos) }
    for (index, pos) in items.enumerated() {
      if kind == .number, let start { try seedNumber(mapped(pos), start + index) }
      let item = doc.nodeAt(mapped(pos))!
      if item.listKind != kind {
        try setNodeMarkup(mapped(pos), nil, item.attrs.merging(Self.kind(kind)) { $1 })
      }
    }
    for pos in blocks.reversed() {
      let current = mapped(pos), block = doc.nodeAt(current)!
      setSelection(.text(doc, current + 1, current + block.nodeSize - 1))
      if block.type.name == "heading" { _ = try setBlock("paragraph") }
      guard try wrapInList(["start": .int(start ?? 1)]) else { return false }
      var wrapped: [(Int, Node)] = []
      doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ in
        if node.isListItem { wrapped.append((pos, node)) }
        return true
      }
      for (pos, node) in wrapped {
        try setNodeMarkup(pos, nil, node.attrs.merging(Self.kind(kind)) { $1 })
      }
      try joinCompatibleLists()
    }
    if let anchor = original.anchorCell, let head = original.headCell {
      setSelection(.exactCells(doc, mapped(anchor), mapped(head)))
    } else {
      setSelection(original.map(doc, mapping.slice(first)))
    }
    return true
  }
  private static func kind(_ kind: ListKind) -> Attrs {
    plain.merging(["kind": .string(kind.rawValue)]) { $1 }
  }

  public func toggleListKind(_ kind: ListKind) throws -> Bool {
    let (items, blocks) = targets()
    if kind == .number && items.isEmpty && !blocks.isEmpty
      && blocks.allSatisfy({ doc.nodeAt($0)?.type.name == "heading" && doc.resolve($0).depth == 0 })
    {
      return try toggleHeadingNumbers(blocks)
    }
    if items.isEmpty || !blocks.isEmpty || items.contains(where: { doc.nodeAt($0)!.listKind != kind }) {
      return try setListKind(kind)
    }
    let first = steps.count
    for pos in items.sorted(by: >) { try unwrapItem(mapping.slice(first).map(pos)) }
    return true
  }
  private func toggleHeadingNumbers(_ headings: [Int]) throws -> Bool {
    let all = headings.allSatisfy { doc.nodeAt($0)?.attrs["numbered"]?.bool == true }
    for pos in headings {
      let node = doc.nodeAt(pos)!
      try setNodeMarkup(
        pos, nil,
        node.attrs.merging(all ? ["numbered": .bool(false), "numberStart": .null] : ["numbered": .bool(true)]) {
          $1
        })
    }
    return true
  }

  /// Gives one item a typed number and keeps the numbers its neighbors showed before.
  private func seedNumber(_ pos: Int, _ start: Int) throws {
    let position = doc.resolve(pos), list = position.parent, index = position.index()
    let item = doc.nodeAt(pos)!
    if item.listKind == .number && list.listStart + list.numberedItems(index) == start { return }
    if index < list.childCount - 1 {
      try split(
        pos + item.nodeSize, 1,
        [(list.type, list.attrs.merging(["start": .int(list.listStart + list.numberedItems(index + 1))]) { $1 })])
    }
    let attrs = list.attrs.merging(["start": .int(start)]) { $1 }
    if index > 0 {
      try split(pos, 1, [(list.type, attrs)])
    } else {
      try setNodeMarkup(position.before(), nil, attrs)
    }
  }

  private func joinCompatibleLists() throws {
    let from = selection.start
    guard let depth = (0..<from.depth).map({ $0 + 1 }).last(where: { from.node($0).isList }) else { return }
    func compatible(_ left: Node, _ right: Node) -> Bool {
      left.type === right.type
        && (right.numberedItems() == 0 || right.listStart == left.listStart + left.numberedItems())
    }
    var pos = from.before(depth)
    if let before = doc.resolve(pos).nodeBefore, compatible(before, doc.nodeAt(pos)!), doc.canJoin(pos) {
      try join(pos)
      pos -= before.nodeSize
    }
    let list = doc.nodeAt(pos)!, end = pos + list.nodeSize
    if let after = doc.nodeAt(end), compatible(list, after), doc.canJoin(end) { try join(end) }
  }

  /// Takes one item out of its list and keeps its contents in place.
  func unwrapItem(_ pos: Int) throws {
    let position = doc.resolve(pos), list = position.parent, index = position.index()
    let item = doc.nodeAt(pos)!
    let atStart = index == 0, atEnd = index == list.childCount - 1
    let after = list.type.create(
      list.attrs.merging(["start": .int(list.listStart + list.numberedItems(index + 1))]) { $1 })
    let slice = (atStart ? Fragment.empty : Fragment(list.copy(.empty)))
      .append(atEnd ? .empty : Fragment(after))
    try step(
      .replaceAround(
        from: pos - (atStart ? 1 : 0), to: pos + item.nodeSize + (atEnd ? 1 : 0), gapFrom: pos + 1,
        gapTo: pos + item.nodeSize - 1, slice: Slice(slice, atStart ? 0 : 1, atEnd ? 0 : 1),
        insert: atStart ? 0 : 1))
  }

  func wrapInList(_ attrs: Attrs) throws -> Bool {
    guard var range = selection.start.blockRange(selection.end) else { return false }
    var outer = range, joinBefore = false
    if range.depth >= 2 && range.from.node(range.depth - 1).type.compatibleContent(listType)
      && range.startIndex == 0
    {
      if range.from.index(range.depth - 1) == 0 { return false }
      let insert = doc.resolve(range.start - 2)
      outer = NodeRange(insert, insert, range.depth)
      if range.endIndex < range.parent.childCount {
        range = NodeRange(range.from, doc.resolve(range.to.end(range.depth)), range.depth)
      }
      joinBefore = true
    }
    guard let wrappers = outer.findWrapping(listType, attrs, inner: range) else { return false }
    let content = wrappers.reversed().reduce(Fragment.empty) { Fragment($1.type.create($1.attrs, $0)) }
    let offset = joinBefore ? 2 : 0
    try step(
      .replaceAround(
        from: range.start - offset, to: range.end, gapFrom: range.start, gapTo: range.end,
        slice: Slice(content, 0, 0), insert: wrappers.count, structure: true))
    let found = (wrappers.lastIndex { $0.type === listType } ?? -1) + 1
    let splitDepth = wrappers.count - found
    var splitPos = range.start + wrappers.count - offset
    for index in range.startIndex..<range.endIndex {
      if index > range.startIndex && doc.canSplit(splitPos, splitDepth) {
        try split(splitPos, splitDepth)
        splitPos += 2 * splitDepth
      }
      splitPos += range.parent.child(index).nodeSize
    }
    return true
  }

  // MARK: Keys

  func splitListItem() throws -> Bool {
    let from = selection.start, to = selection.end
    if selection.node?.isBlock == true || from.depth < 2 || !from.sameParent(to) { return false }
    let item = from.node(from.depth - 1), depth = from.depth
    guard item.isListItem else { return false }
    let paragraph = item.contentMatchAt(0).defaultType!

    if from.parent.content.size == 0 && item.childCount == from.indexAfter(depth - 1) {
      guard depth != 2, depth >= 3, from.node(depth - 3).isListItem,
        from.index(depth - 2) == from.node(depth - 2).childCount - 1
      else { return false }
      let depthBefore = from.index(depth - 1) > 0 ? 1 : from.index(depth - 2) > 0 ? 2 : 3
      var wrap = Fragment.empty
      for level in stride(from: depth - depthBefore, through: depth - 3, by: -1) {
        wrap = Fragment(from.node(level).copy(wrap))
      }
      let depthAfter =
        from.indexAfter(depth - 1) < from.node(depth - 2).childCount
        ? 1 : from.indexAfter(depth - 2) < from.node(depth - 3).childCount ? 2 : 3
      let next = paragraph.createAndFill(paragraph.ownAttributes(from.parent.attrs))!
      wrap = wrap.append(Fragment(itemType.createAndFill(nil, Fragment(next))!))
      let start = from.before(depth - (depthBefore - 1))
      try replace(start, from.after(depth - depthAfter), Slice(wrap, 4 - depthBefore, 0))
      var caret: Int?
      doc.nodesBetween(start, doc.content.size) { node, pos, _, _ in
        if caret != nil { return false }
        if node.isTextblock && node.content.size == 0 { caret = pos + 1 }
        return true
      }
      if let caret { setSelection(.near(doc.resolve(caret))) }
      return true
    }

    let atEnd = to.pos == from.end()
    let itemAttrs = item.attrs.merging(Self.plain) { $1 }
    var types: [(type: NodeType, attrs: Attrs?)?] = [(itemType, itemAttrs)]
    if atEnd { types.append((paragraph, paragraph.ownAttributes(from.parent.attrs))) }
    let marks = storedMarks ?? (to.parentOffset > 0 ? from.marks() : nil)
    try delete(from.pos, to.pos)
    guard doc.canSplit(from.pos, 2) else { return false }
    try split(from.pos, 2, types)
    if let marks { ensureMarks(marks.filter { $0.type.name != "link" }) }
    return true
  }

  public func sinkListItem() throws -> Bool {
    guard
      let range = selection.start.blockRange(selection.end, where: { $0.firstChild?.isListItem == true }),
      range.startIndex > 0
    else { return false }
    let parent = range.parent, before = parent.child(range.startIndex - 1)
    guard before.isListItem else { return false }
    let nested = before.lastChild?.type === parent.type
    let inner = nested ? Fragment(itemType.create()) : .empty
    let slice = Slice(
      Fragment(itemType.create(nil, Fragment(parent.type.create(nil, inner)))), nested ? 3 : 1, 0)
    try step(
      .replaceAround(
        from: range.start - (nested ? 3 : 1), to: range.end, gapFrom: range.start, gapTo: range.end,
        slice: slice, insert: 1, structure: true))
    return true
  }

  public func liftListItem() throws -> Bool {
    guard
      let range = selection.start.blockRange(selection.end, where: { $0.firstChild?.isListItem == true })
    else { return false }
    return try range.depth > 0 && range.from.node(range.depth - 1).isListItem
      ? liftToOuterList(range) : liftOutOfList(range)
  }
  private func liftToOuterList(_ range: NodeRange) throws -> Bool {
    var range = range
    let first = steps.count
    let end = range.end, endOfList = range.to.end(range.depth)
    if end < endOfList {
      // Items after the lifted ones become children of the last lifted item.
      try step(
        .replaceAround(
          from: end - 1, to: endOfList, gapFrom: end, gapTo: endOfList,
          slice: Slice(Fragment(itemType.create(nil, Fragment(range.parent.copy(.empty)))), 1, 0), insert: 1,
          structure: true))
      range = NodeRange(doc.resolve(range.from.pos), doc.resolve(endOfList), range.depth)
    }
    guard let target = range.liftTarget else { return false }
    try lift(range, target)
    let after = doc.resolve(mapping.slice(first).map(end, -1) - 1)
    if doc.canJoin(after.pos) && after.nodeBefore?.type === after.nodeAfter?.type { try join(after.pos) }
    return true
  }
  private func liftOutOfList(_ range: NodeRange) throws -> Bool {
    let list = range.parent, first = steps.count
    var pos = range.end
    for index in stride(from: range.endIndex - 1, to: range.startIndex, by: -1) {
      pos -= list.child(index).nodeSize
      try delete(pos - 1, pos + 1)
    }
    let start = doc.resolve(range.start), item = start.nodeAfter!
    guard mapping.slice(first).map(range.end) == range.start + item.nodeSize else { return false }
    let atStart = range.startIndex == 0, atEnd = range.endIndex == list.childCount
    let parent = start.node(start.depth - 1), index = start.index(start.depth - 1)
    guard
      parent.canReplace(
        index + (atStart ? 0 : 1), index + 1, item.content.append(atEnd ? .empty : Fragment(list)))
    else { return false }
    let from = start.pos, to = from + item.nodeSize
    let slice = (atStart ? Fragment.empty : Fragment(list.copy(.empty)))
      .append(atEnd ? .empty : Fragment(list.copy(.empty)))
    try step(
      .replaceAround(
        from: from - (atStart ? 1 : 0), to: to + (atEnd ? 1 : 0), gapFrom: from + 1, gapTo: to - 1,
        slice: Slice(slice, atStart ? 0 : 1, atEnd ? 0 : 1), insert: atStart ? 0 : 1))
    return true
  }

  func updateItem(_ attrs: Attrs) throws {
    var last: (Int, Node)?
    doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ in
      if node.isListItem { last = (pos, node) }
      return true
    }
    if let (pos, node) = last { try setNodeMarkup(pos, nil, node.attrs.merging(attrs) { $1 }) }
  }

  func enterInList() throws -> Bool {
    let from = selection.start, depth = from.depth
    guard selection.node?.isBlock != true, depth >= 2, from.sameParent(selection.end),
      from.node(depth - 1).isListItem
    else { return false }
    if !selection.isEmpty || !from.parent.looksEmpty { return try splitListItem() }

    let item = from.node(depth - 1)
    let atLastChild = item.childCount == from.indexAfter(depth - 1)
    let nested = depth > 2 && from.node(depth - 3).isListItem
    let parentKind = nested ? Self.kind(from.node(depth - 3).listKind ?? .bullet) : [:]
    func clear() throws {
      if from.parent.content.size > 0 { try delete(from.start(), from.end()) }
    }
    if nested {
      if atLastChild && from.index(depth - 2) == from.node(depth - 2).childCount - 1 {
        try clear()
        let split = try splitListItem()
        try updateItem(parentKind)
        return split
      }
      if from.index(depth - 1) == 0 {
        try clear()
        let lifted = try liftListItem()
        try updateItem(parentKind)
        return lifted
      }
      try clear()
      return try liftEmptyBlock()
    }
    if atLastChild {
      try clear()
      return try liftEmptyBlock()
    }
    if from.index(depth - 1) == 0 {
      try clear()
      return try liftListItem()
    }
    return try splitListItem()
  }

  func backspaceInList() throws -> Bool {
    guard selection.isEmpty else { return false }
    let from = selection.start
    if !isActive(itemType) {
      guard doc.resolve(max(0, from.pos - 2)).parent.isList, from.depth > 0 else { return false }
      // Just after a list: move this block into the last item, then join it with the item's text.
      let list = doc.resolve(from.before() - 1)
      var last: Int?
      list.parent.descendants { node, pos, _, _ in
        if node.isListItem { last = pos }
        return true
      }
      guard let last else { return false }
      let target = doc.resolve(list.start() + last + 1).end()
      let moved = doc.slice(from.start() - 1, from.end() + 1)
      let first = steps.count
      try deleteRange(from.start() - 1, from.end() + 1)
      let pos = mapping.slice(first).map(target)
      try replaceWith(pos, pos, moved.content)
      setSelection(.text(doc, max(pos - 1, 0)))
      return try joinForward()
    }
    let depth = from.depth - 1
    guard from.parentOffset == 0, depth > 0, from.node(depth).isListItem, from.index(depth) == 0 else {
      return false
    }
    return try liftListItem()
  }

  func deleteInList() throws -> Bool {
    let from = selection.start
    guard isActive(itemType), let depth = (0..<from.depth).map({ $0 + 1 }).last(where: { from.node($0).isListItem }),
      selection.anchor + 1 == from.end(depth), selection.isEmpty || !from.sameParent(selection.end)
    else { return false }
    let probe = from.pos - (from.depth - depth) + 4
    let next = probe <= doc.content.size ? doc.resolve(probe) : nil
    // What follows the last item of a list in a table cell belongs to the next cell.
    if let next, next.cellAround != from.cellAround { return false }
    let nextDepth = next.flatMap { next in (0..<next.depth).map { $0 + 1 }.last { next.node($0).isListItem } }
    if let nextDepth, nextDepth > depth {
      setSelection(.near(doc.resolve(min(from.pos + 4, doc.content.size))))
      let lifted = try isActive(itemType) && liftSelection()
      return try joinBackward() && lifted
    }
    if let nextDepth, nextDepth < depth {
      let forward = try joinForward()
      return try joinBackward() && forward
    }
    guard let point = doc.joinPoint(from.pos, 1) else { return false }
    // The nearest thing to join can be the cell itself, when only a paragraph follows the list.
    if let cell = (0..<from.depth).map({ $0 + 1 }).last(where: { from.node($0).type.isolating }), point >= from.after(cell) {
      return false
    }
    let first = steps.count
    do {
      try join(point, 2)
      return true
    } catch is DocumentError {
      rewind(to: first)
      return false
    }
  }
}

extension EditorState {
  /// The kind of the innermost list item that holds the start of the selection.
  public var listKind: ListKind? {
    let start = selection.start
    return stride(from: start.depth, to: 0, by: -1).lazy.compactMap { start.node($0).listKind }.first
  }
}
