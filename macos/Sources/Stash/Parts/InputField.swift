import AppKit
import StashEditor
import SwiftUI

/// Keys a field can hand to its owner before using them itself.
enum FieldKey { case up, down, left, right, submit, escape, tab, deleteBackward, deleteForward }

enum FieldFocus {
  case none, direct, keyboard

  @MainActor static var isTabEvent: Bool {
    guard let event = NSApp.currentEvent else { return false }
    return event.type == .keyDown && event.keyCode == 48
  }
}

/// One line of text that can mark the words it understood. Used wherever a task or search is typed.
struct InputField: NSViewRepresentable {
  @Binding var text: String
  let placeholder: String
  var size: CGFloat = InterfaceType.fieldSize
  var weight = NSFont.Weight.regular
  /// Words to mark, in UTF-16 positions.
  var marks: [NSRange] = []
  var takesFocus = false
  var selectsOnOpen = false
  /// Set to move the cursor, or to nowhere (`leave`) to stop typing. It is cleared once done.
  var cursor: Binding<Int?> = .constant(nil)
  static let leave = -1
  var onCursor: (NSRange) -> Void = { _ in }
  var onFocus: (FieldFocus) -> Void = { _ in }
  /// Returns whether the key was used.
  var onKey: (FieldKey, NSRange) -> Bool = { _, _ in false }

  func makeNSView(context: Context) -> LineScroll {
    let view = LineView(size: size, weight: weight)
    view.owner = self
    view.string = text
    view.setAccessibilityLabel(placeholder)
    if takesFocus { view.focusWhenShown = true }
    return LineScroll(view)
  }
  func updateNSView(_ scroll: LineScroll, context: Context) {
    let view = scroll.line
    view.owner = self
    if view.textColor != Theme.ink { view.textColor = Theme.ink }
    (view.insertionPointColor, view.selectedTextAttributes) = (Theme.accent, [.backgroundColor: Theme.selection])
    // Text that is still being composed belongs to the input method.
    if view.string != text, !view.hasMarkedText() { view.replaceAll(text) }
    if let position = cursor.wrappedValue {
      if position == Self.leave {
        if view.window?.firstResponder === view { view.window?.makeFirstResponder(nil) }
      } else {
        view.placeCursor(position)
        view.window?.makeFirstResponder(view)
      }
      let cursor = cursor
      DispatchQueue.main.async { cursor.wrappedValue = nil }
    }
    view.showMarks()
  }
  func sizeThatFits(_ proposal: ProposedViewSize, nsView: LineScroll, context: Context) -> CGSize? {
    CGSize(width: proposal.width ?? 200, height: nsView.line.lineHeight)
  }
}

/// Moves a line longer than its field sideways, so the cursor stays in sight.
final class LineScroll: NSScrollView {
  let line: LineView
  init(_ line: LineView) {
    self.line = line
    super.init(frame: .zero)
    drawsBackground = false
    (hasHorizontalScroller, hasVerticalScroller) = (false, false)
    (horizontalScrollElasticity, verticalScrollElasticity) = (.none, .none)
    documentView = line
  }
  required init?(coder: NSCoder) { nil }
  override func tile() {
    super.tile()
    line.fit()
    // The field can get narrower while typing.
    if window?.firstResponder === line { line.scrollRangeToVisible(line.selectedRange()) }
  }
  /// The page behind keeps scrolling when the pointer is over the field.
  override func scrollWheel(with event: NSEvent) {
    if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) { super.scrollWheel(with: event) } else { nextResponder?.scrollWheel(with: event) }
  }
}

final class LineView: NSTextView {
  var owner: InputField!
  var focusWhenShown = false
  let lineHeight: CGFloat
  private var isReplacing = false
  private let textFont: NSFont

