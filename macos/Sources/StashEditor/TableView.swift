import AppKit
import StashDocument

/// Holds the place of a table in the text. Its view is made when the table first comes on screen,
/// and is kept while the table's content changes.
final class TableAttachment: NSTextAttachment {
  private(set) var node: Node
  weak var owner: BlockTextView?
  /// Which of the owner's blocks this table is.
  var index = 0
  private var isLoaded = false
  private lazy var scroller = TableScroller(view)
  private(set) lazy var view: TableView = {
    isLoaded = true
    return TableView(self)
  }()

  init(_ node: Node) {
    self.node = node
    super.init(data: nil, ofType: nil)
    // Without an image, AppKit draws a file icon.
    image = NSImage(size: NSSize(width: 1, height: 1))
  }
  required init?(coder: NSCoder) { nil }

  /// Returns whether the table now needs a different height.
  func update(_ node: Node) -> Bool {
    guard node !== self.node else { return false }
    let height = isLoaded ? view.measuredHeight : nil
    self.node = node
    guard isLoaded else { return true }
    view.update()
    return height == nil || view.contentHeight != height
  }

  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
    proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    let style = attributes[.block] as? BlockStyle
    let width = (textContainer?.size.width ?? 0) - (style?.indent ?? 0) - (style?.panel == nil ? 0 : 18)
    guard owner != nil, width > 1 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
    view.layoutCells(width: width)
    return CGRect(x: 0, y: 0, width: width, height: view.contentHeight)
  }

  /// The table's view, if it was made already.
  var loadedView: TableView? { isLoaded ? view : nil }

  func place(in owner: NSView, _ rect: NSRect) {
    if scroller.superview !== owner { owner.addSubview(scroller) }
    if scroller.frame != rect { scroller.frame = rect }
  }
  /// Adds the view before its place is known, so a new table can take the focus at once.
  func install() {
    guard let owner, scroller.superview !== owner else { return }
    (owner as? CellTextView)?.table.attachment.install()
    owner.addSubview(scroller)
  }
  func remove() {
    guard isLoaded, scroller.superview != nil else { return }
    if holdsFocus { scroller.window?.makeFirstResponder(owner) }
    scroller.removeFromSuperview()
  }
  var holdsFocus: Bool {
    guard isLoaded, let responder = scroller.window?.firstResponder as? NSView else { return false }
    return responder.isDescendant(of: scroller)
  }
}

/// Lets a wide table scroll sideways without taking over scrolling of the note.
private final class TableScroller: NSScrollView {
  init(_ table: TableView) {
    super.init(frame: .zero)
    drawsBackground = false
    hasHorizontalScroller = true
    useStashScrollbars()
    verticalScrollElasticity = .none
    documentView = table
  }
  required init?(coder: NSCoder) { nil }
  /// A permanent scroll bar would cover the last row. AppKit sets this again when a mouse is connected.
  override var scrollerStyle: NSScroller.Style {
    get { .overlay }
    set { super.scrollerStyle = .overlay }
  }
  override func scrollWheel(with event: NSEvent) {
    let isSideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
    if isSideways, let documentView, documentView.frame.width > bounds.width {
      super.scrollWheel(with: event)
    } else {
      nextResponder?.scrollWheel(with: event)
    }
  }
}

/// Draws a table and lays out its cells, each of which is its own text view.
final class TableView: NSView {
  unowned let attachment: TableAttachment
  private struct Cell {
    let view: CellTextView
    var node: Node
    var rect: TableMap.Rect
    /// Height of the text for the current width. Nil when it has to be measured.
    var height: CGFloat?
  }
  private var cells: [Cell] = []
  /// Left edge of each column, then the right edge of the last one.
  private var columns: [CGFloat] = [0]
  private var rows: [CGFloat] = [0]
  private var width: CGFloat = 0
  private var needsMeasuring = true
  private var handles: [ColumnHandle] = []
  /// A column being resized, before the change is part of the note.
  private var preview: (column: Int, width: CGFloat)?

  static let minimumColumn: CGFloat = 48
  private static let automaticColumn: CGFloat = 90

  init(_ attachment: TableAttachment) {
    self.attachment = attachment
    super.init(frame: .zero)
    setAccessibilityRole(.table)
    setAccessibilityLabel("Table")
    update()
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }

