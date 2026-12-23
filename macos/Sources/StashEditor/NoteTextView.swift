import AppKit
import OSLog
import StashDocument

/// The native writing surface for one note, with its title on top.
public final class NoteTextView: BlockTextView {
  /// Called after every change, for toolbar state and saving.
  public var onUpdate: (() -> Void)?
  public var onError: ((String) -> Void)?
  public var onTitleChange: ((String) -> Void)?

  public let titleField = TitleField()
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
    editor.onChange = { [weak self] _ in self?.noteChanged() }
  }
  required init?(coder: NSCoder) { nil }

  // MARK: Showing changes

  private func noteChanged() {
    let changed = projection.container !== editor.state.doc
    if changed { show(editor.state.doc) }
    showSelection()
    if changed { showCursor() }
  }

  private func showCursor() {
    let view = active
    view.scrollRangeToVisible(view.selectedRange())
    guard Look.current.isTypewriter, window?.firstResponder === view, let clip = enclosingScrollView?.contentView, let line = view.cursorLine else { return }
    let y = convert(line, from: view).midY - clip.bounds.height / 2
    scroll(NSPoint(x: clip.bounds.minX, y: max(0, y.rounded())))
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
  }
  private func placeImageFrame() {
    let selection = editor.state.selection, view = active
    guard selection.kind == .node, selection.node?.type.name == "image" else { return imageFrame.removeFromSuperview() }
    let location = view.projection.textLocation(selection.from - view.base)
    guard let rect = view.attachmentRect(at: location) else { return }
    imageFrame.show(around: rect, in: view, location: location)
  }

  // MARK: Layout

  public override func setFrameSize(_ size: NSSize) {
    let widthChanged = size.width != frame.width
    super.setFrameSize(size)
    if widthChanged { updateInsets() }
  }
  private var sideInset: CGFloat { max(40, ((bounds.width - Theme.writingWidth) / 2).rounded(.down)) }
  func layoutTitle() {
    let width = max(1, bounds.width - 2 * sideInset)
    let height = titleField.height(for: width)
    // The field pads its text by two points, so shift it to line up with the note.
    titleField.frame = NSRect(x: sideInset - 2, y: 36, width: width + 4, height: height)
    if topInset != titleField.frame.maxY + 12 { updateInsets() }
  }
  private func updateInsets() {
    let side = sideInset
    titleField.frame.size.width = max(1, bounds.width - 2 * side) + 4
    topInset = 36 + titleField.height(for: max(1, bounds.width - 2 * side)) + 12
    let inset = NSSize(width: side, height: (topInset + bottomInset) / 2)
    if textContainerInset != inset { textContainerInset = inset }
    layoutTitle()
  }
  public override var textContainerOrigin: NSPoint { NSPoint(x: textContainerInset.width, y: topInset) }

  // MARK: Keys

  public override func doCommand(by selector: Selector) {
    if selector == #selector(moveUp(_:)), projection.index(atDoc: editor.state.selection.from) == 0, isOnEdgeLine(-1) {
      focusTitle()
    } else {
      super.doCommand(by: selector)
    }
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
