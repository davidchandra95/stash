import Foundation

/// Markdown and typography shortcuts, applied as the last character is typed.
/// Follows the rules of the TipTap editor so both apps turn the same text into the same note.
struct Shortcut {
  /// Characters that can complete the shortcut. Other keystrokes skip the pattern entirely.
  let endings: Set<Character>
  let pattern: NSRegularExpression
  /// Returns false when the shortcut does not apply here.
  let apply: (Transaction, Match) throws -> Bool

  struct Match {
    /// The matched text, including the character that is not in the note yet.
    let text: NSString
    let group: String?
    let groupOffset: Int
    let from: Int
    let to: Int
  }

  private init(_ endings: String, _ pattern: String, _ apply: @escaping (Transaction, Match) throws -> Bool) {
    self.endings = Set(endings)
    self.pattern = try! NSRegularExpression(pattern: pattern + "\\z")
    self.apply = apply
  }

  private static let space = " \n\t\u{A0}"

  static let all: [Shortcut] = {
    var all = typography.map { ending, pattern, replacement in
      Shortcut(ending, pattern) { try $0.replaceShortcut($1, with: replacement) }
    }
    all.append(Shortcut(space, "^(#{1,6})\\s") { try $0.headingShortcut($1) })
    all.append(Shortcut(space, "^([0-9]+)[.)]\\s") { try $0.numberShortcut($1) })
    all.append(Shortcut(space, "^[-+*]\\s") { try $0.listShortcut($1, .bullet) })
    all.append(Shortcut(space, "^\\[([ x/]?)\\]\\s") { try $0.listShortcut($1, .task) })
    all.append(Shortcut(space, "^\\s*>\\s") { edit, match in try edit.quoteShortcut(match) })
    all.append(
      Shortcut(space, "^(?:```|~~~)([a-z]+)?\\s") { edit, match in
        try edit.blockShortcut(match, "codeBlock", match.group.map { ["language": .string($0)] } ?? [:])
      })
    all.append(Shortcut("-" + space, "^(?:---|—-|___\\s|\\*\\*\\*\\s)") { try $0.dividerShortcut($1) })
    let marks = [("bold", "*", 2), ("bold", "_", 2), ("italic", "*", 1), ("italic", "_", 1), ("strike", "~", 2), ("highlight", "=", 2)]
    for (name, sign, count) in marks {
      let fence = String(repeating: sign == "*" ? "\\*" : sign, count: count)
      let pattern = "(?:^|\\s)\(fence)(?!\\s+\(fence))([^\(sign)]+)\(fence)"
      all.append(Shortcut(sign, pattern) { try $0.markShortcut($1, name) })
    }
    all.append(Shortcut("`", "(?<!`)`([^`]+)`") { try $0.markShortcut($1, "code") })
    return all
  }()

  private static let typography: [(String, String, String)] = [
    ("-", "--", "—"), (".", "\\.\\.\\.", "…"),
    ("\"", "(?:^|[\\s{\\[(<'\"\u{2018}\u{201C}])(\")", "“"), ("\"", "\"", "”"),
    ("'", "(?:^|[\\s{\\[(<'\"\u{2018}\u{201C}])(')", "‘"), ("'", "'", "’"),
    ("-", "<-", "←"), (">", "->", "→"), (")", "\\(c\\)", "©"), (")", "\\(tm\\)", "™"), (")", "\\(sm\\)", "℠"),
    (")", "\\(r\\)", "®"), (space, "(?:^|\\s)(1/2)\\s", "½"), ("-", "\\+/-", "±"), ("=", "!=", "≠"),
    ("<", "<<", "«"), (">", ">>", "»"), ("0123456789", "[0-9]+\\s?([*x])\\s?[0-9]+", "×"), ("2", "\\^2", "²"),
    ("3", "\\^3", "³"), (space, "(?:^|\\s)(1/4)\\s", "¼"), (space, "(?:^|\\s)(3/4)\\s", "¾"),
  ]
}