  private var owner: BlockTextView { attachment.owner! }
  private var node: Node { attachment.node }
  var root: NoteTextView { owner.root }
  /// Where the table is in the note.
  var position: Int { owner.base + owner.projection.blocks[attachment.index].docStart }
  /// The height last laid out, if there is one.
  var measuredHeight: CGFloat? { width > 0 && !needsMeasuring ? rows.last! + 1 : nil }
  var contentHeight: CGFloat {
    if needsMeasuring { layoutCells(width: width) }
    return rows.last! + 1
  }

  var cellViews: [CellTextView] { cells.map(\.view) }

  // MARK: Content

  func update() {
    let map = TableMap(node)
    var found: [(node: Node, offset: Int)] = []
    var offset = 0
    for row in node.content.children {
      offset += 1
      for cell in row.content.children {
        found.append((cell, offset))
        offset += cell.nodeSize
      }
      offset += 1
    }
    let matches = matchNodes(cells.map(\.node), found.map(\.node))
    let kept = Set(matches.compactMap { $0 })
    for (index, cell) in cells.enumerated() where !kept.contains(index) {
      if window?.firstResponder === cell.view { window?.makeFirstResponder(root) }
      cell.view.removeFromSuperview()
    }
    cells = zip(found, matches).map { new, match in
      let style: CellStyle = new.node.isHeaderCell ? .header : .body
      let rect = map.rect(new.offset)
      guard let match else {
        let view = CellTextView(self, new.node, style, offset: new.offset)
        addSubview(view, positioned: .below, relativeTo: handles.first)
        return Cell(view: view, node: new.node, rect: rect)
      }
      var cell = cells[match]
      cell.view.offset = new.offset
      if cell.node !== new.node {
        cell.view.show(new.node, cell: style)
        cell.height = nil
      }
      cell.node = new.node
      cell.rect = rect
      return cell
    }
    needsMeasuring = true
    needsDisplay = true
  }

  /// The cell that holds a whole range of the note.
  func cell(holding range: Range<Int>) -> CellTextView? {
    let start = position + 2
    return cells.first {
      let from = start + $0.view.offset
      return range.lowerBound >= from && range.upperBound <= from + $0.node.content.size
    }?.view
  }
  /// The cell nearest to a point.
  func cell(at point: NSPoint) -> CellTextView {
    let distance = { (frame: NSRect) in
      max(frame.minX - point.x, point.x - frame.maxX, 0) + max(frame.minY - point.y, point.y - frame.maxY, 0)
    }
    return cells.min { distance($0.view.frame) < distance($1.view.frame) }!.view
  }

  // MARK: Layout

  func layoutCells(width available: CGFloat) {
    guard needsMeasuring || available != width else { return }
    width = available
    needsMeasuring = false
    let widths = columnWidths()
    columns = widths.reduce(into: [0]) { $0.append($0.last! + $1) }

    var heights = [CGFloat](repeating: 0, count: node.childCount)
    let measured = cells.indices.sorted { cells[$0].rect.bottom - cells[$0].rect.top < cells[$1].rect.bottom - cells[$1].rect.top }
    for index in measured {
      let rect = cells[index].rect, view = cells[index].view
      let width = columns[rect.right] - columns[rect.left]
      if view.frame.width != width {
        view.setFrameSize(NSSize(width: width, height: view.frame.height))
        cells[index].height = nil
      }
      let height = cells[index].height ?? view.neededHeight
      cells[index].height = height
      // A cell over several rows only adds height that those rows do not already have.
      let missing = height - heights[rect.top..<rect.bottom].reduce(0, +)
      if missing > 0 { heights[rect.bottom - 1] += missing }
    }
    rows = heights.reduce(into: [0]) { $0.append($0.last! + $1) }
    for cell in cells {
      let frame = NSRect(
        x: columns[cell.rect.left], y: rows[cell.rect.top], width: columns[cell.rect.right] - columns[cell.rect.left],
        height: rows[cell.rect.bottom] - rows[cell.rect.top])
      if cell.view.frame != frame { cell.view.frame = frame }
    }
    setFrameSize(NSSize(width: columns.last!, height: rows.last! + 1))
    placeHandles()
    needsDisplay = true
  }
  private func columnWidths() -> [CGFloat] {
    var fixed = [CGFloat?](repeating: nil, count: cells.map(\.rect.right).max() ?? 0)
    for cell in cells {
      guard let widths = cell.node.columnWidths else { continue }
      for (index, width) in widths.prefix(cell.rect.right - cell.rect.left).enumerated() where width > 0 {
        fixed[cell.rect.left + index] = CGFloat(width)
      }
    }
    if let preview { fixed[preview.column] = preview.width }
    let open = fixed.filter { $0 == nil }.count
    let space = open == 0 ? 0 : width - fixed.reduce(0) { $0 + ($1 ?? 0) }
    let share = max(Self.automaticColumn, (space / CGFloat(max(1, open))).rounded(.down))
    // Whole points only. What is left over goes to the last column, so the table fills the page.
    let last = fixed.lastIndex { $0 == nil }
    return fixed.enumerated().map { $1 ?? ($0 == last ? max(share, space - share * CGFloat(open - 1)) : share) }
  }

