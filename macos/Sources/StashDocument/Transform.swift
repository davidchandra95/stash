import Foundation

/// Builds up a series of steps. A failed step throws and leaves the note unchanged.
public class Transform {
  public private(set) var doc: Node
  public private(set) var steps: [Step] = []
  /// The note before each step.
  private(set) var docs: [Node] = []
  private(set) var mapping = Mapping()

  init(_ doc: Node) { self.doc = doc }
  public var docChanged: Bool { !steps.isEmpty }
  var before: Node { docs.first ?? doc }

  func step(_ step: Step) throws {
    let next = try step.apply(doc)
    docs.append(doc)
    steps.append(step)
    mapping.maps.append(step.map)
    doc = next
  }
  /// Drops steps after a point, for commands that find out late that they do not apply.
  func rewind(to count: Int) {
    guard count < steps.count else { return }
    doc = docs[count]
    docs.removeSubrange(count...)
    steps.removeSubrange(count...)
    mapping.maps.removeSubrange(count...)
  }

  func replace(_ from: Int, _ to: Int, _ slice: Slice = .empty) throws {
    if let step = Fitter.step(doc, from, to, slice) { try self.step(step) }
  }
  func replaceWith(_ from: Int, _ to: Int, _ content: Fragment) throws {
    try replace(from, to, Slice(content, 0, 0))
  }
  func delete(_ from: Int, _ to: Int) throws { try replace(from, to) }
  func insert(_ pos: Int, _ node: Node) throws { try replaceWith(pos, pos, Fragment(node)) }

  // MARK: Structure

  func lift(_ range: NodeRange, _ target: Int) throws {
    let from = range.from, to = range.to
    let gapStart = from.before(range.depth + 1), gapEnd = to.after(range.depth + 1)
    var start = gapStart, end = gapEnd
    var before = Fragment.empty, openStart = 0
    var splitting = false
    for depth in stride(from: range.depth, to: target, by: -1) {
      if splitting || from.index(depth) > 0 {
        splitting = true
        before = Fragment(from.node(depth).copy(before))
        openStart += 1
      } else {
        start -= 1
      }
    }
    var after = Fragment.empty, openEnd = 0
    splitting = false
    for depth in stride(from: range.depth, to: target, by: -1) {
      if splitting || to.after(depth + 1) < to.end(depth) {
        splitting = true
        after = Fragment(to.node(depth).copy(after))
        openEnd += 1
      } else {
        end += 1
      }
    }
    try step(
      .replaceAround(
        from: start, to: end, gapFrom: gapStart, gapTo: gapEnd,
        slice: Slice(before.append(after), openStart, openEnd), insert: before.size - openStart,
        structure: true))
  }

  func wrap(_ range: NodeRange, _ wrappers: [(type: NodeType, attrs: Attrs?)]) throws {
    let content = wrappers.reversed().reduce(Fragment.empty) { Fragment($1.type.create($1.attrs, $0)) }
    let start = range.start, end = range.end
    try step(
      .replaceAround(
        from: start, to: end, gapFrom: start, gapTo: end, slice: Slice(content, 0, 0),
        insert: wrappers.count, structure: true))
  }

  func split(_ pos: Int, _ depth: Int = 1, _ typesAfter: [(type: NodeType, attrs: Attrs?)?] = []) throws {
    let position = doc.resolve(pos)
    var before = Fragment.empty, after = Fragment.empty
    for offset in 0..<depth {
      let node = position.node(position.depth - offset)
      before = Fragment(node.copy(before))
      let index = depth - 1 - offset
      let override = typesAfter.indices.contains(index) ? typesAfter[index] : nil
      after = Fragment(override.map { $0.type.create($0.attrs, after) } ?? node.copy(after))
    }
    try step(.replace(from: pos, to: pos, slice: Slice(before.append(after), depth, depth), structure: true))
  }

  func join(_ pos: Int, _ depth: Int = 1) throws {
    let start = steps.count
    let before = doc.resolve(pos - depth), type = before.parent.type
    let newlines = newlineConversion(type)
    if newlines == .toText {
      let after = doc.resolve(pos + depth)
      try replaceLinebreaks(after.parent, after.before(), start)
    }
    if type.inlineContent {
      try clearIncompatible(
        pos + depth - 1, type, before.parent.contentMatchAt(before.index()), clearNewlines: newlines == nil)
    }
    let mapping = mapping.slice(start), from = mapping.map(pos - depth)
    try step(.replace(from: from, to: mapping.map(pos + depth, -1), slice: .empty, structure: true))
    if newlines == .toBreaks {
      let full = doc.resolve(from)
      try replaceNewlines(full.parent, full.before(), steps.count)
    }
  }

