import AppKit
import StashDocument

/// Text that is edited as part of a note: the note itself, or one table cell.
///
/// `NoteEditor` owns the note. This view shows its part as text and turns every native edit into a
/// command on the note, then applies the result back as the smallest possible text change.
/// AppKit never changes the text on its own, except while an input method is composing.
public class BlockTextView: NSTextView, NSTextLayoutManagerDelegate {
  public let editor: NoteEditor
  /// The view of the whole note. Cells send their changes and errors there.
  var root: NoteTextView { preconditionFailure("Subclasses provide the note's view") }
  /// Where this view's content starts in the note.
  var base: Int { 0 }
  /// Closed sections that are shown for now, by where they start.
  var openedSections: Set<Int> { [] }

  private(set) var projection: Projection
  let content = NSTextContentStorage()
  private(set) var isApplying = false
  private(set) var isComposing = false
  private var isEndingComposition = false
  private static let slicePasteboardType = NSPasteboard.PasteboardType("local.upnote2.native.slice")

  init(_ editor: NoteEditor, _ projection: Projection) {
    self.editor = editor
    self.projection = projection
    let layout = NSTextLayoutManager()
    let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
    content.addTextLayoutManager(layout)
    layout.textContainer = container
    isApplying = true
    super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
    layout.delegate = self
    container.lineFragmentPadding = 0
    container.widthTracksTextView = true
    isHorizontallyResizable = false
    maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    isRichText = true
    allowsUndo = false
    usesFontPanel = false
    isContinuousSpellCheckingEnabled = Look.current.checksSpelling
    // The note's own shortcuts handle these, so the system must not change them first.
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    insertionPointColor = Theme.accent
    selectedTextAttributes = [.backgroundColor: Theme.selection]
    self.projection.adoptTables(from: [])
    connectTables()
    content.textStorage!.setAttributedString(self.projection.attributedString(projection.blocks.indices))
    isApplying = false
  }
  required init?(coder: NSCoder) { nil }

  func docPosition(_ location: Int) -> Int { base + projection.docPosition(location) }
  func block(atDoc pos: Int) -> Block { projection.blocks[projection.index(atDoc: pos - base)] }