  // MARK: Column widths

  private func placeHandles() {
    while handles.count > columns.count - 1 { handles.removeLast().removeFromSuperview() }
    while handles.count < columns.count - 1 {
      let handle = ColumnHandle(self, column: handles.count)
      handles.append(handle)
      addSubview(handle)
    }
    for (index, handle) in handles.enumerated() {
      let x = min(columns[index + 1] - 4, columns.last! - 8)
      handle.frame = NSRect(x: x, y: 0, width: 8, height: rows.last! + 1)
    }
  }
  func width(ofColumn column: Int) -> CGFloat { columns[column + 1] - columns[column] }
  /// Shows a width while dragging. Nil goes back to the note's own width.
  func previewWidth(_ width: CGFloat?, column: Int) {
    preview = width.map { (column, max(Self.minimumColumn, $0.rounded())) }
    needsMeasuring = true
    owner.relayout(NSRange(location: owner.projection.blocks[attachment.index].textStart, length: 1))
    owner.layoutSubtreeIfNeeded()
  }
  func commitWidth(column: Int) {
    guard let width = preview?.width else { return }
    preview = nil
    needsMeasuring = true
    root.perform { try $0.setColumnWidth(table: position, column: column, width: Int(width)) }
  }

  // MARK: Drawing

  override func draw(_ dirtyRect: NSRect) {
    let selection = root.editor.state.selection
    let start = position + 1
    let selected = selection.kind == .cells ? Set(selection.selectedCells.map { $0 - start }) : []
    for cell in cells {
      let frame = cell.view.frame
      if let color = Projection.color(cell.node.attrs["backgroundColor"]) {
        color.setFill()
        frame.fill(using: .sourceOver)
      }
      // The same offsets can exist in another table, so check that this one is selected.
      if selected.contains(cell.view.offset), cell.view.base - 1 >= selection.selectedCells.min()! {
        Theme.selection.withAlphaComponent(0.6).setFill()
        frame.fill(using: .sourceOver)
      }
      (cell.node.isHeaderCell ? Theme.ink : Theme.line).setFill()
      NSRect(x: frame.minX, y: frame.maxY, width: frame.width, height: 1).fill()
    }
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

/// The edge of a column, which can be dragged to change its width.
final class ColumnHandle: NSView {
  private unowned let table: TableView
  let column: Int
  private var isHovered = false { didSet { needsDisplay = true } }

  init(_ table: TableView, column: Int) {
    self.table = table
    self.column = column
    super.init(frame: .zero)
    addTrackingArea(
      NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self))
    toolTip = "Drag to change the column's width"
  }
  required init?(coder: NSCoder) { nil }

  override func mouseEntered(with event: NSEvent) { isHovered = true }
  override func mouseExited(with event: NSEvent) { isHovered = false }
  override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
  override func draw(_ dirtyRect: NSRect) {
    guard isHovered else { return }
    Theme.accent.setFill()
    NSRect(x: 3, y: 0, width: 2, height: bounds.height).fill()
  }

  override func mouseDown(with event: NSEvent) {
    guard let window else { return }
    let start = event.locationInWindow.x, width = table.width(ofColumn: column)
    var moved = false
    isHovered = true
    while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if next.type == .keyDown {
        guard next.keyCode == 53 else { continue }
        table.previewWidth(nil, column: column)
        moved = false
        break
      }
      if next.type == .leftMouseUp { break }
      moved = true
      table.previewWidth(width + next.locationInWindow.x - start, column: column)
    }
    isHovered = false
    if moved { table.commitWidth(column: column) }
  }
}

/// The text of one table cell.
final class CellTextView: BlockTextView {
  unowned let table: TableView
  /// Where the cell is, counted from the start of the table's content.
  var offset: Int
  private static let padding = NSSize(width: 10, height: 9)

