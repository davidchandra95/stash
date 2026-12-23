import Foundation

/// View state only. Positions are boundaries between top-level blocks, like headingFolds.ts.
/// Keep nested folds independently so expanding an outer heading restores its children.
public struct HeadingFolds {
  public private(set) var ranges: [Int: Range<Int>] = [:]
  public init() {}

  public static func section(in doc: Node, at position: Int) -> Range<Int>? {
    guard position >= 0, position < doc.content.size else { return nil }
    let place = doc.resolve(position)
    guard place.depth == 0, let node = place.nodeAfter, node.type.name == "heading" else { return nil }
    let level = node.attrs["level"]?.int ?? 1
    let start = position + node.nodeSize
    var end = start
    for next in doc.content.children.dropFirst(place.index() + 1) {
      if next.type.name == "heading", (next.attrs["level"]?.int ?? 1) <= level { break }
      end += next.nodeSize
    }
    return start < end ? start..<end : nil
  }

  public mutating func toggle(_ position: Int, in doc: Node) {
    if ranges.removeValue(forKey: position) == nil { ranges[position] = Self.section(in: doc, at: position) }
  }

  /// A heading's level, title and occurrence distinguish siblings with identical titles.
  public static func keys(in doc: Node) -> [Int: String] {
    var result: [Int: String] = [:], occurrences: [String: Int] = [:], position = 0
    for node in doc.content.children {
      defer { position += node.nodeSize }
      guard node.type.name == "heading" else { continue }
      let base = "\(node.attrs["level"]?.int ?? 1):\(node.textContent.trimmingCharacters(in: .whitespacesAndNewlines))"
      result[position] = "\(base):\(occurrences[base, default: 0])"
      occurrences[base, default: 0] += 1
    }
    return result
  }

  /// Map the first position inside each heading, including when the title itself was edited.
  public mutating func follow(_ edits: [Transaction], in doc: Node) {
    guard !ranges.isEmpty else { return }
    var next: [Int: Range<Int>] = [:]
    for position in ranges.keys {
      let mapped = edits.reduce(position + 1) { $1.position($0, -1) } - 1
      next[mapped] = Self.section(in: doc, at: mapped)
    }
    ranges = next
  }

  @discardableResult
  public mutating func reveal(_ position: Int) -> Bool {
    guard !ranges.isEmpty else { return false }
    let before = ranges.count
    ranges = ranges.filter { !$0.value.contains(position) }
    return before != ranges.count
  }

  /// The first destructive key across a fold exposes the content and leaves it intact.
  public mutating func protect(_ selection: Selection, direction: Int = 0) -> Bool {
    let before = ranges.count
    guard before > 0 else { return false }
    if !selection.isEmpty {
      ranges = ranges.filter { !$0.value.overlaps(selection.from..<selection.to) }
    } else if direction > 0 {
      ranges = ranges.filter { $0.value.lowerBound - 1 != selection.head }
    } else if direction < 0, selection.start.depth > 0 {
      let start = selection.start
      guard start.parentOffset == 0, (1..<start.depth).allSatisfy({ start.index($0) == 0 }) else { return false }
      let boundary = start.before(1)
      if let outer = ranges.filter({ $0.value.upperBound == boundary }).keys.min() { ranges[outer] = nil }
    }
    return ranges.count != before
  }
}

extension Transaction {
  public func insertSiblingHeading(at position: Int, level: Int) throws -> Bool {
    try insert(position, schema.nodes["heading"]!.create(["level": .int(level)]))
    setSelection(.text(doc, position + 1))
    return true
  }
}
