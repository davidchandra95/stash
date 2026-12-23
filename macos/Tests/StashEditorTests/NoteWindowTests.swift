import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor
@testable import StashModel

/// Notes in windows of their own, closing the main window, and the panel of the menu bar. No window is ever shown.
@MainActor @Suite(.serialized)
struct NoteWindowTests {
  @MainActor private final class Forward { var windows: [NSWindow] = [] }
  private let app = AppModel.sample()
  private let window: NSWindow
  private let forward = Forward()

  init() async throws {
    window = Self.window(NSHostingView(rootView: MainWindow(app: app)), NSSize(width: 1240, height: 840))
    app.bringForward = { [forward] in forward.windows.append($0) }
    try await settle()
  }
  private static func window<Content: View>(_ content: NSHostingView<Content>, _ size: NSSize, dark: Bool = false) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    content.sizingOptions = []
    window.contentView = content
    window.setContentSize(size)
    return window
  }
  private func settle(_ seconds: Double = 0.2) async throws { try await Task.sleep(for: .seconds(seconds)) }
  private func type(_ text: String, in note: OpenNote) { note.view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
  /// As if a window got or lost the focus.
  private func focus(_ own: NoteWindow?) {
    if let own { own.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification)) } else { app.keyNoteID = nil }
  }

  @Test func movesANoteToItsOwnWindowAndBack() async throws {
    app.open("harbour")
    app.open("garden", inNewTab: true)
    try await settle()
    let before = try #require(app.note)
    before.focus()
    type("Typed before. ", in: before)
    app.openInWindow("garden")
    try await settle()
    let own = try #require(app.noteWindows["garden"]), note = try #require(app.openNote("garden"))
    #expect(forward.windows == [own.window])
    #expect(app.tabs == ["harbour"] && app.noteID == "harbour", "It is only in one place")
    #expect(note.view.window === own.window && app.note?.view.window === window)
    #expect(own.window.firstResponder === note.view && own.window.title == app.library.note("garden")?.displayTitle)
    #expect(note.canUndo && app.library.note("garden")?.content == note.doc, "Nothing typed is lost")

    // Asking for it again shows the window it has.
    app.open("garden")
    app.openBeside("garden")
    app.openInWindow("garden")
    #expect(forward.windows.count == 4 && forward.windows.allSatisfy { $0 === own.window } && app.noteID == "harbour" && app.notePane == nil)

    // The menus work on the window with the focus.
    #expect(app.writingNote === app.note)
    focus(own)
    #expect(app.writingNote === note)
    app.findInNote()
    #expect(note.finder != nil && app.note?.finder == nil)
    app.say("Here")
    #expect(app.toast?.place == .note("garden"))
    // A new look keeps it there.
    app.preferences.textSize = .large
    try await settle()
    #expect(app.openNote("garden") !== note && app.openNote("garden")?.view.window === own.window)

    let typed = note.doc
    app.openInMainWindow("garden")
    try await settle()
    let back = try #require(app.note)
    #expect(app.noteWindows.isEmpty && app.keyNoteID == nil && app.tabs == ["harbour", "garden"] && back.id == "garden" && back.view.window === window)
    back.view.undo(nil)
    #expect(back.doc != typed, "Undo still knows what was typed before")
    app.preferences.textSize = .medium
  }

  @Test func savesWhenItsWindowCloses() async throws {
    app.openInWindow("garden")
    try await settle()
    let own = try #require(app.noteWindows["garden"]), note = try #require(app.openNote("garden"))
    #expect(app.noteID == nil && app.tabs.isEmpty)
    type("Just typed. ", in: note)
    own.window.close()
    #expect(app.noteWindows.isEmpty && app.openNote("garden") == nil)
    #expect(app.library.note("garden")?.content == note.doc)
    // Nothing was written in this one.
    app.newNote()
    let id = try #require(app.noteID)
    app.openInWindow(id)
    #expect(app.library.note(id) != nil && app.noteID == nil)
    app.noteWindows[id]?.window.close()
    #expect(app.library.note(id) == nil)
  }

  @Test func followsLinksAndCommandsFromAWindow() async throws {
    app.openInWindow("garden")
    let own = try #require(app.noteWindows["garden"])
    focus(own)
    app.follow(.note("harbour"), from: "garden", inNewTab: false)
    #expect(app.noteWindows["harbour"] != nil && app.noteID == nil, "The next note gets a window as well")
    #expect(app.noteWindows["harbour"]?.window.frame.minX == own.window.frame.minX + 28)
    // What belongs to the main window brings it forward.
    forward.windows = []
    app.follow(.tag("trip"), from: "garden", inNewTab: false)
    #expect(forward.windows == [window] && app.area == .notes && app.noteFilter.tag == "trip")
    focus(own)
    app.present(.search)
    #expect(forward.windows.count == 2 && app.overlay == .search)
    app.dismissOverlay()
    // Without the note there is no window.
    app.trashNote("garden")
    #expect(app.noteWindows["garden"] == nil && app.toast?.place == .main)
    focus(nil)
    forward.windows = []
    app.show(.tasks)
    #expect(forward.windows.isEmpty, "Nothing moves while the main window has the focus")
  }

  @Test func keepsRunningWithoutTheMainWindow() async throws {
    app.openInWindow("garden")
    app.closeMain()
    #expect(app.isMainClosed)
    forward.windows = []
    app.present(.quickAdd)
    #expect(!app.isMainClosed && forward.windows == [window])
  }

  @Test func keepsQuickNotes() {
    let count = app.library.notes.count
    app.keepNote(titled: "  ")
    #expect(app.library.notes.count == count)
    app.keepNote(titled: " Ask about the roof ")
    let note = app.library.notes.last
    #expect(note?.title == "Ask about the roof" && app.noteID == nil && app.toast?.action == "Open")
    app.undoToast()
    #expect(app.noteID == note?.id)
  }

  /// Set `STASH_SNAPSHOTS` to a folder.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsWindows() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    func save(_ view: NSView, _ name: String) throws {
      let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }
    for (suffix, dark) in [("", false), ("-dark", true)] {
      let app = AppModel.sample()
      app.bringForward = { _ in }
      app.openInWindow("harbour")
      let own = app.noteWindows["harbour"]!.window
      own.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      var views: [(NSView, String)] = [(own.contentView!, "note-window")]
      var windows: [NSWindow] = []
      for (page, name) in [(MenuBarView.Page.today, "menu-today"), (.notes, "menu-notes")] {
        let window = Self.window(NSHostingView(rootView: MenuBarView(app: app, page: page)), NSSize(width: 340, height: 480), dark: dark)
        window.styleMask = .borderless
        windows.append(window)
        views.append((window.contentView!, name))
      }
      try await settle(0.6)
      for (view, name) in views { try save(view, name + suffix) }
      own.setContentSize(NSSize(width: 480, height: 360))
      try await settle()
      try save(own.contentView!, "note-window-small" + suffix)
    }
    let icon = NSImage(size: NSSize(width: 144, height: 144), flipped: false) { rect in
      NSColor.white.setFill()
      rect.fill()
      MenuBar.icon.draw(in: rect)
      return true
    }
    try NSBitmapImageRep(data: icon.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "menu-icon.png"))
  }
}
