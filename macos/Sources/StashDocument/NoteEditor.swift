import Foundation

/// Holds one open note. Every change goes through here, so undo and the note's rules always apply.
public final class NoteEditor {
  public private(set) var state: EditorState
  private var history = History()
  /// Whether typing Markdown formats the note.
  public var usesShortcuts = true
  /// The shortcut just applied. Backspace right after it brings the typed characters back.
  private var lastShortcut: (edit: Transaction, from: Int, to: Int, text: String)?
  /// True while typed text is put in, so that a list of tags can tell it from pasted text.
  public private(set) var isTyping = false
  /// Called after each change with the edits that were applied, in order.
  public var onChange: ((_ transactions: [Transaction]) -> Void)?

  public init(_ doc: Node) throws {
    try doc.check()
    state = EditorState(doc: doc)
    // A damaged table is made rectangular before anything tries to show or edit it.
    state = try repairTables(state, changedFrom: nil).last?.state ?? state
    state = try finish(state.transaction).last?.state ?? state
    let tags = state.transaction
    try tags.removeBrokenTags()
    state = tags.state
  }

  public var canUndo: Bool { history.canUndo }
  public var canRedo: Bool { history.canRedo }
  public func closeUndoGroup() { history.close() }

  public func select(_ anchor: Int, _ head: Int? = nil) {
    select(.text(state.doc, anchor, head))
  }
  /// The closest place to a position, which may be outside of the document.
  public func placeCursor(near position: Int) { select(.near(state.doc.resolve(min(max(0, position), state.doc.content.size)))) }
  public func select(_ selection: Selection) {
    let transaction = state.transaction
    transaction.setSelection(selection.normalized(in: state.doc) ?? selection)
    lastShortcut = nil
    state = transaction.state
    onChange?([transaction])
  }

  /// Runs a command and records it as one undoable change. Nothing changes if it throws.
  @discardableResult
  public func perform(at time: Date = Date(), requireHandled: Bool = false, _ command: (Transaction) throws -> Bool) throws -> Bool {
    let transaction = state.transaction
    let handled = try command(transaction)
    if requireHandled && !handled { return false }
    try apply(transaction, at: time)
    return handled
  }

  /// Types text over a range, applying Markdown shortcuts such as `- ` and `**bold**`.
  @discardableResult
  public func type(_ text: String, replacing from: Int, _ to: Int, at time: Date = Date()) throws -> Bool {
    isTyping = true
    defer { isTyping = false }
    // A `#word` stays as it is typed, even with signs that would format other text.
    let isTag = state.selection.isEmpty && !text.utf16.contains(where: isSpace) && state.tagQuery(typing: text, at: state.doc.resolve(from), to: to) != nil
    if !isTag, try applyShortcut(text, from, to, at: time) { return true }
    return try perform(at: time) { try $0.replaceText(from, to, with: text) }
  }
  @discardableResult
  public func press(_ key: EditorKey, at time: Date = Date()) throws -> Bool {
    if key == .enter, let cursor = state.selection.cursor, !(cursor.depth > 1 && cursor.node(cursor.depth - 1).isListItem),
      try applyShortcut("\n", cursor.pos, cursor.pos, at: time)
    {
      return true
    }
    if key == .backspace, let last = lastShortcut {
      return try perform(at: time) { edit in
        if try edit.backspaceBlockStyle() { return true }
        for index in last.edit.steps.indices.reversed() {
          try edit.step(last.edit.steps[index].inverted(last.edit.docs[index]))
        }
        let marks = edit.doc.resolve(last.from).marks()
        try edit.replaceWith(last.from, last.to, Fragment(edit.schema.text(last.text).mark(marks)))
        return true
      }
    }
    return try perform(at: time) { try $0.press(key) }
  }
  private func applyShortcut(_ text: String, _ from: Int, _ to: Int, at time: Date) throws -> Bool {
    guard usesShortcuts else { return false }
    let edit = state.transaction
    do {
      guard try edit.applyShortcut(from, to, typing: text) else { return false }
      try edit.doc.check()
    } catch is DocumentError {
      // The result does not fit at this place in the note, so the characters stay ordinary text.
      return false
    }
    let applied = try apply(edit, at: time)
    if applied == 1, text != "\n" { lastShortcut = (edit, from, to, text) }
    return true
  }

  /// Returns how many edits were applied, counting follow-ups.
  @discardableResult
  private func apply(_ transaction: Transaction, at time: Date) throws -> Int {
    let applied = try finish(transaction)
    var history = history
    // Undo should always change something visible, so edits that end where they began are skipped.
    if applied.last!.doc != state.doc {
      for (index, item) in applied.enumerated() { try history.record(item, appended: index > 0, at: time) }
    }
    self.history = history
    if transaction.docChanged || transaction.selectionSet { lastShortcut = nil }
    state = applied.last!.state
    onChange?(applied)
    return applied.count
  }

  /// Adds the follow-up edits that keep a note well formed.
  private func finish(_ transaction: Transaction) throws -> [Transaction] {
    var applied = [transaction]
    let before = transaction.original
    if transaction.docChanged {
      let tags = transaction.state.transaction
      try tags.removeChangedTags(after: transaction)
      if tags.docChanged { applied.append(tags) }
      let links = applied.last!.state.transaction
      try links.linkAddresses(after: transaction)
      if links.docChanged { applied.append(links) }
    }
    // There is always a paragraph to continue writing in.
    if let last = applied.last!.doc.lastChild, last.type.name != "paragraph" {
      let trailing = applied.last!.state.transaction
      try trailing.insert(trailing.doc.content.size, trailing.schema.nodes["paragraph"]!.create())
      applied.append(trailing)
    }
    if applied.last!.doc != before.doc && !before.selection.isEmpty
      && before.selection.from == Selection.atStart(before.doc).from
      && before.selection.to == Selection.atEnd(before.doc).to && Self.isEmpty(transaction.doc)
    {
      // Deleting everything leaves a plain paragraph, not an empty heading or list.
      let clear = applied.last!.state.transaction
      try clear.clearNodes()
      if clear.docChanged { applied.append(clear) }
    }
    if applied.last!.doc !== before.doc {
      applied += try repairTables(applied.last!.state, changedFrom: before.doc)
    }
    let selection = applied.last!.selection
    if let normalized = selection.normalized(in: applied.last!.doc) { applied.last!.setSelection(normalized) }
    return applied
  }
  /// Filling a gap in a table can move other cells, so this goes on until nothing is left to repair.
  private func repairTables(_ state: EditorState, changedFrom before: Node?) throws -> [Transaction] {
    var applied: [Transaction] = []
    var state = state, before = before
    while applied.count < 10 {
      let repair = state.transaction
      try repair.repairTables(changedFrom: before)
      if !repair.docChanged { break }
      applied.append(repair)
      before = state.doc
      state = repair.state
    }
    return applied
  }
  private static func isEmpty(_ node: Node) -> Bool {
    !node.isText && !node.isAtom && node.content.children.allSatisfy(isEmpty)
  }

  @discardableResult public func undo() throws -> Bool {
    try replay { history, state in try history.undo(state) }
  }
  @discardableResult public func redo() throws -> Bool {
    try replay { history, state in try history.redo(state) }
  }
  private func replay(_ step: (inout History, EditorState) throws -> Transaction?) throws -> Bool {
    var history = history
    guard let transaction = try step(&history, state) else { return false }
    self.history = history
    lastShortcut = nil
    state = transaction.state
    onChange?([transaction])
    return true
  }
}