  init(size: CGFloat, weight: NSFont.Weight) {
    textFont = .interface(size: size, weight: weight)
    lineHeight = ceil(size * 1.5)
    let layout = NSTextLayoutManager()
    let content = NSTextContentStorage()
    content.addTextLayoutManager(layout)
    let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    layout.textContainer = container
    contentStorage = content
    super.init(frame: .zero, textContainer: container)
    drawsBackground = false
    isRichText = false
    allowsUndo = true
    isHorizontallyResizable = false
    isVerticallyResizable = false
    isAutomaticSpellingCorrectionEnabled = false
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    isAutomaticTextReplacementEnabled = false
    font = textFont
    textColor = Theme.ink
    insertionPointColor = Theme.accent
    selectedTextAttributes = [.backgroundColor: Theme.selection]
    let natural = ceil(textFont.ascender - textFont.descender + textFont.leading)
    textContainerInset = NSSize(width: 0, height: max(0, ((lineHeight - natural) / 2).rounded(.down)))
  }
  private let contentStorage: NSTextContentStorage
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  /// When a popover closes and nothing has the cursor, the window looks for a field to put it in.
  /// It must not be one that waits on a page, unless the Tab key was pressed.
  override var canBecomeKeyView: Bool {
    (owner.takesFocus || FieldFocus.isTabEvent || window?.firstResponder is NSText) && super.canBecomeKeyView
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard focusWhenShown, window != nil else { return }
    focusWhenShown = false
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      window?.makeFirstResponder(self)
      if owner.selectsOnOpen { selectAll(nil) } else { setSelectedRange(NSRange(location: (string as NSString).length, length: 0)) }
    }
  }
  override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became {
      // AppKit only reports the direction while moving through the key view loop.
      let direction = window?.keyViewSelectionDirection ?? .directSelection
      let focus: FieldFocus = direction == .directSelection ? .direct : .keyboard
      DispatchQueue.main.async { [weak self] in self?.owner.onFocus(focus) }
    }
    return became
  }
  override func mouseDown(with event: NSEvent) {
    if window?.firstResponder === self { owner.onFocus(.direct) }
    super.mouseDown(with: event)
  }
  override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned {
      needsDisplay = true
      DispatchQueue.main.async { [weak self] in self?.owner.onFocus(.none) }
    }
    return resigned
  }

  // The field keeps its own undo steps, apart from the ones of the open note.
  private let steps = UndoManager()
  override var undoManager: UndoManager? { steps }
  @objc func undo(_ sender: Any?) { steps.undo() }
  @objc func redo(_ sender: Any?) { steps.redo() }
  override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
    switch item.action {
    case #selector(undo(_:)): steps.canUndo
    case #selector(redo(_:)): steps.canRedo
    default: super.validateUserInterfaceItem(item)
    }
  }

  /// As wide as its text, and never narrower than the field.
  func fit() {
    guard let size = enclosingScrollView?.contentSize else { return }
    let text = ceil((string as NSString).size(withAttributes: [.font: textFont]).width) + 2
    let fitting = NSSize(width: max(size.width, text), height: size.height)
    if frame.size != fitting { setFrameSize(fitting) }
  }
  func placeCursor(_ position: Int) {
    isReplacing = true
    setSelectedRange(NSRange(location: min(position, (string as NSString).length), length: 0))
    isReplacing = false
    fit()
    scrollRangeToVisible(selectedRange())
  }
  func replaceAll(_ text: String) {
    let end = selectedRange().location
    isReplacing = true
    let all = NSRange(location: 0, length: (string as NSString).length)
    if text.isEmpty {
      string = ""
      steps.removeAllActions()
    } else if shouldChangeText(in: all, replacementString: text) {
      textStorage?.replaceCharacters(in: all, with: NSAttributedString(string: text, attributes: [.font: textFont, .foregroundColor: Theme.ink]))
      didChangeText()
    }
    isReplacing = false
    placeCursor(end)
    needsDisplay = true
  }
  override func didChangeText() {
    super.didChangeText()
    fit()
    scrollRangeToVisible(selectedRange())
    needsDisplay = true
    guard !isReplacing, !hasMarkedText() else { return }
    owner.text = string
    owner.onCursor(selectedRange())
  }
  override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
    super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    if !isReplacing, owner != nil, string == owner.text { owner.onCursor(selectedRange()) }
  }
  /// Pasted lines become one line.
  override func insertText(_ text: Any, replacementRange: NSRange) {
    let plain = (text as? NSAttributedString)?.string ?? text as? String ?? ""
    super.insertText(plain.split(whereSeparator: \.isNewline).joined(separator: " "), replacementRange: replacementRange)
  }
  override func paste(_ sender: Any?) {
    guard let text = NSPasteboard.general.string(forType: .string) else { return NSSound.beep() }
    insertText(text, replacementRange: selectedRange())
  }

  override func doCommand(by selector: Selector) {
    let keys: [Selector: FieldKey] = [
      #selector(moveLeft(_:)): .left, #selector(moveRight(_:)): .right,
      #selector(moveUp(_:)): .up, #selector(moveDown(_:)): .down, #selector(insertNewline(_:)): .submit,
      #selector(cancelOperation(_:)): .escape, #selector(insertTab(_:)): .tab,
      #selector(deleteBackward(_:)): .deleteBackward, #selector(deleteForward(_:)): .deleteForward,
    ]
    if let key = keys[selector], owner.onKey(key, selectedRange()) { return }
    switch selector {
    case #selector(insertTab(_:)): window?.selectNextKeyView(self)
    case #selector(insertBacktab(_:)): window?.selectPreviousKeyView(self)
    case #selector(insertNewline(_:)), #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)): break
    default: super.doCommand(by: selector)
    }
  }

  private var shownMarks: [NSRange] = []
  private static let markColor = NSColor.adaptive(0xffe0cf, 0x5c3020)
  func showMarks() {
    let length = (string as NSString).length
    let marks = owner.marks.filter { NSMaxRange($0) <= length }
    guard let layout = textLayoutManager, marks != shownMarks || !marks.isEmpty else { return }
    shownMarks = marks
    layout.removeRenderingAttribute(.backgroundColor, for: layout.documentRange)
    let start = layout.documentRange.location
    for mark in marks {
      guard let from = layout.location(start, offsetBy: mark.location), let to = layout.location(from, offsetBy: mark.length),
        let range = NSTextRange(location: from, end: to)
      else { continue }
      layout.addRenderingAttribute(.backgroundColor, value: Self.markColor, for: range)
    }
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard string.isEmpty, !hasMarkedText() else { return }
    (owner.placeholder as NSString).draw(
      at: NSPoint(x: 0, y: textContainerInset.height),
      withAttributes: [.font: textFont, .foregroundColor: Theme.secondary])
  }
}
