import AppKit
import OSLog
import StashDocument

/// The native writing surface for one note, with its title on top.
public final class NoteTextView: BlockTextView {
  public internal(set) var isSelectingText = false
  /// Called after every change, for toolbar state and saving.
  public var onUpdate: (() -> Void)?
  public var onError: ((String) -> Void)?
  public var onTitleChange: ((String) -> Void)?

  /// Follows a link: to a note or task, or an address.
  public enum Link: Equatable { case note(String), task(String), tag(String), address(URL), pdf(String) }
  public var onOpen: ((_ link: Link, _ inNewTab: Bool) -> Void)?
  /// Called when the cursor comes into the note or one of its tables.
  public var onFocus: (() -> Void)?
  /// Gets a key's command first, for a list that floats over the text. Returns whether it used it.
  public var onKey: ((Selector) -> Bool)?
  /// What a note is called now. Nil when there is no such note.
  public var noteTitle: ((String) -> String?)? { didSet { renameReferences() } }
  public var taskAppearance: ((String) -> TaskAppearance?)? { didSet { renameReferences() } }
  public var toggleTask: ((String) -> Void)?
  public var taskTitle: ((String) -> String?)? { didSet { renameReferences() } }
  var referenceTitle: ReferenceTitle {
    { [weak self] node in
      guard let id = node.referenceID else { return nil }
      return node.type.name == "noteReference" ? self?.noteTitle?(id) : self?.taskTitle?(id)
    }
  }

  public internal(set) var folds = HeadingFolds()
  public var onFoldsChanged: (() -> Void)?
  var hoveredHeading: Int?
  var foldButtons: [Int: FoldButton] = [:]
  private var opened: Set<Int> = []
  override var openedSections: Set<Int> { opened }

  /// Called when what was found changes.
  public var onFind: (() -> Void)?
  public private(set) var matches: [TextMatch] = []
  public private(set) var currentMatch: Int?
  private var query = ""
  private var searching: Task<Void, Never>?
  private var followsCursor = true
  /// The floating controls cover part of the scroll view, even when faded.
  public var toolbarInset: CGFloat = 0
  public var writingRect: NSRect {
    var page = visibleRect
    page.size.height = max(0, page.height - toolbarInset)
    return page
  }

  public let titleField = TitleField()
  public var metadata: NSView? {
    didSet {
      oldValue?.removeFromSuperview()
      if let metadata { addSubview(metadata) }
      updateInsets()
    }
  }
  private var titleBottom: CGFloat { titleField.frame.maxY + (metadata == nil ? 12 : 48) }
  private var topInset: CGFloat = 0
  /// Room below the last line: to click in, and for it to get to the middle of a typewriter.
  private var bottomInset: CGFloat { Look.current.isTypewriter ? 600 : 220 }
  private static let log = Logger(subsystem: "local.upnote2.native", category: "editor")

  override var root: NoteTextView { self }
  /// The view that shows the selection: this one, or a table cell.
  private weak var activeView: BlockTextView?
  var active: BlockTextView { activeView ?? self }
  private weak var selectedTable: TableView?
  private let imageFrame = ImageFrame()

  public init(_ editor: NoteEditor) {
    editor.usesShortcuts = Look.current.usesShortcuts
    super.init(editor, Projection(editor.state.doc))
    isVerticallyResizable = true
    autoresizingMask = [.width]
    backgroundColor = Theme.background
    registerForDraggedTypes([.fileURL, .png, .tiff, .string])
    titleField.delegate = self
    addSubview(titleField)
    updateInsets()
    showSelection()
    editor.onChange = { [weak self] in self?.noteChanged($0) }
  }
  required init?(coder: NSCoder) { nil }

  // MARK: Showing changes

