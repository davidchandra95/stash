import Foundation

/// One place in a note where a text was found.
public struct TextMatch: Equatable, Sendable {
  public let from: Int, to: Int
  /// Found in the label of a link to a note or task, which can't be replaced.
  public let isLabel: Bool
  public init(from: Int, to: Int, isLabel: Bool) { (self.from, self.to, self.isLabel) = (from, to, isLabel) }
}

/// What a link to a note or task is called now. Nil when it isn't known, so the link keeps the name it was made with.
public typealias ReferenceTitle = (Node) -> String?

extension Node {
  /// The note or task that an inline link points to.
  public var referenceID: String? {
    switch type.name {
    case "noteReference": attrs["noteId"]?.string
    case "taskReference": attrs["taskId"]?.string
    default: nil
    }
  }
  public func label(_ title: ReferenceTitle = { _ in nil }) -> String {
    let label = title(self) ?? attrs["fallbackTitle"]?.string ?? ""
    return label.isEmpty ? "Untitled" : label
  }

  /// Everywhere a text occurs, in any case. Formatting doesn't split a match, line breaks and blocks do.
  public func matches(of query: String, titles: ReferenceTitle = { _ in nil }) -> [TextMatch] {
    guard !query.isEmpty else { return [] }
    var found: [TextMatch] = []
    func search(_ text: String, _ add: (NSRange) -> Void) { NSString(string: text).ranges(of: query).forEach(add) }
    descendants { node, pos, _, _ in
      guard node.isTextblock else { return true }
      var text = "", start = pos + 1, end = pos + 1
      func flush() {
        if !text.isEmpty { search(text) { found.append(TextMatch(from: start + $0.location, to: start + NSMaxRange($0), isLabel: false)) } }
        text = ""
      }
      for child in node.content.children {
        if let part = child.text {
          if text.isEmpty { start = end }
          text += part
        } else {
          flush()
          if child.referenceID != nil, !NSString(string: child.label(titles)).ranges(of: query).isEmpty {
            found.append(TextMatch(from: end, to: end + child.nodeSize, isLabel: true))
          }
        }
        end += child.nodeSize
      }
      flush()
      return false
    }
    return found
  }

  // MARK: Outline

  public struct Heading: Equatable, Identifiable {
    /// Where its text starts in the note.
    public let position: Int
    public let level: Int
    /// Of a numbered heading.
    public let number: Int?
    public let title: String
    public var id: Int { position }
  }
  public var outline: [Heading] {
    var headings: [Heading] = [], numbers = HeadingNumbers()
    descendants { node, pos, parent, _ in
      guard node.isTextblock else { return true }
      guard node.type.name == "heading" else { return false }
      let title = node.content.children.map { $0.text ?? ($0.referenceID == nil ? " " : $0.label()) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
      headings.append(Heading(
          position: pos + 1, level: node.attrs["level"]?.int ?? 1, number: parent === self ? numbers.next(node) : nil,
          title: title.isEmpty ? "Untitled heading" : title))
      return false
    }
    return headings
  }
  public var wordCount: Int { readingCounts.words }
  /// Reference labels contribute words. Only actual text contributes UTF-16 units,
  /// matching textContent without joining a second copy of the whole document.
  package var readingCounts: (words: Int, characters: Int) {
    var words = 0, characters = 0
    descendants { node, _, _, _ in
      guard node.isTextblock else { return true }
      var text = ""
      for child in node.content.children {
        if let part = child.text {
          characters += child.nodeSize
          text += part
        } else {
          text += child.referenceID == nil ? " " : child.label()
        }
      }
      text.forEachWord { _ in words += 1 }
      return false
    }
    return (words, characters)
  }

  // MARK: Links

  static let noteLink = "upnote2://note/"
  public static func link(toNote id: String) -> String { noteLink + id }
  private static let taskLink = "stash://task/"
  public static func link(toTask id: String) -> String { taskLink + id }
  public static func task(inLink link: String) -> String? {
    guard link.hasPrefix(taskLink) else { return nil }
    let id = String(link.dropFirst(taskLink.count))
    return isNoteID(id) ? id : nil
  }
  /// The note a link points to.
  public static func note(inLink link: String) -> String? {
    guard link.hasPrefix(noteLink) else { return nil }
    let id = String(link.dropFirst(noteLink.count).prefix { $0 != "#" })
    return isNoteID(id) ? id : nil
  }
  static func isNoteID(_ id: String) -> Bool {
    (1...128).contains(id.utf8.count) && id.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x41...0x5a).contains($0 & 0xdf) || $0 == 0x2d || $0 == 0x5f }
  }
  /// The tasks named in the note.
  public var mentionedTasks: [String] {
    var found: [String] = []
    descendants { node, _, _, _ in
      if node.type.name == "taskReference", let id = node.referenceID, !found.contains(id) { found.append(id) }
      for mark in node.marks where mark.type.name == "link" {
        if let id = mark.attrs["href"]?.string.flatMap(Node.task(inLink:)), !found.contains(id) { found.append(id) }
      }
      return true
    }
    return found
  }
  /// The notes this one links to.
  public var linkedNotes: Set<String> {
    var found: Set<String> = []
    descendants { node, _, _, _ in
      if node.type.name == "noteReference", let id = node.referenceID { found.insert(id) }
      for mark in node.marks where mark.type.name == "link" {
        if let id = mark.attrs["href"]?.string.flatMap(Node.note(inLink:)) { found.insert(id) }
      }
      return true
    }
    return found
  }
}
extension NSString {
  public func ranges(of query: String) -> [NSRange] {
    var found: [NSRange] = [], start = 0
    while start < length {
      let range = range(of: query, options: .caseInsensitive, range: NSRange(location: start, length: length - start))
      if range.length == 0 { break }
      found.append(range)
      start = NSMaxRange(range)
    }
    return found
  }
}

