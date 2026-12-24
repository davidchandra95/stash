import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor

/// Drives the whole note screen with real key and mouse events, in a window that is never shown.
@MainActor
struct AppWindowTests {
  private let note = OpenNote.sample()
  private let window: NSWindow
  private var view: NoteTextView { note.view }

  init() {
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1080, height: 820), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: NoteScreen(app: .sample(), note: note))
    window.contentView!.layoutSubtreeIfNeeded()
    window.makeFirstResponder(view)
    settle()
  }
  private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

  private func key(_ characters: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
      context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    window.firstResponder!.keyDown(with: event)
  }
  private func type(_ text: String) { for character in text { key(String(character)) } }
  private func returnKey(_ modifiers: NSEvent.ModifierFlags = []) { key("\r", code: 36, modifiers) }
  private var line: Node { view.editor.state.selection.start.parent }

  @Test func typesListsAndShortcuts() throws {
    view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
    type("- first")
    returnKey()
    type("second")
    key("\t", code: 48)
    let doc = view.editor.state.doc
    let list = doc.child(doc.childCount - 2)
    #expect(list.type.name == "mixedList")
    #expect(list.childCount == 1, "Tab nests the second item")
    #expect(list.textContent == "firstsecond")
    #expect(note.active == [.bullet])

    // Backspace straight after a shortcut brings the typed characters back.
    returnKey()
    returnKey()
    returnKey()
    #expect(view.editor.state.selection.start.depth == 1, "Return on empty items leaves the list")
    type("**bold**")
    #expect(line.textContent == "bold")
    key("\u{7F}", code: 51)
    #expect(line.textContent == "**bold**")

    while view.editor.canUndo { view.undo(nil) }
    #expect(view.editor.state.doc == OpenNote.sample().view.editor.state.doc)
  }

  @Test func clicksCheckboxesAndSections() throws {
    // Keep both markers in the window for cursor hit testing.
    window.setContentSize(NSSize(width: 1080, height: 1450))
    window.contentView!.layoutSubtreeIfNeeded()
    let checked = { note.view.editor.state.doc.child(1).child(1).attrs["checked"]?.bool }
    #expect(checked() == false)
    try click(blockContaining: "Charge both")
    #expect(checked() == true)
    try click(blockContaining: "Charge both")
    #expect(checked() == false)
    try click(blockContaining: "If it rains")
    #expect(!view.string.contains("maritime museum"), "A closed section hides its content")
    #expect(view.editor.state.doc.textContent.contains("maritime museum"), "The note keeps it")
    try click(blockContaining: "If it rains")
    #expect(view.string.contains("maritime museum"))
  }
  /// Clicks the marker in front of a block.
  private func click(blockContaining text: String) throws {
    let location = (view.string as NSString).range(of: text).location
    let layout = view.textLayoutManager!
    layout.ensureLayout(for: layout.documentRange)
    let position = layout.location(layout.documentRange.location, offsetBy: location)!
    let fragment = try #require(layout.textLayoutFragment(for: position) as? BlockFragment)
    let marker = try #require(fragment.markerRect)
    let origin = view.textContainerOrigin
    let point = NSPoint(
      x: origin.x + marker.midX, y: origin.y + fragment.layoutFragmentFrame.minY + marker.midY)
    let previous = NSCursor.current
    defer { previous.set() }
    view.updatePointer(at: view.convert(point, to: nil), modifiers: [])
    #expect(NSCursor.current == .pointingHand)
    #expect(view.pointer(at: point, modifiers: .shift) == .iBeam)
    view.mouseDown(
      with: NSEvent.mouseEvent(
        with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
  }

  @Test func highlightsOnlyTheInnermostList() {
    view.setSelectedRange((view.string as NSString).range(of: "Spare card"))
    #expect(note.active == [.bullet])
  }

  @Test func movesBetweenTitleAndNote() throws {
    view.setSelectedRange(NSRange(location: 0, length: 0))
    key("\u{F700}", code: 126, [.function, .numericPad])
    #expect(view.titleField.currentEditor() != nil, "Up from the first line reaches the title")
    returnKey()
    #expect(window.firstResponder === view, "Return in the title goes back to the note")
  }

  @Test func appliesToolbarFormats() throws {
    view.setSelectedRange(NSRange(location: 0, length: 0))
    note.apply(.heading)
    #expect(view.editor.state.doc.child(0).type.name == "heading")
    #expect(note.active == [.heading] && note.canUndo)
    note.apply(.heading)
    note.apply(.quote)
    #expect(view.editor.state.doc.child(0).type.name == "blockquote")
    view.undo(nil)
    #expect(view.editor.state.doc.child(0).type.name == "paragraph" && note.canRedo)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsTheWindow() throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    view.setSelectedRange(NSRange(location: 210, length: 0))
    for (name, appearance) in [("window-light", NSAppearance.Name.aqua), ("window-dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      settle()
      let content = window.contentView!
      let image = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
      content.cacheDisplay(in: content.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }
  }
}