  private func noteChanged(_ edits: [Transaction]) {
    let changed = projection.container !== editor.state.doc
    if changed {
      hoveredHeading = nil
      follow(edits)
      if !folds.ranges.isEmpty {
        folds.follow(edits, in: editor.state.doc)
        if folds.reveal(editor.state.selection.head) || folds.ranges.isEmpty { onFoldsChanged?() }
      }
      show(editor.state.doc)
    } else if folds.reveal(editor.state.selection.head) {
      show(editor.state.doc)
      onFoldsChanged?()
    }
    showSelection()
    if changed, followsCursor { showCursor() }
  }
  /// Moves what is marked in the note along with its text.
  private func follow(_ edits: [Transaction]) {
    let doc = editor.state.doc
    if !opened.isEmpty {
      opened = Set(opened.compactMap { place in edits.reduce(place) { pos, edit in pos.flatMap(edit.newPosition) } })
        .filter { doc.nodeAt($0)?.attrs["collapsed"]?.bool == true }
    }
    guard !query.isEmpty else { return }
    let current = currentMatch.map { matches[$0].from }
    matches = matches.compactMap { match in
      let ends = edits.reduce((match.from, match.to)) { ends, edit in (edit.position(ends.0, 1), edit.position(ends.1, -1)) }
      return ends.1 > ends.0 ? TextMatch(from: ends.0, to: ends.1, isLabel: match.isLabel) : nil
    }
    currentMatch = current.flatMap { index(near: $0) }
    // Searching the whole note waits until typing pauses.
    searching?.cancel()
    searching = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(250))
      if !Task.isCancelled { self?.search() }
    }
  }

  private func showCursor() {
    let view = active
    // TextKit's range scrolling also calculates horizontal caret offsets. Wrapped body
    // text only scrolls vertically, so leave a line already clear of the dock alone.
    if view === self, !Look.current.isTypewriter, editor.state.selection.isEmpty,
      let line = cursorLine {
      let page = writingRect
      if line.minY >= page.minY && line.maxY + 12 <= page.maxY { return }
    }
    view.scrollRangeToVisible(view.selectedRange())
    guard Look.current.isTypewriter, window?.firstResponder === view else { return keepCaretAboveToolbar() }
    guard let clip = enclosingScrollView?.contentView, let line = view.cursorLine else { return }
    let y = convert(line, from: view).midY - clip.bounds.height / 2
    scroll(NSPoint(x: clip.bounds.minX, y: max(0, y.rounded())))
  }

  /// Leave a little space below the line. Keep ordinary scrolling independent of the caret.
  func keepCaretAboveToolbar() {
    guard toolbarInset > 0, editor.state.selection.isEmpty, window?.firstResponder === active,
      let line = active.cursorLine else { return }
    let page = writingRect
    guard page.height > line.height else { return }
    let overflow = convert(line, from: active).maxY + 12 - page.maxY
    if overflow > 0 { scroll(NSPoint(x: page.minX, y: ceil(page.minY + overflow))) }
  }

  /// Changes the selection without showing it yet.
  func select(_ selection: Selection) {
    guard selection != editor.state.selection else { return }
    let update = editor.onChange
    editor.onChange = nil
    editor.select(selection)
    editor.onChange = update
  }

  func showSelection() {
    let selection = editor.state.selection
    let target = home(of: selection)
    if active !== target { active.clearSelection() }
    activeView = target
    target.displaySelection()

    let table = selection.kind == .cells ? (target as? CellTextView)?.table : nil
    if selectedTable !== table { selectedTable?.needsDisplay = true }
    table?.needsDisplay = true
    selectedTable = table

    if let responder = window?.firstResponder as? BlockTextView, responder !== target, responder.root === self {
      focus()
    }
    placeImageFrame()
    onUpdate?()
  }
  /// Puts the keyboard focus where the selection is.
  public func focus() {
    (active as? CellTextView)?.table.attachment.install()
    window?.makeFirstResponder(active)
  }
  override func report(_ error: Error) {
    Self.log.error("Edit failed: \(String(describing: error), privacy: .private)")
    NSSound.beep()
    onError?((error as? ImageFile.Failure)?.message ?? "That edit could not be made. The note is unchanged.")
  }

  override func placeSubviews() {
    super.placeSubviews()
    placeImageFrame()
    placeFoldButtons()
  }
  private func placeImageFrame() {
    let selection = editor.state.selection, view = active
    guard selection.kind == .node, selection.node?.type.name == "image" else { return imageFrame.removeFromSuperview() }
    let location = view.projection.textLocation(selection.from - view.base)
    guard let rect = view.attachmentRect(at: location) else { return }
    imageFrame.show(around: rect, in: view, location: location)
  }

  // MARK: Finding

  /// Marks every place with this text and shows the first one from the cursor on.
  public func find(_ query: String) {
    self.query = query
    search(from: currentMatch.map { matches[$0].from } ?? editor.state.selection.from)
    showMatch()
  }
  private func search(from start: Int? = nil) {
    searching?.cancel()
    let start = start ?? currentMatch.map { matches[$0].from } ?? editor.state.selection.from
    matches = editor.state.doc.matches(of: query, titles: referenceTitle)
    currentMatch = index(near: start)
    matchesChanged()
  }
  private func index(near position: Int) -> Int? {
    matches.isEmpty ? nil : matches.firstIndex { $0.from >= position } ?? 0
  }
  private func matchesChanged() {
    func redraw(_ view: NSView) {
      view.needsDisplay = true
      view.subviews.forEach(redraw)
    }
    redraw(self)
    onFind?()
  }
  /// Goes to the next match, or back with a negative number.
  public func moveMatch(_ direction: Int) {
    guard let currentMatch else { return NSSound.beep() }
    self.currentMatch = (currentMatch + direction + matches.count) % matches.count
    matchesChanged()
    showMatch()
  }
  private func showMatch() { if let currentMatch { reveal(matches[currentMatch].from) } }

  /// Replaces the current match and goes to the next one.
  public func replaceMatch(with text: String) {
    guard let currentMatch else { return NSSound.beep() }
    let match = matches[currentMatch]
    if match.isLabel { return moveMatch(1) }
    replace([match], with: text)
    search(from: match.from + text.utf16.count)
    showMatch()
  }
  /// Returns how many were replaced.
  @discardableResult
  public func replaceAllMatches(with text: String) -> Int {
    search()
    let replaced = matches.filter { !$0.isLabel }
    if !replaced.isEmpty { replace(replaced, with: text) }
    search()
    return replaced.count
  }
  private func replace(_ matches: [TextMatch], with text: String) {
    followsCursor = false
    defer { followsCursor = true }
    editor.closeUndoGroup()
    perform { try $0.replace(matches, with: text) }
    editor.closeUndoGroup()
  }
  /// Stops marking. The match that was shown last is selected.
  public func endFind() {
    if let currentMatch { editor.select(matches[currentMatch].from, matches[currentMatch].to) }
    (query, matches, currentMatch) = ("", [], nil)
    searching?.cancel()
    matchesChanged()
  }

  /// Scrolls to a place in the note. Closed sections around it are shown until their arrow is clicked.
  public func reveal(_ position: Int, atTop: Bool = false) {
    if folds.reveal(position) { onFoldsChanged?() }
    let place = editor.state.doc.resolve(position)
    var isInTable = false, hidden: [Int] = []
    for depth in stride(from: 1, through: place.depth, by: 1) {
      let node = place.node(depth)
      if node.isTable { isInTable = true }
      guard node.type.name == "collapsible", node.attrs["collapsed"]?.bool == true, place.index(depth) > 0 else { continue }
      if isInTable { hidden.append(place.before(depth)) } else { opened.insert(place.before(depth)) }
    }
    if !hidden.isEmpty {
      perform { edit in try hidden.reduce(false) { try edit.setAttributes(at: $1, ["collapsed": .bool(false)]) || $0 } }
    }
    show(editor.state.doc)
    showSelection()
    guard let clip = enclosingScrollView?.contentView else { return }
    // Text above that wasn't laid out yet has an estimated height, so look again after scrolling.
    for _ in 0..<3 {
      let view = home(of: .text(editor.state.doc, position))
      (view as? CellTextView)?.table.attachment.install()
      layoutSubtreeIfNeeded()
      guard let line = view.line(at: view.projection.textLocation(position - view.base)) else { return }
      let rect = convert(line, from: view), visible = clip.bounds
      if view !== self { view.scrollToVisible(line) }
      if !atTop, rect.minY > visible.minY + 60, rect.maxY < visible.maxY - 90 { return }
      let y = atTop ? rect.minY - 28 : rect.midY - visible.height / 2
      scroll(NSPoint(x: visible.minX, y: max(0, min(y, bounds.height - visible.height)).rounded()))
      enclosingScrollView?.reflectScrolledClipView(clip)
    }
  }
  /// Closes a section that was only shown for now.
  func closeAgain(_ position: Int) -> Bool {
    guard opened.remove(position) != nil else { return false }
    // The cursor can't stay in text that is hidden.
    if let node = editor.state.doc.nodeAt(position), position..<(position + node.nodeSize) ~= editor.state.selection.head {
      editor.placeCursor(near: position + 1)
    }
    show(editor.state.doc)
    showSelection()
    return true
  }

  // MARK: Links

  func open(_ reference: Node, inNewTab: Bool) {
    guard let id = reference.referenceID else { return }
    onOpen?(reference.type.name == "noteReference" ? .note(id) : .task(id), inNewTab)
  }
  func open(_ link: String) {
    if let id = Node.note(inLink: link) { onOpen?(.note(id), true) }
    else if let id = Node.task(inLink: link) { onOpen?(.task(id), false) }
    else if link.lowercased().hasPrefix("upnote2://pdf") { onOpen?(.pdf(link), false) }
    else if let url = URL(string: link), ["http", "https", "mailto"].contains(url.scheme?.lowercased()) { onOpen?(.address(url), false) }
  }
  /// Replaces what was typed to find a note with a link to it.
  public func insertNoteLink(to id: String, title: String, replacing query: LinkQuery) {
    editor.closeUndoGroup()
    perform { try $0.insertNoteLink(to: id, title: title, replacing: query.from, query.to) }
    editor.closeUndoGroup()
  }
  /// Makes a tag of the `#word` that was typed.
  public func chooseTag(_ tag: String, for query: TagQuery) {
    editor.closeUndoGroup()
    perform { try $0.chooseTag(tag, for: query) }
    editor.closeUndoGroup()
  }
  /// Where a place in the note is, in this view's coordinates.
  public func rect(at position: Int) -> NSRect? {
    let view = home(of: .text(editor.state.doc, position))
    let location = view.projection.textLocation(position - view.base)
    guard var rect = view.line(at: location), let window else { return nil }
    let place = view.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
    if !place.isEmpty || place.minX != 0 { rect.origin.x = view.convert(window.convertFromScreen(place), from: nil).minX }
    rect.size.width = 0
    return convert(rect, from: view)
  }

  // MARK: Layout

  public override func setFrameSize(_ size: NSSize) {
    let widthChanged = size.width != frame.width
    super.setFrameSize(size)
    if widthChanged {
      onBlockHover?(nil)
      updateInsets()
    }
  }
  private var sideInset: CGFloat { max(40, ((bounds.width - Theme.writingWidth) / 2).rounded(.down)) }
  func layoutTitle() {
    let width = max(1, bounds.width - 2 * sideInset)
    let height = titleField.height(for: width)
    // The field pads its text by two points, so shift it to line up with the note.
    titleField.frame = NSRect(x: sideInset - 2, y: 36, width: width + 4, height: height)
    metadata?.frame = NSRect(x: sideInset, y: titleField.frame.maxY + 3, width: width, height: 26)
    if topInset != titleBottom { updateInsets() }
  }
  private func updateInsets() {
    let side = sideInset
    titleField.frame.size.width = max(1, bounds.width - 2 * side) + 4
    topInset = 36 + titleField.height(for: max(1, bounds.width - 2 * side)) + (metadata == nil ? 12 : 48)
    let inset = NSSize(width: side, height: (topInset + bottomInset) / 2)
    if textContainerInset != inset { textContainerInset = inset }
    layoutTitle()
  }
  public override var textContainerOrigin: NSPoint { NSPoint(x: textContainerInset.width, y: topInset) }

  // MARK: Block handle

  public var onBlockHover: ((CGPoint?) -> Void)?
  private var blockTracking: NSTrackingArea?

  public override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let blockTracking { removeTrackingArea(blockTracking) }
    let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    blockTracking = area
  }
  public override func mouseMoved(with event: NSEvent) {
    super.mouseMoved(with: event)
    onBlockHover?(convert(event.locationInWindow, from: nil))
    updatePointer(at: event.locationInWindow, modifiers: event.modifierFlags)
  }

  // Leave overlaid buttons, resize grips and the title to their own views.
  func updatePointer(at location: NSPoint, modifiers: NSEvent.ModifierFlags) {
    guard let content = window?.contentView,
      let text = content.hitTest(content.convert(location, from: nil)) as? BlockTextView, text.root === self else { return }
    text.pointer(at: text.convert(location, from: nil), modifiers: modifiers).set()
  }
  public override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    if event.trackingArea === blockTracking { onBlockHover?(nil) }
  }

  public func writingBlock(at point: CGPoint) -> (block: WritingBlock, frame: NSRect, codeTop: CGFloat?)? {
    let origin = textContainerOrigin
    guard point.y >= origin.y, let layout = textLayoutManager,
      let fragment = layout.textLayoutFragment(for: CGPoint(x: 1, y: point.y - origin.y)),
      fragment.layoutFragmentFrame.maxY >= point.y - origin.y else { return nil }
    let offset = layout.offset(from: layout.documentRange.location, to: fragment.rangeInElement.location)
    guard offset < projection.textLength,
      let block = WritingBlock(editor.state.doc, at: docPosition(offset)) else { return nil }
    let first = projection.blocks[projection.index(atDoc: block.position + (block.isItem ? 2 : 1))]
    let last = projection.blocks[projection.index(atDoc: block.end - 1)]
    guard let start = line(at: first.textStart), let end = line(at: last.textStart + last.length) else { return nil }
    var codeTop: CGFloat?
    if block.node.type.name == "codeBlock", let location = layout.location(layout.documentRange.location, offsetBy: first.textStart),
      let top = layout.textLayoutFragment(for: location)?.layoutFragmentFrame.minY {
      codeTop = origin.y + top + first.style.spacingBefore
    }
    let frame = NSRect(x: origin.x, y: start.minY, width: bounds.width - 2 * origin.x, height: end.maxY - start.minY)
    return (block, frame, codeTop)
  }

  // MARK: Keys

  public override func doCommand(by selector: Selector) {
    if onKey?(selector) == true { return }
    if selector == #selector(moveUp(_:)), projection.index(atDoc: editor.state.selection.from) == 0, isOnEdgeLine(-1) {
      focusTitle()
    } else {
      super.doCommand(by: selector)
    }
  }
  public func setTitle(_ title: String) {
    titleField.stringValue = title
    onTitleChange?(title)
    layoutTitle()
  }
  func focusTitle() {
    window?.makeFirstResponder(titleField)
    titleField.currentEditor()?.selectedRange = NSRange(location: (titleField.stringValue as NSString).length, length: 0)
  }

  // MARK: Dropping images

  public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    ImageFile.isOffered(by: sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
  }
  public override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
    ImageFile.isOffered(by: sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
  }
  public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    let board = sender.draggingPasteboard
    guard ImageFile.isOffered(by: board) else { return super.performDragOperation(sender) }
    var files = ImageFile.files(on: board)
    if files.isEmpty, let image = ImageFile(board) { files = [.success(image)] }
    let view = innermostView(at: convert(sender.draggingLocation, from: nil))
    let point = view.convert(sender.draggingLocation, from: nil)
    return view.insertImages(files, at: view.docPosition(view.characterIndexForInsertion(at: point)))
  }
  private func innermostView(at point: NSPoint) -> BlockTextView {
    var view = superview.flatMap { hitTest(convert(point, to: $0)) }
    while let current = view {
      if let text = current as? BlockTextView, text.root === self { return text }
      view = current.superview
    }
    return self
  }
}