  init(_ table: TableView, _ node: Node, _ style: CellStyle, offset: Int) {
    self.table = table
    self.offset = offset
    var projection = Projection(node, cell: style, titles: table.root.referenceTitle)
    projection.taskAppearance = table.root.taskAppearance
    super.init(table.root.editor, projection)
    drawsBackground = false
    isVerticallyResizable = false
    textContainerInset = Self.padding
    setAccessibilityLabel("Table cell")
  }
  required init?(coder: NSCoder) { nil }

  override var root: NoteTextView { table.root }
  override var base: Int { table.position + 2 + offset }
  private var position: Int { base - 1 }

  var neededHeight: CGFloat {
    let layout = textLayoutManager!
    layout.ensureLayout(for: layout.documentRange)
    guard let end = layout.location(layout.documentRange.location, offsetBy: projection.textLength - 1),
      let fragment = layout.textLayoutFragment(for: end),
      // After the text's last line ending, TextKit adds an empty line that is not part of the note.
      let line = fragment.textLineFragments.last(where: { $0.characterRange.length > 0 })
    else { return 2 * Self.padding.height }
    let bottom = fragment.layoutFragmentFrame.minY + line.typographicBounds.maxY
    return ceil(bottom + 2 * Self.padding.height)
  }

  // MARK: Keys

  override func doCommand(by selector: Selector) {
    if root.onKey?(selector) == true { return }
    let edges: [Selector: (vertical: Bool, direction: Int, extends: Bool)] = [
      #selector(moveLeft(_:)): (false, -1, false), #selector(moveRight(_:)): (false, 1, false),
      #selector(moveUp(_:)): (true, -1, false), #selector(moveDown(_:)): (true, 1, false),
      #selector(moveLeftAndModifySelection(_:)): (false, -1, true),
      #selector(moveRightAndModifySelection(_:)): (false, 1, true),
      #selector(moveUpAndModifySelection(_:)): (true, -1, true),
      #selector(moveDownAndModifySelection(_:)): (true, 1, true),
    ]
    let selection = editor.state.selection
    if selector == #selector(cancelOperation(_:)), selection.kind == .cells {
      move { $0.leaveCell(vertical: false, 1) }
    } else if let edge = edges[selector], selection.kind == .cells || isAtEdge(edge.vertical, edge.direction, edge.extends) {
      let moved = move {
        edge.extends ? $0.extendCells(vertical: edge.vertical, edge.direction) : $0.leaveCell(vertical: edge.vertical, edge.direction)
      }
      // Nothing is above a table that starts the note, except the title.
      if !moved, edge.vertical, edge.direction < 0, !edge.extends { root.focusTitle() }
    } else {
      super.doCommand(by: selector)
    }
  }
  private func isAtEdge(_ vertical: Bool, _ direction: Int, _ extends: Bool) -> Bool {
    let selection = editor.state.selection
    let end = direction < 0 ? 0 : projection.textLength - 1
    let head = projection.textLocation(selection.head - base)
    if extends { return head == end }
    return selection.isEmpty && (vertical ? isOnEdgeLine(direction) : head == end)
  }
  /// Returns whether the selection changed.
  @discardableResult
  private func move(_ command: (Transaction) -> Bool) -> Bool {
    let before = editor.state.selection
    root.active.finishComposing()
    let edit = editor.state.transaction
    guard command(edit) else { return true }
    editor.select(edit.selection)
    root.active.scrollRangeToVisible(root.active.selectedRange())
    root.keepCaretAboveToolbar()
    return editor.state.selection != before
  }

  /// The first Select All selects the cell's text, and the next one the whole note.
  override func selectAll(_ sender: Any?) {
    let all = NSRange(location: 0, length: projection.textLength - 1)
    if editor.state.selection.kind == .cells || selectedRange() == all { root.selectAll(sender) } else { setSelectedRange(all) }
  }

  // MARK: Mouse

  override func mouseDown(with event: NSEvent) {
    guard event.clickCount == 1, let window else { return super.mouseDown(with: event) }
    let point = convert(event.locationInWindow, from: nil)
    let selection = editor.state.selection
    var anchor = characterIndexForInsertion(at: point)
    var first = self
    if event.modifierFlags.contains(.shift), let cell = root.active as? CellTextView, cell.table === table {
      first = cell
      anchor = selection.kind == .text ? cell.projection.textLocation(selection.anchor - cell.base) : 0
      if let pos = selection.anchorCell { first = table.cell(holding: pos + 1..<pos + 1) ?? cell }
      first.drag(to: event.locationInWindow, from: anchor, true)
    } else {
      if click(at: point) { return }
      setSelectedRange(NSRange(location: anchor, length: 0))
    }
    while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type != .leftMouseUp {
      _ = autoscroll(with: next)
      first.drag(to: next.locationInWindow, from: anchor, true)
    }
    if editor.state.selection.kind != .cells {
      first.setSelectedRanges([NSValue(range: first.selectedRange())], affinity: .downstream, stillSelecting: false)
    }
  }
  /// Selects text while the mouse is in this cell, and whole cells once it reaches another one.
  private func drag(to location: NSPoint, from anchor: Int, _ stillSelecting: Bool) {
    let target = table.cell(at: table.convert(location, from: nil))
    if target === self {
      let index = characterIndexForInsertion(at: convert(location, from: nil))
      setSelectedRanges(
        [NSValue(range: NSRange(location: min(anchor, index), length: abs(anchor - index)))], affinity: .downstream,
        stillSelecting: stillSelecting)
    } else {
      root.select(.cells(editor.state.doc, position, target.position))
      root.showSelection()
    }
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    // Keep a selection of several cells when the click is on one of them.
    if !editor.state.selection.selectedCells.contains(position) {
      setSelectedRange(NSRange(location: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)), length: 0))
    }
    let menu = super.menu(for: event) ?? NSMenu()
    let item = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
    item.submenu = NSMenu()
    for command in TableCommand.allCases {
      if command.startsGroup { item.submenu!.addItem(.separator()) }
      let entry = NSMenuItem(title: command.title, action: #selector(runTableCommand(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = command.rawValue
      item.submenu!.addItem(entry)
    }
    menu.insertItem(item, at: 0)
    menu.insertItem(.separator(), at: 1)
    return menu
  }
  @objc private func runTableCommand(_ sender: NSMenuItem) {
    guard let command = (sender.representedObject as? String).flatMap(TableCommand.init) else { return }
    root.perform(command.run)
  }
  override func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard item.action == #selector(runTableCommand(_:)) else { return super.validateMenuItem(item) }
    return (item.representedObject as? String).flatMap(TableCommand.init)?.isEnabled(editor.state) == true
  }
}