extension Transaction {
  /// Applies the shortcut that typing `text` would complete, if there is one.
  func applyShortcut(_ from: Int, _ to: Int, typing text: String) throws -> Bool {
    guard let ending = text.last else { return false }
    let candidates = Shortcut.all.filter { $0.endings.contains(ending) }
    if candidates.isEmpty { return false }
    let position = doc.resolve(from)
    guard position.parent.isTextblock, !position.parent.type.code,
      (position.nodeBefore ?? position.nodeAfter)?.marks.contains(where: { $0.type.name == "code" }) != true
    else { return false }

    // Inline items take one position, so stand in one character for each. No shortcut may span one.
    let start = max(0, position.parentOffset - 500)
    var before = ""
    for child in position.parent.content.cut(start, position.parentOffset).children {
      before += child.text ?? String(repeating: "\u{FFFC}", count: child.nodeSize)
    }
    let line = (before + text) as NSString
    for shortcut in candidates {
      guard let found = shortcut.pattern.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length))
      else { continue }
      let matched = line.substring(with: found.range) as NSString
      if matched.contains("\u{FFFC}") { continue }
      let group = found.numberOfRanges > 1 ? found.range(at: 1) : NSRange(location: NSNotFound, length: 0)
      let hasGroup = group.location != NSNotFound
      let match = Shortcut.Match(
        text: matched, group: hasGroup ? line.substring(with: group) : nil,
        groupOffset: hasGroup ? group.location - found.range.location : 0,
        from: from - (matched.length - (text as NSString).length), to: to)
      let count = steps.count
      if try shortcut.apply(self, match), steps.count > count { return true }
      if steps.count > count { throw DocumentError.invalidReplacement("A shortcut stopped partway") }
    }
    return false
  }

  fileprivate func replaceShortcut(_ match: Shortcut.Match, with replacement: String) throws -> Bool {
    var text = replacement, start = match.from
    if let group = match.group {
      text += match.text.substring(from: match.groupOffset + (group as NSString).length)
      start += match.groupOffset
      if start > match.to {
        let missing = start - match.to
        text = match.text.substring(with: NSRange(location: match.groupOffset - missing, length: missing)) + text
        start = match.to
      }
    }
    let from = doc.resolve(start)
    let marks = storedMarks ?? (start == match.to ? from.marks() : from.marksAcross(doc.resolve(match.to)) ?? [])
    try replaceRangeWith(start, match.to, schema.text(text).mark(marks))
    return true
  }

  fileprivate func headingShortcut(_ match: Shortcut.Match) throws -> Bool {
    let level = JSONValue.int((match.group! as NSString).length), heading = schema.nodes["heading"]!
    let from = selection.start, parent = from.parent
    if parent.type.name == "paragraph", from.depth >= 2, from.node(from.depth - 1).isListItem,
      from.index(from.depth - 1) == 0
    {
      // A heading cannot be a list item, so the item becomes the heading and keeps its number.
      let numbered = from.node(from.depth - 1).listKind == .number && from.depth == 3
      let item = from.before(from.depth - 1), first = steps.count
      try delete(match.from, match.to)
      try unwrapItem(mapping.slice(first).map(item))
      let block = selection.start
      try setNodeMarkup(
        block.before(), heading,
        heading.ownAttributes(block.parent.attrs).merging(["level": level, "numbered": .bool(numbered)]) { $1 })
      return true
    }
    if parent.type === heading, parent.attrs["numbered"]?.bool == true {
      let pos = from.before()
      try delete(match.from, match.to)
      try setNodeMarkup(pos, heading, parent.attrs.merging(["level": level]) { $1 })
      return true
    }
    return try blockShortcut(match, "heading", ["level": level])
  }

  fileprivate func numberShortcut(_ match: Shortcut.Match) throws -> Bool {
    let from = selection.start
    if from.parent.type.name == "heading", from.depth == 1 {
      if from.parent.attrs["numbered"]?.bool == true { return false }
      let pos = from.before()
      try delete(match.from, match.to)
      try setNodeMarkup(pos, nil, from.parent.attrs.merging(["numbered": .bool(true)]) { $1 })
      return true
    }
    // A number too long to store is ordinary text.
    guard let start = Int(match.group!), start < 1 << 31 else { return false }
    return try listShortcut(match, .number, start: start)
  }

  fileprivate func listShortcut(_ match: Shortcut.Match, _ kind: ListKind, start: Int? = nil) throws -> Bool {
    try delete(match.from, match.to)
    _ = try setListKind(kind, start: start)
    try updateItem(["checked": .bool(match.group == "x"), "doing": .bool(match.group == "/")])
    return true
  }

  fileprivate func quoteShortcut(_ match: Shortcut.Match) throws -> Bool {
    let quote = schema.nodes["blockquote"]!
    guard doc.resolve(match.from).blockRange()?.findWrapping(quote) != nil else { return false }
    try delete(match.from, match.to)
    guard let range = doc.resolve(match.from).blockRange(), let wrapping = range.findWrapping(quote) else {
      throw DocumentError.invalidReplacement("The text cannot become a quote")
    }
    try wrap(range, wrapping)
    if doc.resolve(match.from - 1).nodeBefore?.type === quote, doc.canJoin(match.from - 1) {
      try join(match.from - 1)
    }
    return true
  }

  fileprivate func blockShortcut(_ match: Shortcut.Match, _ name: String, _ attrs: Attrs) throws -> Bool {
    let from = doc.resolve(match.from), type = schema.nodes[name]!
    let index = from.index(from.depth - 1)
    guard from.node(from.depth - 1).canReplaceWith(index, index + 1, type) else { return false }
    try delete(match.from, match.to)
    try setBlockType(match.from, match.from, type, attrs)
    return true
  }

  fileprivate func dividerShortcut(_ match: Shortcut.Match) throws -> Bool {
    let first = steps.count
    try insert(match.from - 1, schema.nodes["horizontalRule"]!.create())
    let moved = mapping.slice(first)
    try delete(moved.map(match.from), moved.map(match.to))
    return true
  }

  fileprivate func markShortcut(_ match: Shortcut.Match, _ name: String) throws -> Bool {
    let type = schema.marks[name]!
    let length = (match.group! as NSString).length
    let spaces = match.text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted).location
    let start = match.from + spaces
    let textStart = match.from + match.groupOffset, textEnd = textStart + length
    var blocked = false
    doc.nodesBetween(match.from, match.to) { node, pos, _, _ in
      if node.isInline, pos + node.nodeSize > textStart,
        node.marks.contains(where: { $0.type !== type && $0.type.excludes(type) })
      {
        blocked = true
      }
      return true
    }
    if blocked { return false }
    if textEnd < match.to { try delete(textEnd, match.to) }
    if textStart > start { try delete(start, textStart) }
    try addMark(start, start + length, type.create())
    storedMarks = (storedMarks ?? selection.headPos.marks()).filter { $0.type !== type }
    return true
  }
}
