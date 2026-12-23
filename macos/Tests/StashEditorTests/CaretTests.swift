import AppKit
import Testing

@testable import StashDocument
@testable import StashEditor

/// Exercise the system insertion indicator without taking focus from another app.
@MainActor
private final class EditorWindow: NSWindow {
  override var isKeyWindow: Bool { true }
}

@MainActor
struct CaretTests {
  @Test func caretAfterReturn() async throws {
    let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400), styleMask: .titled, backing: .buffered, defer: false)
    let view = NoteTextView(try NoteEditor(Schema.notes.emptyDocument))
    let scroll = NSScrollView(frame: window.contentView!.bounds)
    window.contentView = scroll
    view.frame = scroll.bounds
    scroll.documentView = view
    window.makeFirstResponder(view)

    func measure() async throws -> NSRect {
      try await Task.sleep(for: .milliseconds(35))
      let indicator = try #require(view.subviews.compactMap { $0 as? NSTextInsertionIndicator }.first)
      #expect(window.firstResponder === view)
      #expect(!indicator.isHidden && indicator.displayMode != .hidden)
      let frame = indicator.frame
      #expect(frame.height > 0 && frame.minY >= view.visibleRect.minY && frame.maxY <= view.visibleRect.maxY + 1)
      return frame
    }

    func type(_ key: String, code: UInt16 = 0) async throws -> NSRect {
      let event = try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
        isARepeat: false, keyCode: code))
      view.keyDown(with: event)
      return try await measure()
    }

    let start = try await measure()
    let first = try await type("x", code: 7)
    #expect(abs(start.height - first.height) <= 1)
    #expect(abs(start.midY - first.midY) <= 1)
    let empty = try await type("\r", code: 36)
    let typed = try await type("a")
    #expect(abs(empty.height - typed.height) <= 1)
    #expect(abs(empty.midY - typed.midY) <= 1)
    #expect(empty.minY > first.maxY)
    let erased = try await type("\u{7f}", code: 51)
    #expect(view.string == "x\n\n")
    #expect(abs(erased.height - typed.height) <= 1)
    #expect(abs(erased.midY - typed.midY) <= 1)
    _ = try await type("a")
    for _ in 0..<10 {
      let blank = try await type("\r", code: 36)
      #expect(abs(blank.height - first.height) <= 1)
    }
    #expect(view.visibleRect.minY > 0)

    // Insert between two existing paragraphs.
    view.setSelectedRange(NSRange(location: 1, length: 0))
    let between = try await type("\r", code: 36)
    let filled = try await type("a")
    #expect(view.string.hasPrefix("x\na\na\n"))
    #expect(abs(between.height - filled.height) <= 1)
    #expect(abs(between.midY - filled.midY) <= 1)

    // A code block uses a separate TextKit paragraph for each line.
    _ = try await type("\r", code: 36)
    view.editor.usesShortcuts = true
    for _ in 0..<3 { _ = try await type("~", code: 50) }
    _ = try await type(" ", code: 49)
    try #require(view.editor.state.selection.start.parent.type.name == "codeBlock")
    _ = try await type("a")
    let codeLine = try await type("\r", code: 36)
    let codeText = try await type("a")
    #expect(abs(codeLine.height - codeText.height) <= 1)
    #expect(abs(codeLine.midY - codeText.midY) <= 1)
  }
}
