import Foundation

/// `#tag` words. Follows `src/tags.ts`, so both apps see the same tags in the same text.
///
/// A `#word` only becomes a tag once it is chosen. The chosen text carries a `bodyTag` mark.
public enum Hashtag {
  /// Which of the eight tag colors a tag has. It is the same one in both apps.
  public static func tone(of tag: String) -> Int {
    Int(tag.lowercased().unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 } % 8)
  }
  private static let closing = Set(".,!?;:)]}>\"'”’".utf16)

  /// Every `#word` in the text, with its place in UTF-16 units.
  static func matches(in text: [UInt16]) -> [(range: Range<Int>, tag: String)] {
    var matches: [(range: Range<Int>, tag: String)] = []
    for start in text.indices where text[start] == hash {
      if start > 0, isWord(text[start - 1]) || text[start - 1] == hash { continue }
      var end = text[start...].firstIndex(where: isSpace) ?? text.count
      while end > start + 1, closing.contains(text[end - 1]) { end -= 1 }
      if end == start + 1 || text[start + 1] == hash { continue }
      matches.append((start..<end, String(decoding: text[(start + 1)..<end], as: UTF16.self).lowercased()))
    }
    return matches
  }
  /// Whether text is exactly this tag, however it is capitalized.
  static func isTag(_ text: String, _ tag: String) -> Bool {
    let text = Array(text.utf16), matches = matches(in: text)
    return matches.count == 1 && matches[0].range == 0..<text.count && matches[0].tag == tag
  }
  static let hash = UInt16(UnicodeScalar("#").value)
  private static func isWord(_ unit: UInt16) -> Bool {
    guard let scalar = Unicode.Scalar(unit) else { return false }
    return switch scalar.properties.generalCategory {
    case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
    default: scalar == "_"
    }
  }
}

/// Any space or line break, as JavaScript sees them.
func isSpace(_ unit: UInt16) -> Bool {
  switch unit {
  case 9...13, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: true
  default: false
  }
}

extension Node {
  /// The text of a block, with one unit for each item in it, so that offsets match positions.
  func units(leaf: UInt16 = 0xFFFC) -> [UInt16] {
    content.children.flatMap { child in child.text.map { Array($0.utf16) } ?? Array(repeating: leaf, count: child.nodeSize) }
  }
  fileprivate var tag: String? { isText ? marks.first { $0.type.name == "bodyTag" }?.attrs["tag"]?.string : nil }

  /// The chosen tags in the note, in order.
  public var tags: [String] {
    var tags: [String] = []
    for run in tagRuns(in: [0..<content.size]) where Hashtag.isTag(run.text, run.tag) && !tags.contains(run.tag) { tags.append(run.tag) }
    return tags
  }
  fileprivate func brokenTags(in ranges: [Range<Int>]) -> [Range<Int>] {
    tagRuns(in: ranges).filter { !Hashtag.isTag($0.text, $0.tag) }.map { $0.from..<$0.to }
  }
  /// Text marked as a tag, also when several formats split it up.
  fileprivate func tagRuns(in ranges: [Range<Int>]) -> [TagRun] {
    var runs: [TagRun] = []
    for range in ranges {
      nodesBetween(range.lowerBound, range.upperBound) { node, pos, _, _ in
        guard let tag = node.tag else { return true }
        if let last = runs.last, last.to == pos, last.tag == tag {
          runs[runs.count - 1].to += node.nodeSize
          runs[runs.count - 1].text += node.text!
        } else if runs.last.map({ $0.to <= pos }) ?? true {
          runs.append(TagRun(from: pos, to: pos + node.nodeSize, tag: tag, text: node.text!))
        }
        return true
      }
    }
    return runs
  }
  /// The whole blocks of text around some ranges, in order and without overlaps.
  fileprivate func textblocks(around ranges: [Range<Int>]) -> [Range<Int>] {
    let blocks = ranges.map { range in
      let start = resolve(min(range.lowerBound, content.size)), end = resolve(min(range.upperBound, content.size))
      return (start.parent.isTextblock ? start.start() : start.pos)..<(end.parent.isTextblock ? end.end() : end.pos)
    }
    return blocks.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { merged, block in
      if let last = merged.last, block.lowerBound <= last.upperBound {
        merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, block.upperBound)
      } else {
        merged.append(block)
      }
    }
  }
}

private struct TagRun {
  let from: Int
  var to: Int
  let tag: String
  var text: String
}

/// The `#word` at the cursor, which could become a tag.
public struct TagQuery: Equatable, Sendable {
  public let from: Int, to: Int
  /// The word in lowercase, without the sign.
  public let tag: String
}
extension EditorState {
  public var tagQuery: TagQuery? {
    guard let query = selection.cursor.flatMap({ tagQuery(typing: "", at: $0, to: $0.pos) }), Hashtag.isTag("#" + query.tag, query.tag) else { return nil }
    return query
  }