  public override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became { root.onFocus?() }
    return became
  }

  // MARK: Showing the note

  func show(_ container: Node, cell: CellStyle? = nil) {
    if cell == nil, openedSections.isEmpty,
      let (index, old) = projection.updateOneBlock(container, folds: root.folds, titles: root.referenceTitle) {
      projection.taskAppearance = root.taskAppearance
      let block = projection.blocks[index]
      isApplying = true
      content.performEditingTransaction {
        if let table = block.table {
          if table.update(block.node) { relayout(NSRange(location: block.textStart, length: 1)) }
        } else {
          replace(NSRange(location: old.textStart, length: old.length + 1), with: projection.render(block))
        }
      }
      isApplying = false
      if block.table == nil { didChangeText() }
      return
    }
    var next = Projection(container, cell: cell, opened: openedSections, folds: cell == nil ? root.folds : HeadingFolds(), titles: root.referenceTitle)
    next.taskAppearance = root.taskAppearance
    next.adoptTables(from: projection.blocks)
    let old = projection.blocks, new = next.blocks
    // A table keeps its place in the text while its content changes.
    let same = { (a: Block, b: Block) in
      a.style == b.style && (a.table == nil && b.table == nil ? a.node === b.node : a.table === b.table)
    }
    var start = 0
    while start < min(old.count, new.count), same(old[start], new[start]) { start += 1 }
    var end = 0
    while end < min(old.count, new.count) - start, same(old[old.count - 1 - end], new[new.count - 1 - end]) {
      end += 1
    }
    let from = start < old.count ? old[start].textStart : projection.textLength
    let to = end > 0 ? old[old.count - end].textStart : projection.textLength
    let replacement = next.attributedString(start..<(new.count - end))
    projection = next
    let kept = Set(new.compactMap { $0.table.map(ObjectIdentifier.init) })
    for block in old { if let table = block.table, !kept.contains(ObjectIdentifier(table)) { table.remove() } }
    connectTables()

    let changedText = to > from || replacement.length > 0
    isApplying = true
    content.performEditingTransaction {
      if changedText { replace(NSRange(location: from, length: to - from), with: replacement) }
      for block in new {
        guard let table = block.table, table.update(block.node) else { continue }
        relayout(NSRange(location: block.textStart, length: 1))
      }
    }
    isApplying = false
    if changedText { didChangeText() }
  }
  /// Gives links to notes and tasks their current names.
  public func renameReferences() {
    let storage = content.textStorage!
    storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { attachment, range, _ in
      guard let link = attachment as? InlineAttachment, link.rename(link.node.label(root.referenceTitle), task: link.node.attrs["taskId"]?.string.flatMap { root.taskAppearance?($0) }) else { return }
      relayout(range)
    }
    for index in projection.tables { projection.blocks[index].table?.loadedView?.cellViews.forEach { $0.renameReferences() } }
  }
  private func connectTables() {
    for index in projection.tables {
      let table = projection.blocks[index].table!
      table.owner = self
      table.index = index
    }
  }
  /// Measures an attachment again after its size changed.
  func relayout(_ range: NSRange) {
    let wasApplying = isApplying
    isApplying = true
    content.performEditingTransaction {
      content.textStorage!.edited(.editedAttributes, range: range, changeInLength: 0)
    }
    isApplying = wasApplying
    needsLayout = true
    needsDisplay = true
  }

  /// Replaces only what differs, so typing touches one character and spelling marks stay put.
  private func replace(_ range: NSRange, with new: NSAttributedString) {
    let storage = content.textStorage!
    let old = storage.mutableString, text = new.string as NSString
    let limit = min(range.length, text.length)
    var prefix = 0
    while prefix < limit, old.character(at: range.location + prefix) == text.character(at: prefix) { prefix += 1 }
    var suffix = 0
    while suffix < limit - prefix,
      old.character(at: NSMaxRange(range) - 1 - suffix) == text.character(at: text.length - 1 - suffix)
    { suffix += 1 }
    // Publish text and formatting together. Otherwise AppKit repairs the selection
    // and invalidates the same paragraph between the two halves of the edit.
    storage.beginEditing()
    defer { storage.endEditing() }
    if prefix + suffix != range.length || text.length != range.length {
      storage.replaceCharacters(
        in: NSRange(location: range.location + prefix, length: range.length - prefix - suffix),
        with: new.attributedSubstring(
          from: NSRange(location: prefix, length: text.length - prefix - suffix)))
    }
    new.enumerateAttributes(in: NSRange(location: 0, length: new.length)) { attributes, run, _ in
      let target = NSRange(location: range.location + run.location, length: run.length)
      var location = target.location
      while location < NSMaxRange(target) {
        var current = NSRange()
        let existing = storage.attributes(at: location, longestEffectiveRange: &current, in: target)
        if !(existing as NSDictionary).isEqual(to: attributes) { storage.setAttributes(attributes, range: current) }
        location = NSMaxRange(current)
      }
    }
  }

  /// The innermost view that holds the whole selection.
  func home(of selection: Selection) -> BlockTextView {
    let range = selection.wholeTables
    guard let cell = block(atDoc: range.lowerBound).table?.view.cell(holding: range) else { return self }
    return selection.headCell == cell.base - 1 ? cell : cell.home(of: selection)
  }
  /// Shows the note's selection in this view.
  func displaySelection() {
    let selection = editor.state.selection
    // Selected cells are drawn by their table.
    let range = selection.kind == .cells ? NSRange(location: 0, length: 0) : projection.textRange(selection, base: base)
    setNativeSelection(range)
    insertionPointColor = selection.kind == .cells ? .clear : Theme.accent
    updateTypingAttributes()
  }
  func clearSelection() {
    setNativeSelection(NSRange(location: selectedRange().location, length: 0))
    insertionPointColor = Theme.accent
  }
  private func setNativeSelection(_ range: NSRange) {
    guard selectedRange() != range else { return }
    isApplying = true
    super.setSelectedRanges([NSValue(range: range)], affinity: .downstream, stillSelecting: false)
    isApplying = false
  }
  private func updateTypingAttributes() {
    let selection = editor.state.selection
    let block = block(atDoc: selection.from)
    typingAttributes = Projection.attributes(
      block.style, marks: editor.state.storedMarks ?? (block.isText ? selection.start.marks() : []))
  }

  public func textLayoutManager(
    _ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
    in textElement: NSTextElement
  ) -> NSTextLayoutFragment {
    guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0,
      let style = text.attribute(.block, at: 0, effectiveRange: nil) as? BlockStyle
    else { return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange) }
    return BlockFragment(textElement: textElement, style: style)
  }

  // MARK: Tables and images

  /// Views that sit over the text: tables, and the frame around a selected image.
  func placeSubviews() {
    guard !projection.tables.isEmpty, let layout = textLayoutManager else { return }
    // TextKit can call this several times for one key. Convert the viewport once,
    // instead of asking it to create a text location for every offscreen table.
    let visible = layout.textViewportLayoutController.viewportRange.flatMap { range -> ClosedRange<Int>? in
      let start = layout.documentRange.location
      let first = layout.offset(from: start, to: range.location), last = layout.offset(from: start, to: range.endLocation)
      guard first >= 0, first <= last else { return nil }
      return first...last
    }
    for index in projection.tables {
      let block = projection.blocks[index], table = block.table!
      if visible?.contains(block.textStart) == true || table.holdsFocus, let rect = attachmentRect(at: block.textStart) {
        table.place(in: self, rect)
      } else {
        table.remove()
      }
    }
  }
  public override func layout() {
    super.layout()
    placeSubviews()
  }
  public override func textViewportLayoutControllerDidLayout(_ controller: NSTextViewportLayoutController) {
    super.textViewportLayoutControllerDidLayout(controller)
    placeSubviews()
  }

  /// Where an attachment is drawn, in this view's coordinates.
  func attachmentRect(at location: Int) -> NSRect? {
    guard let layout = textLayoutManager,
      let position = layout.location(layout.documentRange.location, offsetBy: location)
    else { return nil }
    if let end = layout.location(position, offsetBy: 1), let range = NSTextRange(location: position, end: end) {
      layout.ensureLayout(for: range)
    }
    guard let fragment = layout.textLayoutFragment(for: position) else { return nil }
    let frame = fragment.layoutFragmentFrame, origin = textContainerOrigin
    let rect = fragment.frameForTextAttachment(at: position)
    guard !rect.isEmpty else { return nil }
    return rect.offsetBy(dx: origin.x + frame.minX, dy: origin.y + frame.minY)
  }
  func attachment(at point: NSPoint) -> (location: Int, attachment: NSTextAttachment)? {
    let index = characterIndexForInsertion(at: point)
    for location in [index - 1, index] where location >= 0 && location < projection.textLength {
      guard let attachment = content.textStorage!.attribute(.attachment, at: location, effectiveRange: nil)
        as? NSTextAttachment, attachmentRect(at: location)?.contains(point) == true
      else { continue }
      return (location, attachment)
    }
    return nil
  }

  // MARK: Editing

  /// Runs a command on the note. A command that fails leaves the note as it was.
  @discardableResult
  public func perform(_ command: (Transaction) throws -> Bool, requireHandled: Bool = false) -> Bool {
    root.active.finishComposing()
    do {
      return try editor.perform(requireHandled: requireHandled, command)
    } catch {
      report(error)
      return false
    }
  }
  func report(_ error: Error) { root.report(error) }

  private func replaceText(in range: NSRange, with text: String) {
    let from = docPosition(range.location), to = docPosition(NSMaxRange(range))
    perform { edit in
      // A selected block is replaced whole. Its own position is not a place for text.
      if edit.selection.kind != .text, range == selectedRange() {
        if text.isEmpty { return try edit.press(.backspace) }
        try edit.insertText(text)
        return true
      }
      // The selection knows best where it starts and ends, for example around a table.
      if range == selectedRange(), edit.selection.wholeTables == from..<to {
        return try edit.replaceText(edit.selection.from, edit.selection.to, with: text)
      }
      return try edit.replaceText(from, to, with: text)
    }
  }
  private func type(_ text: String, in range: NSRange) {
    let from = docPosition(range.location), to = docPosition(NSMaxRange(range))
    // A selected block is replaced whole, and pasted or dictated lines are not shortcuts.
    if text.isEmpty || text.contains(where: \.isNewline) || (editor.state.selection.kind != .text && range == selectedRange()) {
      return replaceText(in: range, with: text)
    }
    do { try editor.type(text, replacing: from, to) } catch { report(error) }
  }

  public override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings: [String]?) -> Bool {
    if isApplying || isComposing { return super.shouldChangeText(inRanges: ranges, replacementStrings: replacementStrings) }
    guard let replacementStrings else { return false }
    if !root.folds.ranges.isEmpty {
      for range in ranges where range.rangeValue.length > 0 {
        if root.protectFolds(selection: selection(for: range.rangeValue)) { return false }
      }
    }
    for (range, text) in zip(ranges, replacementStrings).reversed() { replaceText(in: range.rangeValue, with: text) }
    return false
  }

  public override func insertText(_ string: Any, replacementRange: NSRange) {
    let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
    if !isEndingComposition && !isComposing && !root.folds.ranges.isEmpty {
      let target = replacementRange.location == NSNotFound ? editor.state.selection : selection(for: replacementRange)
      if root.protectFolds(selection: target) { return }
    }
    if isEndingComposition { return super.insertText(string, replacementRange: replacementRange) }
    if isComposing {
      clearComposition()
      if !text.isEmpty { type(text, in: selectedRange()) }
      return
    }
    type(text, in: replacementRange.location == NSNotFound ? selectedRange() : replacementRange)
  }

  /// Whether the caret's line is the first or last one.
  func isOnEdgeLine(_ direction: Int) -> Bool {
    guard editor.state.selection.isEmpty, let layout = textLayoutManager,
      let caret = layout.location(layout.documentRange.location, offsetBy: selectedRange().location),
      let edge = layout.location(
        layout.documentRange.location, offsetBy: direction < 0 ? 0 : max(0, projection.textLength - 1))
    else { return false }
    let line = { (location: NSTextLocation) -> CGFloat? in
      guard let fragment = layout.textLayoutFragment(for: location) else { return nil }
      let offset = layout.offset(from: fragment.rangeInElement.location, to: location)
      let line = fragment.textLineFragments.first { NSLocationInRange(offset, $0.characterRange) }
      return fragment.layoutFragmentFrame.minY + (line?.typographicBounds.minY ?? 0)
    }
    return line(caret) == line(edge)
  }
  /// The line with the cursor, or with the end of the selection.
  var cursorLine: NSRect? { line(at: NSMaxRange(selectedRange())) }
  /// Where a line of text is, in this view's coordinates.
  func line(at location: Int) -> NSRect? {
    guard let layout = textLayoutManager,
      let caret = layout.location(layout.documentRange.location, offsetBy: location)
    else { return nil }
    // Right after an edit the text around it has no place yet.
    layout.ensureLayout(for: NSTextRange(location: caret))
    guard let fragment = layout.textLayoutFragment(for: caret) else { return nil }
    let offset = layout.offset(from: fragment.rangeInElement.location, to: caret)
    let line = fragment.textLineFragments.first { NSLocationInRange(offset, $0.characterRange) } ?? fragment.textLineFragments.last
    let frame = fragment.layoutFragmentFrame, origin = textContainerOrigin
    guard let bounds = line?.typographicBounds else { return frame.offsetBy(dx: origin.x, dy: origin.y) }
    return bounds.offsetBy(dx: frame.minX + origin.x, dy: frame.minY + origin.y)
  }
  public override func doCommand(by selector: Selector) {
    if editor.state.selection.kind == .cells, NSStringFromSelector(selector).hasPrefix("delete") {
      press(.backspace)
      return
    }
    // AppKit throws an exception here when the text is a single line break (seen in macOS 27.2).
    if selector == #selector(moveDownAndModifySelection(_:)), string == "\u{2028}\n" {
      setSelectedRange(NSRange(location: 0, length: 1))
      return
    }
    if !root.folds.ranges.isEmpty {
      switch selector {
      case #selector(deleteWordBackward(_:)), #selector(deleteToBeginningOfLine(_:)), #selector(deleteToBeginningOfParagraph(_:)):
        if root.protectFolds(-1) { return }
      case #selector(deleteWordForward(_:)), #selector(deleteToEndOfLine(_:)), #selector(deleteToEndOfParagraph(_:)):
        if root.protectFolds(1) { return }
      default: break
      }
    }
    let atBlockStart = editor.state.selection.isEmpty && editor.state.selection.start.parentOffset == 0
    switch selector {
    case #selector(insertNewline(_:)): press(.enter)
    case #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)): press(.shiftEnter)
    case #selector(insertTab(_:)): press(.tab)
    case #selector(insertBacktab(_:)): press(.shiftTab)
    case #selector(deleteBackward(_:)): deleteCharacter(-1)
    case #selector(deleteForward(_:)): deleteCharacter(1)
    case #selector(deleteWordBackward(_:)) where atBlockStart,
      #selector(deleteToBeginningOfLine(_:)) where atBlockStart,
      #selector(deleteToBeginningOfParagraph(_:)) where atBlockStart:
      press(.backspace)
    default:
      let previous = editor.state.selection
      super.doCommand(by: selector)
      if editor.state.selection != previous { root.keepCaretAboveToolbar() }
    }
  }
  @discardableResult
  public func press(_ key: EditorKey) -> Bool {
    root.active.finishComposing()
    if root.handleFoldKey(key) { return true }
    do {
      return try editor.press(key)
    } catch {
      report(error)
      return true
    }
  }
  private func deleteCharacter(_ direction: Int) {
    if !press(direction < 0 ? .backspace : .delete) { perform { try $0.deleteCharacter(direction) } }
  }

  public override func keyDown(with event: NSEvent) {
    if event.keyCode == 36, !isComposing {
      let modifiers = event.modifierFlags.intersection([.shift, .command, .option, .control])
      if modifiers == .shift || modifiers == .command {
        press(modifiers == .shift ? .shiftEnter : .exitBlock)
        return
      }
      // Return follows a link to a note that is selected.
      let selection = editor.state.selection
      if modifiers.isEmpty, selection.to == selection.from + 1, let link = selection.start.nodeAfter, link.referenceID != nil {
        root.open(link, inNewTab: false)
        return
      }
    }
    super.keyDown(with: event)
  }

  @objc public func undo(_ sender: Any?) { travel { try editor.undo() } }
  @objc public func redo(_ sender: Any?) { travel { try editor.redo() } }
  private func travel(_ step: () throws -> Bool) {
    root.active.finishComposing()
    do { _ = try step() } catch { report(error) }
  }
  @objc public func toggleBold(_ sender: Any?) { perform { try $0.toggleMark("bold") } }
  @objc public func toggleItalic(_ sender: Any?) { perform { try $0.toggleMark("italic") } }
  @objc public func toggleUnderline(_ sender: Any?) { perform { try $0.toggleMark("underline") } }

  public override func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(undo(_:)): editor.canUndo
    case #selector(redo(_:)): editor.canRedo
    case #selector(toggleBold(_:)), #selector(toggleItalic(_:)), #selector(toggleUnderline(_:)): true
    default: super.validateMenuItem(item)
    }
  }

  // MARK: Input methods

  // AppKit edits the text itself while a word is being composed. The note only changes once
  // the word is finished, so undo and saving never see half-typed input.

  public override func setMarkedText(_ string: Any, selectedRange selection: NSRange, replacementRange: NSRange) {
    if isEndingComposition {
      return super.setMarkedText(string, selectedRange: selection, replacementRange: replacementRange)
    }
    if !isComposing {
      if root.protectFolds() { return }
      let range = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
      if editor.state.selection.kind == .cells {
        perform { try $0.clearCells() }
      } else if range.length > 0 { replaceText(in: range, with: "") }
      isComposing = true
      super.setMarkedText(
        string, selectedRange: selection, replacementRange: NSRange(location: NSNotFound, length: 0))
    } else {
      super.setMarkedText(string, selectedRange: selection, replacementRange: replacementRange)
    }
    if !hasMarkedText() { clearComposition() }
  }
  public override func unmarkText() {
    if isComposing && !isEndingComposition { commitComposition() } else { super.unmarkText() }
  }
  func finishComposing() { if isComposing { commitComposition() } }
  private func commitComposition() {
    let text = hasMarkedText() ? (string as NSString).substring(with: markedRange()) : ""
    clearComposition()
    if !text.isEmpty { replaceText(in: selectedRange(), with: text) }
  }
  /// Takes unfinished text back out, so the view matches the note again.
  private func clearComposition() {
    isEndingComposition = true
    let none = NSRange(location: NSNotFound, length: 0)
    if hasMarkedText() {
      super.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none)
      super.unmarkText()
    }
    isEndingComposition = false
    isComposing = false
    isApplying = true
    let block = block(atDoc: editor.state.selection.from)
    // Restore the whole block from the note rather than trusting what the input method left.
    let extra = content.textStorage!.length - projection.textLength
    content.performEditingTransaction {
      replace(NSRange(location: block.textStart, length: block.length + 1 + extra), with: projection.render(block))
    }
    isApplying = false
    root.showSelection()
  }

  // MARK: Selection

  public override func setSelectedRanges(
    _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
  ) {
    guard !isApplying, !isComposing, let range = ranges.first?.rangeValue else {
      return super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    }
    root.isSelectingText = stillSelecting
    root.select(selection(for: range))
    let selection = editor.state.selection
    guard root.home(of: selection) === self, selection.kind != .cells else { return root.showSelection() }
    isApplying = true
    super.setSelectedRanges(
      [NSValue(range: projection.textRange(selection, base: base))], affinity: affinity, stillSelecting: stillSelecting)
    isApplying = false
    root.showSelection()
  }

  private func selection(for range: NSRange) -> Selection {
    let doc = editor.state.doc, current = editor.state.selection
    let first = projection.blocks[projection.index(atText: range.location)]
    let from = docPosition(range.location)
    if range.length == 0 || (!first.isText && NSMaxRange(range) <= first.textStart + first.length) {
      if first.isText { return .text(doc, from) }
      // Moving onto a table goes into its first or last cell.
      if first.table != nil, range.length == 0 {
        let start = base + first.docStart, end = start + first.docLength
        return current.head <= start ? .near(doc, start, 1) : .near(doc, end, -1)
      }
      // Moving off a selected block continues past it instead of selecting it again.
      if current.kind == .node, current.from == base + first.docStart, range.length == 0 {
        return from == base + first.docStart ? .near(doc, from, -1) : .near(doc, from, 1)
      }
      return .node(doc, base + first.docStart)
    }
    let last = projection.blocks[projection.index(atText: NSMaxRange(range))]
    let to = docPosition(NSMaxRange(range))
    let start = first.isText ? from : Selection.near(doc, from, 1).from
    let end = last.isText ? to : Selection.near(doc, to, -1).to
    return .text(doc, min(start, end), max(start, end))
  }

  public override func selectionRange(forProposedRange range: NSRange, granularity: NSSelectionGranularity) -> NSRange {
    var result = super.selectionRange(forProposedRange: range, granularity: granularity)
    // A block's line ending is not text, so selecting a paragraph stops before it.
    if granularity == .selectByParagraph, result.length > 0 {
      let last = projection.blocks[projection.index(atText: NSMaxRange(result) - 1)]
      result.length = min(NSMaxRange(result), last.textStart + last.length) - result.location
    }
    return result
  }

  // MARK: Clicking

  public override func flagsChanged(with event: NSEvent) {
    super.flagsChanged(with: event)
    if let window { root.updatePointer(at: window.mouseLocationOutsideOfEventStream, modifiers: event.modifierFlags) }
  }

  public override func mouseDown(with event: NSEvent) {
    if event.clickCount == 1, !event.modifierFlags.contains(.shift), click(at: convert(event.locationInWindow, from: nil), withCommand: event.modifierFlags.contains(.command)) {
      return
    }
    super.mouseDown(with: event)
  }
  private enum ClickTarget {
    case mark(Mark)
    case task(Int, Bool)
    case section(Int, Bool)
    case reference(Int, InlineAttachment)
    case image(Int)
  }

  func pointer(at point: NSPoint, modifiers: NSEvent.ModifierFlags) -> NSCursor {
    // CellTextView handles selection itself and passes an ordinary click.
    let command = self === root && modifiers.contains(.command)
    guard !modifiers.contains(.shift), target(at: point, withCommand: command) != nil else { return .iBeam }
    return .pointingHand
  }

  private func target(at point: NSPoint, withCommand: Bool) -> ClickTarget? {
    if withCommand, let mark = mark(at: point) { return .mark(mark) }
    let origin = textContainerOrigin
    let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    guard let layout = textLayoutManager,
      let fragment = layout.textLayoutFragment(for: CGPoint(x: max(0, local.x), y: local.y)) as? BlockFragment
    else { return nil }
    let frame = fragment.layoutFragmentFrame
    if let marker = fragment.markerRect?.offsetBy(dx: 0, dy: frame.minY).insetBy(dx: -5, dy: -5), marker.contains(local) {
      let start = layout.offset(from: layout.documentRange.location, to: fragment.rangeInElement.location)
      let markerPos = base + projection.blocks[projection.index(atText: start)].markerPos
      switch fragment.style.marker {
      case .task(let done, _): return .task(markerPos, done)
      case .section(let open): return .section(markerPos, open)
      default: break
      }
    }
    guard let (location, attachment) = attachment(at: point) else { return nil }
    if let inline = attachment as? InlineAttachment {
      if inline.node.type.name == "inlineCheckbox" {
        return .task(docPosition(location), inline.node.attrs["checked"]?.bool == true)
      }
      if inline.node.referenceID != nil { return .reference(location, inline) }
    }
    return attachment is ImageAttachment ? .image(location) : nil
  }

  func click(at point: NSPoint, withCommand: Bool = false) -> Bool {
    switch target(at: point, withCommand: withCommand) {
    case .mark(let mark):
      if let tag = mark.attrs["tag"]?.string { root.onOpen?(.tag(tag), false) } else { root.open(mark.attrs["href"]?.string ?? "") }
      return true
    case .task(let position, let done):
      return perform { try $0.setAttributes(at: position, ["checked": .bool(!done), "doing": .bool(false)]) }
    case .section(let position, let open):
      if root.closeAgain(position) { return true }
      return perform { try $0.setAttributes(at: position, ["collapsed": .bool(open)]) }
    case .reference(let location, let link):
      if let id = link.node.attrs["taskId"]?.string, link.task != nil, let rect = attachmentRect(at: location),
        point.x < rect.minX + rect.height, let toggle = root.toggleTask {
        toggle(id)
        return true
      }
      root.open(link.node, inNewTab: withCommand)
      return true
    case .image(let location):
      window?.makeFirstResponder(self)
      root.select(.node(editor.state.doc, docPosition(location)))
      root.showSelection()
      return true
    case nil: return false
    }
  }
  /// The tag or link at a point.
  private func mark(at point: NSPoint) -> Mark? {
    let location = characterIndexForInsertion(at: point)
    guard line(at: location)?.insetBy(dx: -4, dy: -4).contains(point) == true else { return nil }
    let place = editor.state.doc.resolve(docPosition(location))
    for node in [place.nodeAfter, place.nodeBefore] {
      if let mark = node?.marks.first(where: { ["bodyTag", "link"].contains($0.type.name) }) { return mark }
    }
    return nil
  }
  public override func dragSelection(with event: NSEvent, offset: NSSize, slideBack: Bool) -> Bool { false }

  // MARK: Copy and paste

  public override func copy(_ sender: Any?) {
    let selection = editor.state.selection
    guard !selection.isEmpty else { return }
    let slice = editor.state.doc.copySlice(selection)
    let text = Self.plainText(slice, titles: root.referenceTitle)
    let board = NSPasteboard.general
    board.clearContents()
    do {
      board.setData(try slice.json.data(), forType: Self.slicePasteboardType)
    } catch { report(error) }
    board.setString(text, forType: .string)
  }
  /// Text for other apps. Tables become rows with tabs between cells, which spreadsheets understand.
  static func plainText(_ slice: Slice, titles: ReferenceTitle = { _ in nil }) -> String {
    func text(_ node: Node) -> String {
      if let text = node.text { return text }
      if node.referenceID != nil { return node.label(titles) }
      if node.type.name == "hardBreak" { return "\n" }
      if node.type.name == "tableRow" { return node.content.children.map { cellText($0) }.joined(separator: "\t") }
      if node.type.name == "horizontalRule" { return "---" }
      return node.content.children.map(text).joined(separator: node.isTextblock ? "" : "\n")
    }
    func cellText(_ node: Node) -> String { text(node).replacing("\n", with: " ").replacing("\t", with: " ") }
    let nodes = slice.content.children
    if nodes.first?.isCell == true { return nodes.map(cellText).joined(separator: "\t") }
    return nodes.map(text).joined(separator: nodes.first?.isInline == true ? "" : "\n")
  }
  public override func cut(_ sender: Any?) {
    guard !editor.state.selection.isEmpty, !root.protectFolds() else { return }
    copy(sender)
    perform { try $0.press(.backspace) }
  }
  public override func paste(_ sender: Any?) {
    if root.protectFolds() { return }
    editor.closeUndoGroup()
    let board = NSPasteboard.general
    if let data = board.data(forType: Self.slicePasteboardType) {
      do {
        let slice = try Slice(json: JSONValue(data: data))
        perform { try $0.paste(slice) }
      } catch { report(error) }
    } else if case let files = ImageFile.files(on: board), !files.isEmpty {
      insertImages(files)
    } else if let rows = Self.rows(on: board, inTable: editor.state.transaction.isInTable) {
      perform { try $0.pasteRows(rows) }
    } else if board.string(forType: .string) == nil, let image = ImageFile(board) {
      insertImages([.success(image)])
    } else {
      pasteText(from: board, linked: true)
    }
    editor.closeUndoGroup()
  }
  /// Cells copied from a spreadsheet. Inside a table, any text with tabs counts.
  private static func rows(on board: NSPasteboard, inTable: Bool) -> [[String]]? {
    guard let text = board.string(forType: .tabularText) ?? (inTable ? board.string(forType: .string) : nil),
      text.contains("\t")
    else { return nil }
    var lines = text.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
    if lines.last?.isEmpty == true { lines.removeLast() }
    return lines.map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
  }
  public override func pasteAsPlainText(_ sender: Any?) { pasteText(from: .general, linked: false) }
  func pasteText(from board: NSPasteboard, linked: Bool) {
    if root.protectFolds() { return }
    guard let text = board.string(forType: .string), !text.isEmpty else { return }
    let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let note = Node.note(inLink: link), task = Node.task(inLink: link)
    perform { edit in
      if linked, note == nil, task == nil, try edit.linkSelection(to: text) { return true }
      if !edit.selection.isEmpty { _ = try edit.press(.backspace) }
      if let task, let title = root.taskTitle?(task), try edit.insertTaskLink(to: task, title: title) { return true }
      if let note, let title = root.noteTitle?(note),
        try edit.insertNoteLink(to: note, title: title, replacing: edit.selection.from, edit.selection.from)
      {
        return true
      }
      return try linked ? edit.insertLinkedText(text) : edit.insertPlainText(text)
    }
  }
}