  private enum NewlineConversion { case toText, toBreaks }
  /// Code blocks store line breaks as text. Other blocks use a break node.
  private func newlineConversion(_ type: NodeType) -> NewlineConversion? {
    guard type.inlineContent, let linebreak = type.schema.linebreak else { return nil }
    let supported = type.contentMatch.matchType(linebreak) != nil
    if type.preservesNewlines && !supported { return .toText }
    return !type.preservesNewlines && supported ? .toBreaks : nil
  }
  private func replaceNewlines(_ node: Node, _ pos: Int, _ mapFrom: Int) throws {
    var offset = pos + 1
    for child in node.content.children {
      if let text = child.text as NSString? {
        for index in 0..<text.length where text.character(at: index) == 10 {
          let start = mapping.slice(mapFrom).map(offset + index)
          try replaceWith(start, start + 1, Fragment(node.type.schema.linebreak!.create()))
        }
      }
      offset += child.nodeSize
    }
  }
  private func replaceLinebreaks(_ node: Node, _ pos: Int, _ mapFrom: Int) throws {
    var offset = pos + 1
    for child in node.content.children {
      if child.type === child.type.schema.linebreak {
        let start = mapping.slice(mapFrom).map(offset)
        try replaceWith(start, start + 1, Fragment(node.type.schema.text("\n")))
      }
      offset += child.nodeSize
    }
  }

  func setBlockType(_ from: Int, _ to: Int, _ type: NodeType, _ attrs: Attrs) throws {
    let mapFrom = steps.count
    var targets: [(Node, Int)] = []
    doc.nodesBetween(from, to) { node, pos, _, _ in
      if node.isTextblock { targets.append((node, pos)) }
      return !node.isTextblock
    }
    for (node, pos) in targets where !node.hasMarkup(type, attrs) {
      guard doc.canChangeType(mapping.slice(mapFrom).map(pos), type) else { continue }
      let newlines = newlineConversion(type)
      if newlines == .toText { try replaceLinebreaks(node, pos, mapFrom) }
      try clearIncompatible(
        mapping.slice(mapFrom).map(pos), type, type.contentMatch, clearNewlines: newlines == nil)
      let current = mapping.slice(mapFrom)
      let start = current.map(pos), end = current.map(pos + node.nodeSize)
      try step(
        .replaceAround(
          from: start, to: end, gapFrom: start + 1, gapTo: end - 1,
          slice: Slice(Fragment(type.create(attrs, marks: node.marks)), 0, 0), insert: 1, structure: true))
      if newlines == .toBreaks { try replaceNewlines(node, pos, mapFrom) }
    }
  }

  func setNodeMarkup(_ pos: Int, _ type: NodeType? = nil, _ attrs: Attrs?) throws {
    guard let node = doc.nodeAt(pos) else {
      throw DocumentError.invalidReplacement("No node at given position")
    }
    let new = (type ?? node.type).create(attrs, marks: node.marks)
    if node.isLeaf { return try replaceWith(pos, pos + node.nodeSize, Fragment(new)) }
    guard new.type.validContent(node.content) else {
      throw DocumentError.invalidReplacement("Invalid content for \(new.type.name)")
    }
    try step(
      .replaceAround(
        from: pos, to: pos + node.nodeSize, gapFrom: pos + 1, gapTo: pos + node.nodeSize - 1,
        slice: Slice(Fragment(new), 0, 0), insert: 1, structure: true))
  }

  private func clearIncompatible(_ pos: Int, _ type: NodeType, _ match: ContentMatch, clearNewlines: Bool)
    throws
  {
    guard let node = doc.nodeAt(pos) else {
      throw DocumentError.invalidReplacement("No node at given position")
    }
    var match = match, current = pos + 1
    var replacements: [Step] = []
    for child in node.content.children {
      let end = current + child.nodeSize
      if let allowed = match.matchType(child.type) {
        match = allowed
        for mark in child.marks where !type.allowsMark(mark.type) {
          try step(.removeMark(from: current, to: end, mark: mark))
        }
        if clearNewlines, !type.preservesNewlines, let text = child.text as NSString? {
          let space = Slice(Fragment(type.schema.text(" ", type.allowedMarks(child.marks))), 0, 0)
          for index in 0..<text.length where text.character(at: index) == 10 {
            replacements.append(.replace(from: current + index, to: current + index + 1, slice: space))
          }
        }
      } else {
        replacements.append(.replace(from: current, to: end, slice: .empty))
      }
      current = end
    }
    if !match.validEnd, let fill = match.fillBefore(.empty, toEnd: true) {
      try replaceWith(current, current, fill)
    }
    for replacement in replacements.reversed() { try step(replacement) }
  }