/// Everything that can be done to the table around the selection.
public enum TableCommand: String, CaseIterable, Identifiable {
  case rowAbove, rowBelow, columnBefore, columnAfter
  case merge, split
  case headerRow, headerColumn, headerCell
  case deleteRow, deleteColumn, deleteTable

  public var id: Self { self }
  public var title: String {
    switch self {
    case .rowAbove: "Add row above"
    case .rowBelow: "Add row below"
    case .columnBefore: "Add column before"
    case .columnAfter: "Add column after"
    case .merge: "Merge cells"
    case .split: "Split cell"
    case .headerRow: "Header row"
    case .headerColumn: "Header column"
    case .headerCell: "Header cell"
    case .deleteRow: "Delete row"
    case .deleteColumn: "Delete column"
    case .deleteTable: "Delete table"
    }
  }
  public var startsGroup: Bool { [.merge, .headerRow, .deleteRow].contains(self) }
  public func isEnabled(_ state: EditorState) -> Bool {
    let edit = state.transaction
    switch self {
    case .merge: return edit.canMergeCells
    case .split: return edit.canSplitCell
    default: return edit.isInTable
    }
  }
  public func run(_ edit: Transaction) throws -> Bool {
    switch self {
    case .rowAbove: try edit.addRow(after: false)
    case .rowBelow: try edit.addRow(after: true)
    case .columnBefore: try edit.addColumn(after: false)
    case .columnAfter: try edit.addColumn(after: true)
    case .merge: try edit.mergeCells()
    case .split: try edit.splitCell()
    case .headerRow: try edit.toggleHeader(.row)
    case .headerColumn: try edit.toggleHeader(.column)
    case .headerCell: try edit.toggleHeader(.cell)
    case .deleteRow: try edit.deleteRow()
    case .deleteColumn: try edit.deleteColumn()
    case .deleteTable: try edit.deleteTable()
    }
  }
}

/// Cell backgrounds, the same ones the other Stash apps offer.
public enum CellColor: String, CaseIterable, Identifiable {
  case red = "#dc726033", orange = "#e8a84140", yellow = "#e3d84a45", green = "#64ae7040", blue = "#5b9cd440"
  case purple = "#a885cc40"
  public var id: Self { self }
  public var title: String { String(describing: self).capitalized }
}