  /// The `#word` that the cursor would be in after typing.
  func tagQuery(typing text: String, at place: ResolvedPos, to: Int) -> TagQuery? {
    guard place.parent.isTextblock, !place.parent.type.code, to <= place.end(),
      !place.marks().contains(where: { $0.type.name == "code" })
    else { return nil }
    // A line break, checkbox or mention ends a word, so choosing a tag never replaces one.
    let hash = UInt8(ascii: "#")
    guard text.utf8.contains(hash) || place.parent.content.children.contains(where: { $0.text?.utf8.contains(hash) == true })
    else { return nil }
    var units = place.parent.units(leaf: 0x20)
    let typed = Array(text.utf16), start = place.start()
    units.replaceSubrange(place.parentOffset..<(to - start), with: typed)
    let cursor = place.parentOffset + typed.count
    return Hashtag.matches(in: units).first { $0.range.lowerBound < cursor && $0.range.upperBound >= cursor }
      .map { TagQuery(from: start + $0.range.lowerBound, to: start + $0.range.upperBound, tag: $0.tag) }
  }
}

extension Transaction {
  /// Makes a tag of the `#word` that was typed. It keeps its capitals when it is the same word.
  public func chooseTag(_ tag: String, for query: TagQuery) throws -> Bool {
    let typed = String(decoding: doc.resolve(query.from).parent.units()[(query.from - doc.resolve(query.from).start())..<(query.to - doc.resolve(query.from).start())], as: UTF16.self)
    let text = Hashtag.isTag(typed, tag) ? typed : "#" + tag
    guard Hashtag.isTag(text, tag) else { return false }
    let from = doc.resolve(query.from)
    if text != typed {
      try replaceRangeWith(query.from, query.to, schema.text(text, from.marksAcross(doc.resolve(query.to)) ?? []))
    }
    let end = query.from + text.utf16.count
    setSelection(.text(doc, end))
    try addMark(query.from, end, schema.marks["bodyTag"]!.create(["tag": .string(tag)]))
    return true
  }

  /// Takes the mark off text that isn't the tag it is marked as.
  func removeBrokenTags() throws { try removeTags(doc.brokenTags(in: [0..<doc.content.size])) }
  /// Takes the mark off tags whose text was changed by an edit.
  func removeChangedTags(after edit: Transaction) throws {
    let changes = edit.changedRanges
    var broken = doc.brokenTags(in: doc.textblocks(around: changes.map(\.new)))
    let before = edit.original.doc
    for run in before.tagRuns(in: before.textblocks(around: changes.map(\.old))) {
      let from = edit.position(run.from, 1), to = edit.position(run.to, -1)
      if from < to, edit.doc.text(from, to) != run.text { broken.append(from..<to) }
    }
    try removeTags(broken)
  }
  private func removeTags(_ ranges: [Range<Int>]) throws {
    for range in ranges { try removeMark(range.lowerBound, range.upperBound, schema.marks["bodyTag"]!) }
  }
}

extension Node {
  fileprivate func text(_ from: Int, _ to: Int) -> String {
    var text = ""
    nodesBetween(from, to) { node, pos, _, _ in
      if let own = node.text {
        let own = own as NSString, start = max(from - pos, 0)
        text += own.substring(with: NSRange(location: start, length: min(to - pos, own.length) - start))
      }
      return true
    }
    return text
  }
}

extension Transform {
  /// What the steps changed, as places before and after all of them.
  var changedRanges: [(old: Range<Int>, new: Range<Int>)] {
    var changes: [(old: Range<Int>, new: Range<Int>)] = []
    let back = Mapping(maps: mapping.maps.reversed().map(\.inverted))
    for (index, step) in steps.enumerated() {
      let places: [(Int, Int)] =
        switch step {
        case .addMark(let from, let to, _), .removeMark(let from, let to, _): [(from, to)]
        default: step.map.ranges.map { ($0.start, $0.start + $0.oldSize) }
        }
      let rest = mapping.slice(index)
      for (from, to) in places {
        let start = rest.map(from, -1), end = max(start, rest.map(to))
        let oldStart = back.map(start, -1), change = (old: oldStart..<max(oldStart, back.map(end)), new: start..<end)
        if !changes.contains(where: { $0 == change }) { changes.append(change) }
      }
    }
    return changes.enumerated().filter { index, change in
      !changes.enumerated().contains { other, larger in
        other != index && change.old.isWithin(larger.old) && change.new.isWithin(larger.new)
      }
    }.map(\.element)
  }
}
extension Range<Int> {
  fileprivate func isWithin(_ other: Range<Int>) -> Bool { lowerBound >= other.lowerBound && upperBound <= other.upperBound }
}
