import Foundation

/// A typed trigger and its query, in document positions (UTF-16).
public struct WritingQuery: Equatable {
  public enum Kind { case command, task }
  public let kind: Kind
  public let from: Int
  public let to: Int
  public let text: String
}

extension EditorState {
  public var writingQuery: WritingQuery? {
    guard let cursor = selection.cursor, cursor.parent.isTextblock, !cursor.parent.type.code,
      !cursor.marks().contains(where: { $0.type.name == "code" }) else { return nil }
    var before = "", remaining = cursor.parentOffset
    for child in cursor.parent.content.children {
      if remaining <= 0 { break }
      if let text = child.text {
        before += (text as NSString).substring(to: min(remaining, child.nodeSize))
      } else { before = child.type.name == "hardBreak" ? "" : "\u{fffc}" }
      remaining -= child.nodeSize
    }
    guard before.utf8.contains(UInt8(ascii: "@")) || before.utf8.contains(UInt8(ascii: "/")),
      let index = before.lastIndex(where: { $0 == "@" || $0 == "/" }) else { return nil }
    let task = before[index] == "@", prefix = before[..<index].last
    if let prefix, !prefix.isWhitespace, !(task && "([{\"'“‘".contains(prefix)) { return nil }
    let query = String(before[before.index(after: index)...])
    guard !query.contains(where: \.isNewline), !task || query.utf16.count <= 60 else { return nil }
    return WritingQuery(kind: task ? .task : .command, from: cursor.pos - query.utf16.count - 1, to: cursor.pos, text: query)
  }
}

/// One plain paragraph or selected portion of it that can be replaced without losing attachments.
public struct TaskSource {
  public let title: String
  public let checked: Bool
  public let doing: Bool
  fileprivate let range: Range<Int>
  fileprivate let checklist: Int?
}

extension EditorState {
  public var taskSources: [TaskSource] {
    guard selection.kind == .text else { return [] }
    var sources: [TaskSource] = []
    doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ in
      guard sources.count <= 50 else { return false }
      guard node.isTextblock else { return true }
      guard node.type.contentMatch.matchType(schema.nodes["taskReference"]!) != nil else { return false }
      let start = pos + 1, end = start + node.content.size, place = doc.resolve(start)
      let parent = place.node(place.depth - 1)
      let checklist = parent.type.name == "mixedListItem" && parent.listKind == .task && place.index(place.depth - 1) == 0
      guard !selection.isEmpty || checklist else { return false }
      let a = selection.isEmpty ? start : max(start, selection.from)
      let b = selection.isEmpty ? end : min(end, selection.to)
      guard a < b else { return false }
      let full = node.content.children.map { $0.text ?? ($0.type.name == "hardBreak" ? " " : "\u{fffc}") }.joined() as NSString
      let raw = full.substring(with: NSRange(location: a - start, length: b - a))
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      let title = trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      guard !title.isEmpty, title.unicodeScalars.count <= 500, !raw.contains("\u{fffc}") else { return false }
      let from = a + (raw as NSString).range(of: trimmed).location
      let whole = checklist && full.substring(to: a - start).allSatisfy(\.isWhitespace)
        && full.substring(from: b - start).allSatisfy(\.isWhitespace)
      sources.append(TaskSource(title: title, checked: whole && parent.attrs["checked"]?.bool == true,
        doing: whole && parent.attrs["doing"]?.bool == true, range: from..<(from + trimmed.utf16.count),
        checklist: whole ? place.before(place.depth - 1) : nil))
      return false
    }
    return sources.count <= 50 ? sources : []
  }
}

extension Transaction {
  public func makeTaskReferences(_ ids: [String]) throws -> Bool {
    let sources = state.taskSources
    guard !sources.isEmpty, sources.count == ids.count, ids.allSatisfy(Node.isNoteID) else { return false }
    var end = sources.last!.range.lowerBound + 1
    for index in sources.indices.reversed() {
      let source = sources[index]
      let reference = schema.nodes["taskReference"]!.create(["taskId": .string(ids[index]), "fallbackTitle": .string(source.title)])
      try replaceWith(source.range.lowerBound, source.range.upperBound, Fragment(reference))
      if let pos = source.checklist {
        _ = try setAttributes(at: pos, ["kind": .string("bullet"), "checked": .bool(false), "doing": .bool(false)])
      }
      if index != sources.count - 1 { end -= source.range.count - 1 }
    }
    setSelection(.text(doc, end))
    return true
  }

