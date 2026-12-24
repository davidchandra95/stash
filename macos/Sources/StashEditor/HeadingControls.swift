import AppKit
import StashDocument

extension NoteTextView {
  public func restoreFolds(_ positions: Set<Int>) {
    let old = folds.ranges
    folds = HeadingFolds()
    for position in positions { folds.toggle(position, in: editor.state.doc) }
    if old != folds.ranges { displayFolds() }
  }

  public func toggleHeading(at position: Int) {
    active.finishComposing()
    folds.toggle(position, in: editor.state.doc)
    displayFolds()
    onFoldsChanged?()
  }

  private func displayFolds() {
    let state = editor.state
    if let first = folds.ranges.values.filter({ $0.contains(state.selection.head) || $0.contains(state.selection.anchor) })
      .map(\.lowerBound).min() {
      select(.text(state.doc, first - 1))
    }
    let restoreFocus = (window?.firstResponder as? BlockTextView)?.root === self
    show(state.doc)
    showSelection()
    if restoreFocus { focus() }
    placeFoldButtons()
  }

  func protectFolds(_ direction: Int = 0, selection: Selection? = nil) -> Bool {
    guard folds.protect(selection ?? editor.state.selection, direction: direction) else { return false }
    displayFolds()
    onFoldsChanged?()
    return true
  }

  func handleFoldKey(_ key: EditorKey) -> Bool {
    guard !folds.ranges.isEmpty else { return false }
    switch key {
    case .shiftEnter, .exitBlock: return protectFolds()
    case .backspace: return protectFolds(-1)
    case .delete: return protectFolds(1)
    case .enter:
      if protectFolds() { return true }
      let state = editor.state, place = state.selection.start
      guard state.selection.isEmpty, place.depth == 1, place.parentOffset == place.parent.content.size,
        let section = folds.ranges[place.before()] else { return false }
      editor.closeUndoGroup()
      defer { editor.closeUndoGroup() }
      return perform { try $0.insertSiblingHeading(at: section.upperBound, level: place.parent.attrs["level"]?.int ?? 1) }
    default: return false
    }
  }

  /// Only the hovered heading and visible collapsed headings need a control.
  public func hoverHeading(at position: Int?) {
    guard position != hoveredHeading else { return }
    hoveredHeading = position
    placeFoldButtons()
  }

  func placeFoldButtons() {
    guard !foldButtons.isEmpty || !folds.ranges.isEmpty || hoveredHeading != nil,
      let layout = textLayoutManager else { return }
    var wanted = Set(folds.ranges.keys)
    if let hoveredHeading { wanted.insert(hoveredHeading) }
    var showing = Set<Int>()
    for pos in wanted {
      let block = projection.blocks[projection.index(atDoc: pos + 1)]
      guard block.docStart == pos + 1, block.node.type.name == "heading",
        let location = layout.location(layout.documentRange.location, offsetBy: block.textStart),
        let fragment = layout.textLayoutFragment(for: location),
        let line = fragment.textLineFragments.first else { continue }
      let origin = textContainerOrigin
      let y = origin.y + fragment.layoutFragmentFrame.minY + line.typographicBounds.minY + line.glyphOrigin.y
        - Projection.fontSize(block.style) * 0.36
      guard y >= visibleRect.minY - 12, y <= visibleRect.maxY + 12 else { continue }
      showing.insert(pos)
      let button = foldButtons[pos] ?? FoldButton(self, pos)
      button.folded = folds.ranges[pos] != nil
      let frame = NSRect(x: origin.x - 21, y: (y - 11).rounded(), width: 20, height: 22)
      if frame != button.frame { button.frame = frame }
      if button.superview == nil { addSubview(button) }
      foldButtons[pos] = button
    }
    for pos in foldButtons.keys where !showing.contains(pos) { foldButtons.removeValue(forKey: pos)?.removeFromSuperview() }
  }
}

final class FoldButton: NSButton {
  override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

  private weak var note: NoteTextView?
  private let position: Int
  var folded = false {
    didSet {
      guard oldValue != folded else { return }
      label()
      needsDisplay = true
    }
  }
  private var hovered = false
  init(_ note: NoteTextView, _ position: Int) {
    self.note = note
    self.position = position
    super.init(frame: .zero)
    title = ""
    isBordered = false
    target = self
    action = #selector(toggle)
    label()
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow], owner: self))
  }
  required init?(coder: NSCoder) { nil }
  private func label() {
    toolTip = folded ? "Expand heading" : "Fold heading"
    setAccessibilityLabel(toolTip)
  }
  @objc private func toggle() { note?.toggleHeading(at: position) }
  override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
  override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath()
    let points: [NSPoint] = folded ? [.init(x: 8, y: 7), .init(x: 12, y: 11), .init(x: 8, y: 15)]
      : [.init(x: 6, y: 9), .init(x: 10, y: 13), .init(x: 14, y: 9)]
    path.move(to: points[0])
    path.line(to: points[1])
    path.line(to: points[2])
    path.lineWidth = 1.8
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    (hovered ? Theme.accent : Theme.secondary).setStroke()
    path.stroke()
  }
  override var isFlipped: Bool { true }
}
