import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor

/// Hands out prepared mouse events. Posting real ones would stop the run loop the tests depend on.
private final class ScriptedWindow: NSWindow {
  var events: [NSEvent] = []
  override func nextEvent(matching mask: NSEvent.EventTypeMask) -> NSEvent? {
    events.isEmpty ? nil : events.removeFirst()
  }
}

/// Uses tables and pictures with real key and mouse events, in a window that is never shown.
@MainActor
struct TableWindowTests {
  private let note = OpenNote.sample()
  private let window: ScriptedWindow
  private var view: NoteTextView { note.view }
  private var doc: Node { view.editor.state.doc }
  private var tableIndex: Int { (0..<doc.childCount).first { doc.child($0).isTable }! }
  private var tableNode: Node { doc.child(tableIndex) }
  private var table: TableView { view.projection.blocks.compactMap(\.table).first!.view }

  init() {
    window = ScriptedWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1080, height: 820), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: NoteScreen(app: .sample(), note: note))
    window.contentView!.layoutSubtreeIfNeeded()
    window.makeFirstResponder(view)
    settle()
  }
  private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
  private func cell(_ row: Int, _ column: Int) -> CellTextView {
    let index = (0..<row).reduce(0) { $0 + tableNode.child($1).childCount } + column
    return table.cellViews[index]
  }

  private func key(_ characters: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
      context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    window.firstResponder!.keyDown(with: event)
  }
  private func type(_ text: String) { for character in text { key(String(character)) } }
  private enum Arrow: UInt16 { case left = 123, right, down, up }
  private func arrow(_ arrow: Arrow, _ modifiers: NSEvent.ModifierFlags = []) {
    let characters: [Arrow: String] = [.up: "\u{F700}", .down: "\u{F701}", .left: "\u{F702}", .right: "\u{F703}"]
    key(characters[arrow]!, code: arrow.rawValue, modifiers.union([.function, .numericPad]))
  }

  /// Presses at the first point, moves through the others and lets go. Points are in the view's coordinates.
  private func drag(_ target: NSView, _ points: [NSPoint], _ modifiers: NSEvent.ModifierFlags = []) {
    let events = points.enumerated().map { index, point in
      mouse(index == 0 ? .leftMouseDown : .leftMouseDragged, target.convert(point, to: nil), modifiers)
    }
    window.events = events.dropFirst() + [mouse(.leftMouseUp, events.last!.locationInWindow, modifiers)]
    // Find the view the way a real click would.
    let content = window.contentView!
    let hit = content.hitTest(content.superview!.convert(events[0].locationInWindow, from: nil))
    if let responder = hit as? NSTextView { window.makeFirstResponder(responder) }
    hit?.mouseDown(with: events[0])
    settle()
  }
  private func mouse(_ type: NSEvent.EventType, _ location: NSPoint, _ modifiers: NSEvent.ModifierFlags) -> NSEvent {
    NSEvent.mouseEvent(
      with: type, location: location, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
  }
  private func click(_ cell: CellTextView, _ modifiers: NSEvent.ModifierFlags = []) {
    drag(cell, [NSPoint(x: cell.bounds.maxX - 14, y: cell.bounds.midY)], modifiers)
  }

  @Test func navigatingAboveDock() throws {
    click(cell(1, 0))
    window.setContentSize(NSSize(width: 1080, height: 400))
    settle()
    let next = cell(2, 0)
    let target = view.convert(try #require(next.line(at: 0)), from: next)
    view.scroll(NSPoint(x: 0, y: target.maxY - view.visibleRect.height + 30))
    settle()
    try #require(target.maxY > view.visibleRect.maxY - 68 && target.maxY <= view.visibleRect.maxY)
    arrow(.down)
    settle()
    #expect(window.firstResponder === next)
    let line = view.convert(try #require(next.cursorLine), from: next)
    #expect(line.maxY <= view.visibleRect.maxY - 68)
  }

  @Test func typesInCells() throws {
    click(cell(1, 0))
    #expect(window.firstResponder === cell(1, 0))
    #expect(note.isInTable)
    type(" early")
    #expect(tableNode.child(1).child(0).textContent == "Friday, out early")
    #expect(window.firstResponder === cell(1, 0), "Typing keeps the focus")

    // Tab selects the next cell's text, so typing replaces it.
    key("\t", code: 48)
    #expect(window.firstResponder === cell(1, 1))
    type("17:30")
    #expect(tableNode.child(1).child(1).textContent == "17:30")

    // Tab in the last cell adds a row.
    click(cell(2, 2))
    key("\t", code: 48)
    #expect(tableNode.childCount == 4)
    #expect(window.firstResponder === cell(3, 0))
    type("Taxi")
    #expect(tableNode.child(3).child(0).textContent == "Taxi")
    while view.editor.canUndo { view.undo(nil) }
    #expect(doc == OpenNote.sample().view.editor.state.doc)
  }

  @Test func growsWithItsText() throws {
    let below = { [self] in view.attachmentRect(at: view.projection.blocks.first { $0.table != nil }!.textStart)! }
    let before = below().height
    click(cell(1, 1))
    key("\r", code: 36)
    type("a second line")
    settle()
    #expect(below().height > before + 15, "The note makes room for the taller row")
    #expect(abs(table.enclosingScrollView!.frame.height - below().height) < 1)
    #expect(cell(1, 1).frame.height == cell(1, 0).frame.height, "Cells in a row share its height")
    #expect(cell(2, 0).frame.minY == cell(1, 0).frame.maxY)

    let scroller = table.enclosingScrollView!
    scroller.scrollerStyle = .legacy
    scroller.tile()
    #expect(scroller.contentSize == scroller.frame.size, "A permanent scroll bar does not cover the last row")
  }

  @Test func movesThroughCellsWithArrows() throws {
    let start = (view.string as NSString).range(of: "Ask Mira about the shed keys")
    view.setSelectedRange(NSRange(location: NSMaxRange(start), length: 0))
    arrow(.down)
    #expect(window.firstResponder === cell(0, 0), "Down goes into the table")
    arrow(.down)
    #expect(window.firstResponder === cell(1, 0))
    arrow(.down)
    arrow(.down)
    #expect(window.firstResponder === view, "Down from the last row leaves the table")
    arrow(.up)
    #expect(window.firstResponder === cell(2, 2), "Up goes back in")
    let length = (cell(2, 2).string as NSString).length - 1
    cell(2, 2).setSelectedRange(NSRange(location: 0, length: 0))
    arrow(.left)
    #expect(window.firstResponder === cell(2, 1))
    arrow(.right)
    #expect(window.firstResponder === cell(2, 2) && cell(2, 2).selectedRange().location == 0)
    cell(2, 2).setSelectedRange(NSRange(location: length, length: 0))
    arrow(.right, .shift)
    #expect(view.editor.state.selection.kind == .text, "There is no cell further right")
    arrow(.up, .shift)
    #expect(view.editor.state.selection.selectedCells.count == 2 || view.editor.state.selection.kind == .text)
  }

  @Test func selectsAndEditsSeveralCells() throws {
    let from = cell(1, 0), to = cell(2, 1)
    drag(from, [NSPoint(x: 20, y: 20), NSPoint(x: 30, y: 20), from.convert(NSPoint(x: to.bounds.midX, y: to.bounds.midY), from: to)])
    #expect(view.editor.state.selection.selectedCells.count == 4)
    note.view.toggleBold(nil)
    #expect(tableNode.child(2).child(1).child(0).child(0).marks.map(\.type.name) == ["bold"])
    #expect(tableNode.child(2).child(2).child(0).child(0).marks.isEmpty)

    // Other apps get rows and columns. The clipboard itself is left alone.
    let slice = doc.copySlice(view.editor.state.selection)
    #expect(BlockTextView.plainText(slice) == "Friday, out\t17:12\nSunday, back\t18:40")

    note.run(.merge)
    #expect(tableNode.child(1).child(0).colspan == 2 && tableNode.child(1).child(0).rowspan == 2)
    #expect(cell(1, 0).frame.height == cell(1, 1).frame.height + cell(2, 0).frame.height)
    note.run(.split)
    #expect(tableNode.child(2).childCount == 3)
    view.undo(nil)
    view.undo(nil)
    #expect(view.editor.state.selection.selectedCells.count == 4, "Undo brings the selection back")
    key("\u{7F}", code: 51)
    #expect(tableNode.childCount == 3 && tableNode.child(1).child(0).textContent.isEmpty)
    type("x")
    #expect(tableNode.textContent.contains("x"))

    click(cell(1, 0))
    click(cell(1, 2), .shift)
    #expect(view.editor.state.selection.selectedCells.count == 3)
    note.setCellColor(.green)
    #expect(tableNode.child(1).child(1).attrs["backgroundColor"]?.string == CellColor.green.rawValue)
    note.run(.deleteRow)
    #expect(tableNode.childCount == 2)
    note.run(.deleteTable)
    #expect(!doc.content.children.contains { $0.isTable } && !note.isInTable)
    #expect(window.firstResponder === view)
  }

  @Test func resizesColumns() throws {
    let handle = table.subviews.compactMap { $0 as? ColumnHandle }.first { $0.column == 0 }!
    let width = table.width(ofColumn: 0)
    drag(handle, [NSPoint(x: 4, y: 20), NSPoint(x: -20, y: 20), NSPoint(x: -56, y: 20)])
    #expect(table.width(ofColumn: 0) == width - 60)
    #expect(tableNode.child(1).child(0).columnWidths == [Int(width) - 60])
    #expect(table.frame.width == table.enclosingScrollView!.frame.width, "Other columns take up the space")
    view.undo(nil)
    #expect(table.width(ofColumn: 0) == width)
  }

  @Test func deletesASelectionThatEndsInATable() throws {
    let start = (view.string as NSString).range(of: "Ask Mira"), table = (view.string as NSString).range(of: "\u{FFFC}")
    view.setSelectedRange(NSRange(location: start.location, length: table.location + 1 - start.location))
    #expect(view.selectedRange().length == table.location + 1 - start.location, "The whole table is selected")
    let count = doc.childCount
    key("\u{7F}", code: 51)
    #expect(doc.childCount == count - 1 && !doc.content.children.contains { $0.isTable })
    view.undo(nil)
    #expect(doc == OpenNote.sample().view.editor.state.doc)
  }

  // MARK: Pictures

  private var picture: (pos: Int, node: Node) {
    var found: (Int, Node)?
    doc.nodesBetween(0, doc.content.size) { node, pos, _, _ in
      if node.type.name == "image" { found = found ?? (pos, node) }
      return true
    }
    return found!
  }
  private var pictureRect: NSRect { view.attachmentRect(at: view.projection.textLocation(picture.pos))! }
  private static func png(_ width: Int, _ height: Int) -> Data {
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return image.representation(using: .png, properties: [:])!
  }

  @Test func selectsAndResizesAPicture() throws {
    #expect(pictureRect.size == NSSize(width: 360, height: 203))
    drag(view, [NSPoint(x: pictureRect.midX, y: pictureRect.midY)])
    #expect(view.editor.state.selection.kind == .node)
    let frame = try #require(view.subviews.compactMap { $0 as? ImageFrame }.first)
    #expect(frame.frame.contains(pictureRect))

    let corner = NSPoint(x: pictureRect.maxX, y: pictureRect.maxY)
    drag(view, [corner, NSPoint(x: corner.x + 60, y: corner.y), NSPoint(x: corner.x + 120, y: corner.y)])
    #expect(picture.node.attrs["width"]?.int == 480 && picture.node.attrs["height"]?.int == 270)
    #expect(pictureRect.size == NSSize(width: 480, height: 270))
    #expect(view.editor.state.selection.kind == .node, "The picture stays selected")

    // It never gets wider than the text.
    drag(view, [NSPoint(x: pictureRect.maxX, y: pictureRect.maxY), NSPoint(x: pictureRect.maxX + 900, y: pictureRect.maxY)])
    #expect(pictureRect.width == view.textContainer!.size.width)
    view.undo(nil)
    view.undo(nil)
    #expect(pictureRect.width == 360)
    key("\u{7F}", code: 51)
    #expect(view.string.filter { $0 == "\u{FFFC}" }.count == 2, "Only the table and the divider are left")
  }

  @Test func addsPicturesFromFiles() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let good = folder.appending(path: "boat.png"), bad = folder.appending(path: "broken.png")
    try Self.png(800, 400).write(to: good)
    try Data("not a picture".utf8).write(to: bad)

    click(cell(1, 1))
    view.active.insertImages([good, bad].map { url in Result { try ImageFile(url) } })
    settle()
    let image = try #require(tableNode.child(1).child(1).child(0).lastChild)
    #expect(image.type.name == "image" && image.attrs["alt"]?.string == "boat.png" && image.attrs["width"]?.int == 360)
    #expect(image.attrs["src"]!.string!.hasPrefix("data:image/png;base64,"))
    #expect(note.error?.contains("broken.png") == true, "The unreadable file is reported")
    let shown = try #require(cell(1, 1).attachmentRect(at: (cell(1, 1).string as NSString).range(of: "\u{FFFC}").location))
    #expect(shown.width < 210 && abs(shown.width / shown.height - 2) < 0.1, "It fits the column and keeps its shape")
    view.undo(nil)
    #expect(doc == OpenNote.sample().view.editor.state.doc)

    // Pictures are not allowed in code.
    view.setSelectedRange((view.string as NSString).range(of: "shutter"))
    #expect(!view.insertImages([.success(try ImageFile(good))]))
    #expect(note.error?.contains("code") == true)
  }

  @Test func readsAndConvertsPictures() throws {
    let tiff = try ImageFile(NSBitmapImageRep(data: Self.png(20, 10))!.tiffRepresentation!, name: "scan.tiff")
    #expect(tiff.source.hasPrefix("data:image/png;base64,"), "Formats other apps cannot show are converted")
    #expect(NoteImage.load(tiff.source)?.size == NSSize(width: 20, height: 10))
    #expect(NoteImage.load("https://example.com/a.png") == nil, "Nothing is fetched from the web")
    #expect(NoteImage.load("data:image/png;base64,AAAA") == nil)
    let size = NSSize(width: 400, height: 200)
    #expect(ImageFrame.resized(size, by: NSSize(width: -390, height: 0), ratio: 2, limit: 600) == NSSize(width: 48, height: 24))
    #expect(ImageFrame.resized(size, by: NSSize(width: 10, height: 100), ratio: 2, limit: 660) == NSSize(width: 600, height: 300))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsSelections() throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let from = cell(1, 0), to = cell(2, 1)
    drag(from, [NSPoint(x: 20, y: 20), from.convert(NSPoint(x: to.bounds.midX, y: to.bounds.midY), from: to)])
    try snapshot(folder.appending(path: "cells.png"))
    drag(view, [NSPoint(x: pictureRect.midX, y: pictureRect.midY)])
    window.appearance = NSAppearance(named: .darkAqua)
    settle()
    try snapshot(folder.appending(path: "picture-dark.png"))
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsAfterScrolling() throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    try snapshot(folder.appending(path: "scroll-0.png"))
    view.scroll(NSPoint(x: 0, y: 500))
    try snapshot(folder.appending(path: "scroll-1.png"))
    view.scroll(NSPoint(x: 0, y: 0))
    try snapshot(folder.appending(path: "scroll-2.png"))
    click(cell(1, 1))
    key("\r", code: 36)
    type("a second line")
    try snapshot(folder.appending(path: "scroll-3.png"))
  }
  private func snapshot(_ url: URL) throws {
    settle()
    let content = window.contentView!
    let image = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
    content.cacheDisplay(in: content.bounds, to: image)
    try image.representation(using: .png, properties: [:])!.write(to: url)
  }
}