  public func insertCheckbox() throws -> Bool {
    guard !selection.start.parent.type.code else { return false }
    try replaceSelection(with: schema.nodes["inlineCheckbox"]!.create(), inheritMarks: false)
    return true
  }

  /// Set just the requested color, retaining font family, size and other text styles.
  public func setColor(_ color: String?, highlight: Bool) throws -> Bool {
    let type = schema.marks[highlight ? "highlight" : "textStyle"]!
    func updated(_ marks: [Mark]) -> Mark? {
      var attrs = marks.first { $0.type === type }?.attrs ?? [:]
      attrs["color"] = color.map(JSONValue.string) ?? .null
      return attrs.values.contains(where: { $0 != .null }) ? type.create(attrs) : nil
    }
    if let cursor = selection.cursor {
      guard cursor.parent.type.allowsMark(type) else { return false }
      let marks = storedMarks ?? cursor.marks()
      ensureMarks(updated(marks)?.addToSet(marks) ?? marks.filter { $0.type !== type })
      return true
    }
    for range in selection.ranges {
      var runs: [(Int, Int, Mark?)] = []
      doc.nodesBetween(range.lowerBound, range.upperBound) { node, pos, parent, _ in
        if node.isText, parent?.type.allowsMark(type) == true {
          runs.append((max(pos, range.lowerBound), min(pos + node.nodeSize, range.upperBound), updated(node.marks)))
        }
        return true
      }
      for (from, to, mark) in runs {
        if let mark { try addMark(from, to, mark) } else { try removeMark(from, to, type) }
      }
    }
    return docChanged
  }

  public func alignText(_ alignment: String) throws -> Bool {
    var positions: [Int] = []
    doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ in
      if node.type.name == "paragraph" || node.type.name == "heading" { positions.append(pos) }
      return !node.isTextblock
    }
    for pos in positions { _ = try setAttributes(at: pos, ["textAlign": .string(alignment)]) }
    return !positions.isEmpty
  }

  public func insertSection(wrapping: Bool = false) throws -> Bool {
    let paragraph = schema.nodes["paragraph"]!
    let header = schema.nodes["collapsibleHeader"]!.create(nil, Fragment(paragraph.create(nil, Fragment(schema.text("Section")))))
    guard let range = selection.start.blockRange(selection.end) else { return false }
    let body = schema.nodes["collapsibleBody"]!
    let content = wrapping ? doc.slice(range.start, range.end).content : Fragment(paragraph.create())
    guard body.validContent(content) else { return false }
    let section = schema.nodes["collapsible"]!.create(nil, Fragment([header, body.create(nil, content)]))
    let start = selection.from
    if wrapping {
      guard range.parent.canReplace(range.startIndex, range.endIndex, Fragment(section)) else { return false }
      try replaceWith(range.start, range.end, Fragment(section))
    } else {
      try replaceSelection(with: section, inheritMarks: false)
    }
    doc.nodesBetween(min(range.start, start), doc.content.size) { node, pos, _, _ in
      if node === section { self.setSelection(.text(self.doc, pos + 3, pos + 10)); return false }
      return !node.isTextblock
    }
    return true
  }
}

extension EditorState {
  public static func isLinkAddress(_ address: String) -> Bool {
    Address.href(address.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
  }
}

extension Transaction {
  public enum SectionAction { case unwrap, toggle, expandAll, collapseAll }

  public func changeSection(_ action: SectionAction) throws -> Bool {
    let start = selection.start
    if action == .expandAll || action == .collapseAll {
      var positions: [Int] = []
      doc.descendants { node, pos, _, _ in
        if node.type.name == "collapsible" { positions.append(pos) }
        return !node.isTextblock
      }
      for pos in positions { _ = try setAttributes(at: pos, ["collapsed": .bool(action == .collapseAll)]) }
      if action == .collapseAll, let outer = (1..<max(1, start.depth)).first(where: { start.node($0).type.name == "collapsible" }) {
        setSelection(.near(doc.resolve(start.before(outer) + 1)))
      }
      return !positions.isEmpty
    }
    guard let depth = stride(from: start.depth, through: 1, by: -1).first(where: { start.node($0).type.name == "collapsible" }) else { return false }
    let node = start.node(depth), pos = start.before(depth)
    if action == .unwrap {
      try replaceWith(pos, start.after(depth), node.child(0).content.append(node.child(1).content))
      setSelection(.near(doc.resolve(pos)))
    } else {
      let close = node.attrs["collapsed"]?.bool != true
      _ = try setAttributes(at: pos, ["collapsed": .bool(close)])
      if close { setSelection(.near(doc.resolve(pos + 1))) }
    }
    return true
  }
}
