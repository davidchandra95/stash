import AppKit
import Testing

@testable import Stash
@testable import StashEditor
@testable import StashModel

@MainActor @Suite(.serialized)
struct PaperTests {
  @Test func switchingPaperRestylesOpenNotesAndKeepsEdits() async throws {
    let app = AppModel.sample()
    let previous = NSApplication.shared.appearance
    defer {
      Look.current.follow(Preferences())
      NSApp.appearance = previous
    }
    // Even with identical font and accent choices, the palette and serif face change.
    (app.preferences.mode, app.preferences.noteFont, app.preferences.accent) = (.light, .serif, .coral)
    app.open("garden")
    let window = try await ShellTests.window(app)
    defer { window.close() }
    let original = try #require(app.note)
    let doc = original.doc
    original.view.setSelectedRange(NSRange(location: 0, length: 0))
    original.view.insertText("New ", replacementRange: original.view.selectedRange())
    let edited = original.doc, selection = original.view.editor.state.selection
    #expect(edited != doc)
    let light = original.scroll.backgroundColor
    app.showSettings(.appearance)
    app.preferences.mode = .paper
    try await Task.sleep(for: .milliseconds(200))

    let paper = try #require(app.note)
    #expect(NSApp.appearance?.name == .aqua)
    #expect(paper.scroll.backgroundColor != light && paper.scroll.backgroundColor == Theme.background)
    #expect(paper.view.titleField.textColor == Theme.ink)
    #expect(paper.view.titleField.font?.fontName == "Georgia-Bold")
    #expect((paper.view.typingAttributes[.font] as? NSFont)?.fontName == "Georgia")
    #expect(Theme.font(size: 14, weight: .regular, code: true).isFixedPitch)
    #expect(paper.doc == edited && paper.view.editor.state.selection == selection && paper.canUndo)

    app.preferences.mode = .light
    app.dismissOverlay()
    try await Task.sleep(for: .milliseconds(200))
    let restored = try #require(app.note)
    #expect(restored.scroll.backgroundColor == light && restored.view.titleField.font?.fontName.contains("NewYork") == true)
    restored.view.undo(nil)
    #expect(restored.doc == doc)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsThemes() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let app = AppModel.sample()
    let window = try await ShellTests.window(app)
    let previous = NSApplication.shared.appearance
    defer {
      window.close()
      Look.current.follow(Preferences())
      NSApp.appearance = previous
    }
    let view = try #require(window.contentView)
    func draw(_ name: String) async throws {
      try await Task.sleep(for: .milliseconds(350))
      let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }
    app.open("garden")
    window.appearance = nil
    for (width, height) in [(1280, 800), (900, 650)] {
      window.setContentSize(NSSize(width: width, height: height))
      for mode in [Preferences.Mode.light, .paper, .dark] {
        let name = "\(mode.rawValue)-\(width)"
        app.showSettings(.appearance)
        try await Task.sleep(for: .milliseconds(200))
        app.preferences.mode = mode
        try await draw("\(name)-settings")
        app.dismissOverlay()
        try await draw("\(name)-note")
      }
    }
    app.preferences.mode = .paper
    app.preferences.activeAccent = .teal
    app.showsNoteList = false
    app.isFocusMode = true
    try await draw("paper-focus")
    app.isFocusMode = false
    window.setContentSize(NSSize(width: 1280, height: 800))
    app.openBeside("harbour")
    try await draw("paper-split")
    app.show(.home)
    try await draw("paper-home")
  }
}
