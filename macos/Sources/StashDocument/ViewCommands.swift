import Foundation

/// Changes that start in the view: typed text, paste, and clicks on checkboxes and sections.
extension Transaction {
  /// Replaces a range the way typing does, keeping nearby formatting.
  public func replaceText(_ from: Int, _ to: Int, with text: String) throws -> Bool {
    // Moving the selection forgets formatting chosen for the next typed text.
    if selection.kind != .text || selection.from != from || selection.to != to {
      setSelection(.text(doc, from, to))
    }
    if text.isEmpty { return try press(.backspace) }
    if text.contains(where: \.isNewline) { return try insertPlainText(text) }
    try insertText(text)
    return true
  }

  /// Makes the selected words a link when an address is pasted over them.
  public func linkSelection(to text: String) throws -> Bool {
    guard selection.kind == .text, !selection.isEmpty, selection.start.sameParent(selection.end), !selection.start.parent.type.code,
      let href = Address.href(text.trimmingCharacters(in: .whitespacesAndNewlines))
    else { return false }
    try addMark(selection.from, selection.to, schema.marks["link"]!.create(["href": .string(href)]))
    return docChanged
  }
  /// Inserts text from another app and links the addresses in it.
  public func insertLinkedText(_ text: String) throws -> Bool {
    let start = selection.from
    guard try insertPlainText(text) else { return false }
    try linkAddresses(from: start, to: selection.head)
    return true
  }
  /// Inserts text from another app. Each line becomes a block, or a line of code.
  public func insertPlainText(_ text: String) throws -> Bool {
    if selection.headPos.parent.type.code, selection.headPos.sameParent(selection.anchorPos) {
      try insertText(text.replacing("\r\n", with: "\n").replacing("\r", with: "\n"))
      return true
    }
    for (index, line) in text.split(whereSeparator: \.isNewline).enumerated() {
      if index > 0, try !(splitListItem() || splitBlock()) { return true }
      try insertText(String(line))
    }
    return true
  }

  public func paste(_ slice: Slice) throws -> Bool {
    if try pasteIntoTable(slice) { return true }
    let count = steps.count
    var last = slice.content.last
    var parent: Node?
    for _ in 0..<slice.openEnd {
      parent = last
      last = last?.lastChild
    }
    let range = selection.wholeTables
    try replaceRange(range.lowerBound, range.upperBound, slice)
    selectInsertionEnd(count, last?.isInline ?? parent?.isTextblock ?? false ? -1 : 1)
    return true
  }

  /// Pastes rows of text, such as cells from a spreadsheet. Outside a table they become a new one.
  public func pasteRows(_ rows: [[String]]) throws -> Bool {
    let type = { self.schema.nodes[$0]! }
    let content = rows.map { row in
      type("tableRow").create(
        nil,
        Fragment(
          row.map { text in
            let text = text.isEmpty ? Fragment.empty : Fragment(schema.text(text))
            return type("tableCell").create(nil, Fragment(type("paragraph").create(nil, text)))
          }))
    }
    if isInTable { return try pasteIntoTable(Slice(Fragment(content), 0, 0)) }
    // Rows of different lengths are filled up when the edit is finished.
    try replaceSelection(with: type("table").create(nil, Fragment(content)), inheritMarks: false)
    return true
  }

  /// Adds a divider and continues writing below it.
  public func insertDivider() throws -> Bool {
    guard selection.kind == .cells || !selection.headPos.parent.type.code else { return false }
    try replaceSelection(with: schema.nodes["horizontalRule"]!.create(), inheritMarks: false)
    return true
  }

  /// Adds images at a position, or in place of the selection.
  public func insertImages(_ images: [(src: String, name: String)], at pos: Int? = nil) throws -> Bool {
    if let pos { setSelection(.near(doc, pos)) }
    let type = schema.nodes["image"]!
    guard selection.kind == .cells || !selection.headPos.parent.type.code else { return false }
    for image in images {
      if selection.kind == .node, selection.node?.type === type, let end = Optional(selection.to) {
        setSelection(.text(doc, end))
      }
      try replaceSelection(
        with: type.create(["src": .string(image.src), "alt": .string(image.name), "width": .int(360)]),
        inheritMarks: false)
    }
    return true
  }

  /// Changes attributes of the block or inline item at a position.
  public func setAttributes(at pos: Int, _ attrs: Attrs) throws -> Bool {
    guard let node = doc.nodeAt(pos), !node.isText else { return false }
    let selection = selection
    try setNodeMarkup(pos, nil, node.attrs.merging(attrs) { $1 })
    // Replacing an inline item in place must not move the caret.
    if node.isLeaf {
      setSelection(
        selection.kind == .node && selection.from == pos
          ? .node(doc, pos) : .text(doc, selection.anchor, selection.head))
    }
    return true
  }
}

extension Selection {
  /// The closest place the caret can go.
  public static func near(_ doc: Node, _ pos: Int, _ direction: Int = 1) -> Selection {
    near(doc.resolve(min(max(pos, 0), doc.content.size)), direction)
  }
}

extension Node {
  public func copySlice(_ from: Int, _ to: Int) -> Slice { slice(from, to) }
  public func copySlice(_ selection: Selection) -> Slice {
    let range = selection.wholeTables
    return selection.cells.map { $0.slice() } ?? slice(range.lowerBound, range.upperBound)
  }
}

extension Slice {
  public var json: JSONValue {
    .object([
      "content": .array(content.children.map(\.json)), "openStart": .int(openStart), "openEnd": .int(openEnd),
    ])
  }
  public init(json: JSONValue, schema: Schema = .notes) throws {
    let nodes = try (json["content"]?.array ?? []).map { try Node(json: $0, schema: schema) }
    self.init(Fragment(nodes), json["openStart"]?.int ?? 0, json["openEnd"]?.int ?? 0)
  }
}