  // MARK: Marks

  func addMark(_ from: Int, _ to: Int, _ mark: Mark) throws {
    var removed: [(from: Int, to: Int, mark: Mark)] = []
    var added: [(from: Int, to: Int)] = []
    doc.nodesBetween(from, to) { node, pos, parent, _ in
      guard node.isInline, let parent else { return true }
      if !node.marks.contains(mark) && parent.type.allowsMark(mark.type) {
        let start = max(pos, from), end = min(pos + node.nodeSize, to)
        let updated = mark.addToSet(node.marks)
        for old in node.marks where !updated.contains(old) {
          if let last = removed.last, last.to == start, last.mark == old {
            removed[removed.count - 1].to = end
          } else {
            removed.append((start, end, old))
          }
        }
        if added.last?.to == start { added[added.count - 1].to = end } else { added.append((start, end)) }
      }
      return true
    }
    for range in removed { try step(.removeMark(from: range.from, to: range.to, mark: range.mark)) }
    for range in added { try step(.addMark(from: range.from, to: range.to, mark: mark)) }
  }
  func removeMark(_ from: Int, _ to: Int, _ type: MarkType) throws {
    var matched: [(from: Int, to: Int, mark: Mark)] = []
    doc.nodesBetween(from, to) { node, pos, _, _ in
      for mark in node.marks where node.isInline && mark.type === type {
        let end = min(pos + node.nodeSize, to)
        if let last = matched.last, last.to == pos, last.mark == mark {
          matched[matched.count - 1].to = end
        } else {
          matched.append((max(pos, from), end, mark))
        }
      }
      return true
    }
    for range in matched { try step(.removeMark(from: range.from, to: range.to, mark: range.mark)) }
  }

  // MARK: Ranges

  /// Deletes a range and any blocks it fully covers.
  func deleteRange(_ from: Int, _ to: Int) throws {
    var from = from, to = to
    var start = doc.resolve(from), end = doc.resolve(to)
    if start.parent.isTextblock && end.parent.isTextblock && start.start() != end.start()
      && start.parentOffset == 0 && end.parentOffset == 0
    {
      let shared = start.sharedDepth(to)
      let isolated =
        (shared..<start.depth).contains { start.node($0 + 1).type.isolating }
        || (shared..<end.depth).contains { end.node($0 + 1).type.isolating }
      if !isolated {
        for depth in stride(from: start.depth, to: 0, by: -1) {
          guard from == start.start(depth) else { break }
          from = start.before(depth)
        }
        for depth in stride(from: end.depth, to: 0, by: -1) {
          guard to == end.start(depth) else { break }
          to = end.before(depth)
        }
        start = doc.resolve(from)
        end = doc.resolve(to)
      }
    }
    let covered = Self.coveredDepths(start, end)
    for (index, depth) in covered.enumerated() {
      let last = index == covered.count - 1
      if (last && depth == 0) || start.node(depth).type.contentMatch.validEnd {
        return try delete(start.start(depth), end.end(depth))
      }
      if depth > 0
        && (last || start.node(depth - 1).canReplace(start.index(depth - 1), end.indexAfter(depth - 1)))
      {
        return try delete(start.before(depth), end.after(depth))
      }
    }
    for depth in stride(from: 1, through: min(start.depth, end.depth), by: 1) {
      if from - start.start(depth) == start.depth - depth && to > start.end(depth)
        && end.end(depth) - to != end.depth - depth && start.start(depth - 1) == end.start(depth - 1)
        && start.node(depth - 1).canReplace(start.index(depth - 1), end.index(depth - 1))
      {
        return try delete(start.before(depth), to)
      }
    }
    try delete(from, to)
  }

