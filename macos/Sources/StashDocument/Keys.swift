import Foundation

public enum EditorKey: String { case enter, shiftEnter, exitBlock, backspace, delete, tab, shiftTab }

/// What each editing key does. The first command that applies wins, in the TipTap editor's order.
extension Transaction {
  /// Returns false when the key should fall back to deleting one character, or do nothing.
  public func press(_ key: EditorKey) throws -> Bool {
    switch key {
    case .enter: try enter()
    case .shiftEnter: try insertHardBreak()
    case .exitBlock: try exitBlock()
    case .backspace: try backspace()
    case .delete: try forwardDelete()
    case .tab: try tab()
    case .shiftTab: try shiftTab()
    }
  }

  private var paragraph: Node { schema.nodes["paragraph"]!.create() }
  private func insertParagraph(_ pos: Int) throws {
    try insert(pos, paragraph)
    setSelection(.text(doc, pos + 1))
  }

  // MARK: Enter

  private func enter() throws -> Bool {
    if try newlineInCode() || enterInSection() || enterAfterHeading() { return true }
    let from = selection.start
    if selection.isEmpty, from.parent.type.name == "paragraph", from.parent.content.size == 0, from.depth > 1,
      from.node(from.depth - 1).type.name == "blockquote",
      from.index(from.depth - 1) == from.node(from.depth - 1).childCount - 1
    {
      return try liftSelection()
    }
    return try enterInList() || newlineInCode() || createParagraphNear() || liftEmptyBlock() || splitBlock()
  }

  /// In a collapsible section, Enter on the title opens it and an empty last line leaves it.
  private func enterInSection() throws -> Bool {
    let from = selection.start
    guard selection.isEmpty else { return false }
    for depth in stride(from: from.depth - 1, to: 0, by: -1) {
      let name = from.node(depth).type.name
      if name == "collapsibleBody" { break }
      guard name == "collapsibleHeader" else { continue }
      let section = from.node(depth - 1), pos = from.before(depth - 1)
      try setNodeMarkup(pos, nil, section.attrs.merging(["collapsed": .bool(false)]) { $1 })
      setSelection(.near(doc.resolve(pos + section.child(0).nodeSize + 2)))
      return true
    }
    guard from.depth > 2, from.parent.type.name == "paragraph", from.parent.content.size == 0 else {
      return false
    }
    let body = from.node(from.depth - 1)
    guard body.type.name == "collapsibleBody", from.index(from.depth - 1) == body.childCount - 1 else {
      return false
    }
    let first = steps.count
    if body.childCount > 1 { try delete(from.before(), from.after()) }
    try insertParagraph(mapping.slice(first).map(from.after(from.depth - 2)))
    return true
  }

  /// Enter at the end of a heading continues with normal text.
  private func enterAfterHeading() throws -> Bool {
    let from = selection.start, to = selection.end
    guard from.sameParent(to), from.parent.type.name == "heading" else { return false }
    for depth in stride(from: from.depth - 1, to: 0, by: -1) {
      if from.node(depth).type.name == "collapsibleHeader" { return false }
      if from.node(depth).type.name == "collapsibleBody" { break }
    }
    let tail = to.parent.content.cut(to.parentOffset)
    guard tail.children.allSatisfy({ $0.text?.allSatisfy(\.isWhitespace) == true }) else { return false }
    let first = steps.count
    if from.pos < to.end() { try delete(from.pos, to.end()) }
    try insertParagraph(mapping.slice(first).map(from.after()))
    return true
  }

  /// Leaves the innermost code block, quote or section.
  private func exitBlock() throws -> Bool {
    let from = selection.start
    for depth in stride(from: from.depth, to: 0, by: -1)
    where ["codeBlock", "blockquote", "collapsible"].contains(from.node(depth).type.name) {
      try insertParagraph(from.after(depth))
      return true
    }
    return false
  }

  // MARK: Deleting