/// Counts numbered headings. Numbering restarts under each higher heading.
public struct HeadingNumbers {
  private var numbers: [Int?] = []
  public init() {}
  /// Takes the next heading at the top level of a note.
  public mutating func next(_ heading: Node) -> Int? {
    guard let level = heading.attrs["level"]?.int, level > 0 else { return nil }
    numbers = Array(numbers.prefix(level)) + Array(repeating: nil, count: max(0, level - numbers.count))
    guard heading.attrs["numbered"]?.bool == true else { return nil }
    let custom = heading.attrs["numberStart"]?.int ?? 0
    let value = custom >= 1 ? custom : (numbers[level - 1] ?? 0) + 1
    numbers[level - 1] = value
    return value
  }
}

/// `[[` and what was typed after it, right before the cursor.
public struct LinkQuery: Equatable, Sendable {
  public let from: Int, to: Int
  public let text: String
}
extension EditorState {
  public var linkQuery: LinkQuery? {
    guard let cursor = selection.cursor, cursor.parent.isTextblock, !cursor.parent.type.code,
      !cursor.marks().contains(where: { $0.type.name == "code" })
    else { return nil }
    var text = "", end = 0
    for child in cursor.parent.content.children {
      if end >= cursor.parentOffset { break }
      if let part = child.text { text += part } else { text = "" }
      end += child.nodeSize
    }
    // On a normal keystroke there is no link to complete. Avoid bridging the
    // paragraph to NSString and running the link pattern in that case.
    guard text.utf8.contains(UInt8(ascii: "[")) else { return nil }
    let before = NSString(string: text), length = before.length - max(0, end - cursor.parentOffset)
    let line = before.substring(to: max(0, length))
    guard let match = line.firstMatch(of: #/(\\*)(\[\[([^\[\]\n]*)\]{0,2})$/#), match.1.count.isMultiple(of: 2) else { return nil }
    return LinkQuery(from: cursor.pos - match.2.utf16.count, to: cursor.pos, text: String(match.3))
  }
}

extension Transaction {
  /// Puts a link to a note in place of a range, and of the closing brackets after it.
  public func insertNoteLink(to id: String, title: String, replacing from: Int, _ to: Int) throws -> Bool {
    let parent = doc.resolve(to).parent, end = min(to + 2, doc.resolve(to).end())
    guard Node.isNoteID(id), parent.isTextblock, !parent.type.code else { return false }
    let closes = end == to + 2 && doc.slice(to, end).content.children.map(\.textContent).joined() == "]]"
    let marks = parent.type.allowedMarks(storedMarks ?? doc.resolve(to).marks())
    let node = schema.nodes["noteReference"]!.create(["noteId": .string(id), "fallbackTitle": .string(title)], marks: marks)
    try replaceWith(from, closes ? end : to, Fragment(node))
    setSelection(.text(doc, from + 1))
    return true
  }
  /// Paste a task as a reference, keeping the title for other devices and deleted tasks.
  public func insertTaskLink(to id: String, title: String) throws -> Bool {
    let start = selection.from, position = doc.resolve(start)
    guard Node.isNoteID(id), position.parent.isTextblock, !position.parent.type.code else { return false }
    let marks = position.parent.type.allowedMarks(storedMarks ?? position.marks()).filter { $0.type.name != "link" }
    let node = schema.nodes["taskReference"]!.create(["taskId": .string(id), "fallbackTitle": .string(title)], marks: marks)
    try replaceWith(start, selection.to, Fragment(node))
    setSelection(.text(doc, start + 1))
    return true
  }
  /// Replaces what was found. The new text looks like the start of the old.
  public func replace(_ matches: [TextMatch], with text: String) throws -> Bool {
    let matches = matches.filter { !$0.isLabel }
    for match in matches.reversed() {
      let marks = doc.resolve(match.from).nodeAfter?.marks ?? []
      try replaceWith(match.from, match.to, text.isEmpty ? .empty : Fragment(schema.text(text, marks)))
    }
    return !matches.isEmpty
  }
  /// Puts other content in place of the whole note.
  public func replaceAll(with content: Node) throws -> Bool {
    try replace(0, doc.content.size, Slice(content.content, 0, 0))
    setSelection(.near(doc, 0))
    return true
  }
  /// Where a place in the note went. With text added right there it stays before it, or moves behind it with 1.
  public func position(_ pos: Int, _ side: Int) -> Int { mapping.map(pos, side) }
  /// Where a place in the note went. Nil when it was removed.
  public func newPosition(_ pos: Int) -> Int? {
    let result = mapping.mapResult(pos)
    return result.deleted ? nil : result.pos
  }
}

extension Node {
  /// The same content for another note. Drawings get IDs of their own, as the current app does.
  public func duplicated() -> Node {
    if type.name == "drawing" {
      return Node(type: type, attrs: attrs.merging(["id": .string(UUID().uuidString.lowercased())]) { $1 }, content: content, marks: marks)
    }
    return content.children.contains { !$0.isText } ? copy(Fragment(content.children.map { $0.duplicated() })) : self
  }
}