  /// Replaces a range, keeping the inserted content's own block type where that makes sense.
  func replaceRange(_ from: Int, _ to: Int, _ slice: Slice) throws {
    if slice.size == 0 { return try deleteRange(from, to) }
    var from = from, to = to
    let start = doc.resolve(from), end = doc.resolve(to)
    if Fitter.fitsTrivially(start, end, slice) {
      return try step(.replace(from: from, to: to, slice: slice))
    }
    var targets = Self.coveredDepths(start, end)
    if targets.last == 0 { targets.removeLast() }
    // A negative depth means replacing from the start of that node without covering its end.
    var preferred = -(start.depth + 1)
    targets.insert(preferred, at: 0)
    var pos = start.pos - 1
    for depth in stride(from: start.depth, to: 0, by: -1) {
      let type = start.node(depth).type
      if type.defining || type.isolating { break }
      if targets.contains(depth) {
        preferred = depth
      } else if start.before(depth) == pos {
        targets.insert(-depth, at: 1)
      }
      pos -= 1
    }
    let preferredIndex = targets.firstIndex(of: preferred)!

    var leftNodes: [Node] = []
    var content = slice.content
    for _ in 0...slice.openStart {
      guard let node = content.first else { break }
      leftNodes.append(node)
      content = node.content
    }
    var preferredDepth = slice.openStart
    for depth in stride(from: preferredDepth - 1, through: 0, by: -1) {
      let node = leftNodes[depth]
      if node.type.defining && !node.sameMarkup(start.node(abs(preferred) - 1)) {
        preferredDepth = depth
      } else if node.type.defining || !node.type.isTextblock {
        break
      }
    }
    for offset in stride(from: slice.openStart, through: 0, by: -1) {
      let openDepth = (offset + preferredDepth + 1) % (slice.openStart + 1)
      guard leftNodes.indices.contains(openDepth) else { continue }
      let insert = leftNodes[openDepth]
      for index in targets.indices {
        let target = targets[(index + preferredIndex) % targets.count]
        let depth = abs(target)
        let parent = start.node(depth - 1), position = start.index(depth - 1)
        if parent.canReplaceWith(position, position, insert.type, insert.marks) {
          return try replace(
            start.before(depth), target < 0 ? to : end.after(depth),
            Slice(Self.closeFragment(slice.content, 0, slice.openStart, openDepth, nil), openDepth, slice.openEnd)
          )
        }
      }
    }
    let count = steps.count
    for depth in targets.reversed() {
      try replace(from, to, slice)
      if steps.count > count { break }
      if depth < 0 { continue }
      from = start.before(depth)
      to = end.after(depth)
    }
  }
  func replaceRangeWith(_ from: Int, _ to: Int, _ node: Node) throws {
    var from = from, to = to
    if !node.isInline && from == to && doc.resolve(from).parent.content.size > 0,
      let point = doc.insertPoint(from, node.type)
    {
      from = point
      to = point
    }
    try replaceRange(from, to, Slice(Fragment(node), 0, 0))
  }

  private static func closeFragment(
    _ fragment: Fragment, _ depth: Int, _ oldOpen: Int, _ newOpen: Int, _ parent: Node?
  ) -> Fragment {
    var fragment = fragment
    if depth < oldOpen {
      let first = fragment.first!
      fragment = fragment.replaceChild(
        0, first.copy(closeFragment(first.content, depth + 1, oldOpen, newOpen, first)))
    }
    if depth > newOpen, let match = parent?.contentMatchAt(0) {
      let start = match.fillBefore(fragment)!.append(fragment)
      fragment = start.append(match.matchFragment(start)!.fillBefore(.empty, toEnd: true)!)
    }
    return fragment
  }
  /// Depths at which a range covers everything inside the node.
  private static func coveredDepths(_ from: ResolvedPos, _ to: ResolvedPos) -> [Int] {
    var result: [Int] = []
    for depth in stride(from: min(from.depth, to.depth), through: 0, by: -1) {
      let start = from.start(depth)
      if start < from.pos - (from.depth - depth) || to.end(depth) > to.pos + (to.depth - depth)
        || from.node(depth).type.isolating || to.node(depth).type.isolating
      {
        break
      }
      if start == to.start(depth)
        || (depth == from.depth && depth == to.depth && from.parent.inlineContent && to.parent.inlineContent
          && depth > 0 && to.start(depth - 1) == start - 1)
      {
        result.append(depth)
      }
    }
    return result
  }
}

extension NodeRange {
  /// The depth this range can be moved out to, if any.
  var liftTarget: Int? {
    let content = parent.content.cutByIndex(startIndex, endIndex)
    var before = 0, after = 0
    for depth in stride(from: self.depth, through: 0, by: -1) {
      let node = from.node(depth)
      let index = from.index(depth) + before, end = to.indexAfter(depth) - after
      if depth < self.depth && node.canReplace(index, end, content) { return depth }
      let canCut =
        (index == 0 || node.canReplace(index, node.childCount))
        && (end == node.childCount || node.canReplace(0, end))
      if depth == 0 || node.type.isolating || !canCut { return nil }
      if index > 0 { before = 1 }
      if end < node.childCount { after = 1 }
    }
    return nil
  }