  /// Turns a numbered heading or a new code block back into plain writing.
  func backspaceBlockStyle() throws -> Bool {
    let from = selection.start
    if selection.isEmpty, from.parentOffset == 0, from.parent.type.name == "heading",
      from.parent.attrs["numbered"]?.bool == true
    {
      try setNodeMarkup(
        from.before(), nil,
        from.parent.attrs.merging(["numbered": .bool(false), "numberStart": .null]) { $1 })
      return true
    }
    if selection.isEmpty, from.parent.type.name == "codeBlock", from.pos == 1 || from.parent.content.size == 0 {
      try clearNodes()
      return true
    }
    return false
  }
  private func backspace() throws -> Bool {
    try deleteCells() || backspaceBlockStyle() || backspaceInList() || backspaceAroundQuote() || clearFirstBlock() || deleteSelectionIfAny() || joinBackward()
      || selectNode(-1)
  }
  private func backspaceAroundQuote() throws -> Bool {
    let from = selection.start
    guard selection.isEmpty, from.parentOffset == 0, from.depth > 0 else { return false }
    let parent = from.node(from.depth - 1), index = from.index(from.depth - 1)
    if index == 0 { return false }
    if parent.type.name == "blockquote" { return try liftSelection() }
    let previous = parent.child(index - 1)
    guard previous.type.name == "blockquote", previous.lastChild?.isTextblock == true else { return false }
    let target = from.before() - 2, content = from.parent.content
    try replace(target, from.after(), Slice(content, 0, 0))
    setSelection(.text(doc, target + content.size))
    return true
  }
  /// An empty heading or list at the very start becomes a plain paragraph.
  private func clearFirstBlock() throws -> Bool {
    let anchor = selection.anchorPos
    let outer = anchor.parent.isTextblock && anchor.pos > 0 ? doc.resolve(anchor.pos - 1) : anchor
    let atStart =
      outer.parent.type.isolating && outer.parent.childCount == 1
      ? anchor.parentOffset == 0 : Selection.atStart(doc).from == anchor.pos
    guard selection.isEmpty, anchor.parent.isTextblock, anchor.parent.textContent.isEmpty, atStart,
      anchor.parent.type.name != "paragraph"
    else { return false }
    try clearNodes()
    return true
  }
  private func forwardDelete() throws -> Bool {
    try deleteCells() || deleteInList() || deleteSelectionIfAny() || deleteCurrentNode() || joinForward() || selectNode(1)
  }

  /// Deletes one visible character, however many units it takes to store.
  public func deleteCharacter(_ direction: Int) throws -> Bool {
    guard let cursor = selection.cursor,
      let node = direction < 0 ? cursor.nodeBefore : cursor.nodeAfter
    else { return false }
    var size = node.nodeSize
    if let text = node.text, let character = direction < 0 ? text.last : text.first {
      size = character.utf16.count
    }
    try delete(cursor.pos - (direction < 0 ? size : 0), cursor.pos + (direction < 0 ? 0 : size))
    return true
  }

  // MARK: Tab

  private func tab() throws -> Bool {
    if isActive("codeBlock") { return try indentCode() }
    if isActive("table") {
      return try moveToCell(1) || addRowAndEnter()
    }
    if isActive("mixedListItem") {
      _ = try sinkListItem()
      return true
    }
    try insertText("\t")
    return true
  }
  private func shiftTab() throws -> Bool {
    if isActive("codeBlock") { return try outdentCode() }
    if isActive("table") {
      _ = moveToCell(-1)
      return true
    }
    if isActive("mixedListItem") { return try liftListItem() }
    let from = selection.start
    if from.nodeBefore?.text?.hasSuffix("\t") == true { try delete(from.pos - 1, from.pos) }
    return true
  }

  private func codeLines() -> (base: Int, text: NSString, starts: [Int])? {
    let from = selection.start, to = selection.end
    guard from.parent.type.code, from.sameParent(to) else { return nil }
    let text = from.parent.textContent as NSString
    let before = text.range(
      of: "\n", options: .backwards, range: NSRange(location: 0, length: from.parentOffset))
    let start = before.location == NSNotFound ? 0 : before.location + 1
    var starts = [start]
    if start < to.parentOffset {
      for index in start..<to.parentOffset where text.character(at: index) == 10 && index + 1 < to.parentOffset {
        starts.append(index + 1)
      }
    }
    return (from.start(), text, starts)
  }
  private func indentCode() throws -> Bool {
    guard let lines = codeLines() else { return false }
    if selection.isEmpty {
      try insertText("\t")
      return true
    }
    for start in lines.starts.reversed() {
      let pos = lines.base + start
      try replaceWith(pos, pos, Fragment(schema.text("\t")))
    }
    return true
  }
  private func outdentCode() throws -> Bool {
    guard let lines = codeLines() else { return false }
    for start in lines.starts.reversed() {
      let indent = lines.text.range(
        of: "^(\t| {1,4})", options: .regularExpression,
        range: NSRange(location: start, length: lines.text.length - start))
      if indent.location != NSNotFound {
        try delete(lines.base + start, lines.base + start + indent.length)
      }
    }
    return true
  }
}
