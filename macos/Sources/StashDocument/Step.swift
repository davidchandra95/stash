/// Moves positions across one edit.
public struct StepMap {
  /// Each entry is a replaced range: where it was, its old size and its new size.
  public let ranges: [(start: Int, oldSize: Int, newSize: Int)]

  func map(_ pos: Int, _ side: Int = 1) -> Int { mapResult(pos, side).pos }
  func mapResult(_ pos: Int, _ side: Int = 1) -> (pos: Int, deleted: Bool) {
    var difference = 0
    for range in ranges {
      if range.start > pos { break }
      let end = range.start + range.oldSize
      if pos <= end {
        let direction = range.oldSize == 0 ? side : pos == range.start ? -1 : pos == end ? 1 : side
        return (
          range.start + difference + (direction < 0 ? 0 : range.newSize),
          side < 0 ? pos != range.start : pos != end
        )
      }
      difference += range.newSize - range.oldSize
    }
    return (pos + difference, false)
  }
  var inverted: StepMap {
    var difference = 0
    return StepMap(
      ranges: ranges.map { range in
        defer { difference += range.newSize - range.oldSize }
        return (range.start + difference, range.newSize, range.oldSize)
      })
  }
}

struct Mapping {
  var maps: [StepMap] = []
  func map(_ pos: Int, _ side: Int = 1) -> Int { maps.reduce(pos) { $1.map($0, side) } }
  func mapResult(_ pos: Int, _ side: Int = 1) -> (pos: Int, deleted: Bool) {
    var pos = pos, deleted = false
    for map in maps {
      let result = map.mapResult(pos, side)
      pos = result.pos
      deleted = deleted || result.deleted
    }
    return (pos, deleted)
  }
  func slice(_ from: Int) -> Mapping { Mapping(maps: Array(maps[from...])) }
}

/// One reversible change to a note.
public enum Step {
  case replace(from: Int, to: Int, slice: Slice, structure: Bool = false)
  /// Replaces what surrounds a range but keeps the range itself, e.g. to wrap or unwrap blocks.
  case replaceAround(
    from: Int, to: Int, gapFrom: Int, gapTo: Int, slice: Slice, insert: Int, structure: Bool = false)
  case addMark(from: Int, to: Int, mark: Mark)
  case removeMark(from: Int, to: Int, mark: Mark)

  func apply(_ doc: Node) throws -> Node {
    switch self {
    case .replace(let from, let to, let slice, let structure):
      if structure && Self.contentBetween(doc, from, to) {
        throw DocumentError.invalidReplacement("Structure replace would overwrite content")
      }
      return try doc.replace(from, to, slice)
    case .replaceAround(let from, let to, let gapFrom, let gapTo, let slice, let insert, let structure):
      if structure
        && (Self.contentBetween(doc, from, gapFrom) || Self.contentBetween(doc, gapTo, to))
      {
        throw DocumentError.invalidReplacement("Structure gap-replace would overwrite content")
      }
      let gap = doc.slice(gapFrom, gapTo)
      guard gap.openStart == 0, gap.openEnd == 0 else {
        throw DocumentError.invalidReplacement("Gap is not a flat range")
      }
      guard let inserted = slice.insertAt(insert, gap.content) else {
        throw DocumentError.invalidReplacement("Content does not fit in gap")
      }
      return try doc.replace(from, to, inserted)
    case .addMark(let from, let to, let mark):
      let parent = doc.resolve(from).node(doc.resolve(from).sharedDepth(to))
      return try Self.mapInline(doc, from, to, parent) { node, parent in
        node.isAtom && parent.type.allowsMark(mark.type) ? node.mark(mark.addToSet(node.marks)) : node
      }
    case .removeMark(let from, let to, let mark):
      return try Self.mapInline(doc, from, to, doc) { node, _ in node.mark(mark.removeFromSet(node.marks)) }
    }
  }

  var map: StepMap {
    switch self {
    case .replace(let from, let to, let slice, _): StepMap(ranges: [(from, to - from, slice.size)])
    case .replaceAround(let from, let to, let gapFrom, let gapTo, let slice, let insert, _):
      StepMap(ranges: [(from, gapFrom - from, insert), (gapTo, to - gapTo, slice.size - insert)])
    case .addMark, .removeMark: StepMap(ranges: [])
    }
  }

  /// The step that undoes this one, given the note it was applied to.
  func inverted(_ doc: Node) throws -> Step {
    switch self {
    case .replace(let from, let to, let slice, _):
      return .replace(from: from, to: from + slice.size, slice: doc.slice(from, to))
    case .replaceAround(let from, let to, let gapFrom, let gapTo, let slice, let insert, let structure):
      let gap = gapTo - gapFrom
      return .replaceAround(
        from: from, to: from + slice.size + gap, gapFrom: from + insert, gapTo: from + insert + gap,
        slice: try doc.slice(from, to).removeBetween(gapFrom - from, gapTo - from), insert: gapFrom - from,
        structure: structure)
    case .addMark(let from, let to, let mark): return .removeMark(from: from, to: to, mark: mark)
    case .removeMark(let from, let to, let mark): return .addMark(from: from, to: to, mark: mark)
    }
  }

  private static func contentBetween(_ doc: Node, _ from: Int, _ to: Int) -> Bool {
    let start = doc.resolve(from)
    var distance = to - from, depth = start.depth
    while distance > 0 && depth > 0 && start.indexAfter(depth) == start.node(depth).childCount {
      depth -= 1
      distance -= 1
    }
    if distance > 0 {
      var next = start.node(depth).maybeChild(start.indexAfter(depth))
      while distance > 0 {
        guard let node = next, !node.isLeaf else { return true }
        next = node.firstChild
        distance -= 1
      }
    }
    return false
  }

  private static func mapInline(
    _ doc: Node, _ from: Int, _ to: Int, _ parent: Node, _ change: (Node, Node) -> Node
  ) throws -> Node {
    func map(_ fragment: Fragment, _ parent: Node) -> Fragment {
      Fragment(
        fragment.children.map { child in
          let child = child.content.size > 0 ? child.copy(map(child.content, child)) : child
          return child.isInline ? change(child, parent) : child
        })
    }
    let old = doc.slice(from, to)
    return try doc.replace(from, to, Slice(map(old.content, parent), old.openStart, old.openEnd))
  }
}