  func findWrapping(_ type: NodeType, _ attrs: Attrs? = nil, inner: NodeRange? = nil)
    -> [(type: NodeType, attrs: Attrs?)]?
  {
    guard let around = parent.contentMatchAt(startIndex).findWrapping(type),
      parent.canReplaceWith(startIndex, endIndex, around.first ?? type)
    else { return nil }
    let inner = inner ?? self
    guard inner.startIndex < inner.endIndex,
      let inside = type.contentMatch.findWrapping(inner.parent.child(inner.startIndex).type)
    else { return nil }
    let last = inside.last ?? type
    guard last.contentMatch.matchFragment(inner.parent.content, inner.startIndex, inner.endIndex)?.validEnd == true
    else { return nil }
    return around.map { ($0, nil) } + [(type, attrs)] + inside.map { ($0, nil) }
  }
}

extension Node {
  func canChangeType(_ pos: Int, _ type: NodeType) -> Bool {
    let position = resolve(pos), index = position.index()
    return position.parent.canReplaceWith(index, index + 1, type)
  }

  func canSplit(_ pos: Int, _ depth: Int = 1, _ typesAfter: [(type: NodeType, attrs: Attrs?)?] = []) -> Bool {
    let position = resolve(pos), base = position.depth - depth
    let parent = position.parent
    let inner = typesAfter.last.flatMap { $0 }?.type ?? parent.type
    guard base >= 0, !parent.type.isolating, parent.canReplace(position.index(), parent.childCount),
      inner.validContent(parent.content.cutByIndex(position.index()))
    else { return false }
    var index = depth - 2
    for level in stride(from: position.depth - 1, to: base, by: -1) {
      let node = position.node(level), childIndex = position.index(level)
      if node.type.isolating { return false }
      var rest = node.content.cutByIndex(childIndex)
      if typesAfter.indices.contains(index + 1), let override = typesAfter[index + 1] {
        rest = rest.replaceChild(0, override.type.create(override.attrs))
      }
      let after = typesAfter.indices.contains(index) ? typesAfter[index]?.type ?? node.type : node.type
      guard node.canReplace(childIndex + 1, node.childCount), after.validContent(rest) else { return false }
      index -= 1
    }
    let baseIndex = position.indexAfter(base)
    let type = typesAfter.first.flatMap { $0 }?.type ?? position.node(base + 1).type
    return position.node(base).canReplaceWith(baseIndex, baseIndex, type)
  }

  func canJoin(_ pos: Int) -> Bool {
    let position = resolve(pos), index = position.index()
    return Self.joinable(position.nodeBefore, position.nodeAfter)
      && position.parent.canReplace(index, index + 1)
  }
  private static func joinable(_ a: Node?, _ b: Node?) -> Bool {
    guard let a, let b, !a.isLeaf else { return false }
    var match = a.contentMatchAt(a.childCount)
    for child in b.content.children {
      let type = child.type === a.type.schema.linebreak ? a.type.schema.nodes["text"]! : child.type
      guard let next = match.matchType(type), a.type.allowsMarks(child.marks) else { return false }
      match = next
    }
    return match.validEnd
  }
  /// The nearest place, moving outward, where two sibling blocks can be joined.
  func joinPoint(_ pos: Int, _ direction: Int) -> Int? {
    let position = resolve(pos)
    var pos = pos
    for depth in stride(from: position.depth, through: 0, by: -1) {
      var index = position.index(depth)
      let before: Node?, after: Node?
      if depth == position.depth {
        before = position.nodeBefore
        after = position.nodeAfter
      } else if direction > 0 {
        before = position.node(depth + 1)
        index += 1
        after = position.node(depth).maybeChild(index)
      } else {
        before = position.node(depth).maybeChild(index - 1)
        after = position.node(depth + 1)
      }
      if let before, !before.isTextblock, Self.joinable(before, after),
        position.node(depth).canReplace(index, index + 1)
      {
        return pos
      }
      if depth == 0 { break }
      pos = direction < 0 ? position.before(depth) : position.after(depth)
    }
    return nil
  }

  func insertPoint(_ pos: Int, _ type: NodeType) -> Int? {
    let position = resolve(pos)
    if position.parent.canReplaceWith(position.index(), position.index(), type) { return pos }
    if position.parentOffset == 0 {
      for depth in stride(from: position.depth - 1, through: 0, by: -1) {
        let index = position.index(depth)
        if position.node(depth).canReplaceWith(index, index, type) { return position.before(depth + 1) }
        if index > 0 { return nil }
      }
    }
    if position.parentOffset == position.parent.content.size {
      for depth in stride(from: position.depth - 1, through: 0, by: -1) {
        let index = position.indexAfter(depth)
        if position.node(depth).canReplaceWith(index, index, type) { return position.after(depth + 1) }
        if index < position.node(depth).childCount { return nil }
      }
    }
    return nil
  }
}
