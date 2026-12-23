import AppKit
import StashDocument
import Testing

@testable import StashEditor

/// Measures the work done for each typed character, from key to drawn text, without a screen.
/// Set `STASH_SPEED` and use a release build: `swift test -c release --filter typingSpeed`.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SPEED"] != nil), arguments: [17_000, 150_000])
func typingSpeed(characters: Int) throws {
  let sample = URL(filePath: #filePath).appending(path: "../../../Sources/Stash/Resources/sample.json")
    .standardizedFileURL
  let json = try JSONValue(data: Data(contentsOf: sample))
  var blocks: [JSONValue] = []
  while try Node(json: .object(["type": .string("doc"), "content": .array(blocks + json["content"]!.array!)]))
    .textContent.utf16.count < characters
  {
    // Grow quickly. The exact size is reported below.
    blocks += blocks.isEmpty ? json["content"]!.array! : blocks
  }
  let doc = try Node(json: .object(["type": .string("doc"), "content": .array(blocks)]))
  let clock = ContinuousClock()
  var view: NoteTextView!
  let opening = try clock.measure { view = NoteTextView(try NoteEditor(doc)) }
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1080, height: 820), styleMask: .borderless, backing: .buffered,
    defer: false)
  window.isReleasedWhenClosed = false
  let scroll = NSScrollView(frame: window.contentLayoutRect)
  scroll.documentView = view
  window.contentView = scroll
  view.frame.size.width = 1080
  let middle = view.projection.blocks[view.projection.blocks.count / 2]
  view.setSelectedRange(NSRange(location: middle.textStart, length: 0))
  view.scrollRangeToVisible(view.selectedRange())
  let image = view.bitmapImageRepForCachingDisplay(in: view.visibleRect)!

  func measure(_ name: String, _ typing: () -> BlockTextView) {
    var edit: [Double] = [], total: [Double] = []
    for index in 0..<300 {
      let start = clock.now
      if index % 30 == 29 {
        typing().doCommand(by: #selector(NSResponder.insertNewline(_:)))
      } else {
        typing().insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
      }
      let edited = clock.now
      view.layoutSubtreeIfNeeded()
      view.textLayoutManager!.textViewportLayoutController.layoutViewport()
      view.cacheDisplay(in: view.visibleRect, to: image)
      edit.append((edited - start) / .milliseconds(1))
      total.append((clock.now - start) / .milliseconds(1))
    }
    let summary = { (values: [Double]) in
      let sorted = values.sorted()
      return String(format: "median %.2f ms, 95%% %.2f ms, worst %.2f ms", sorted[150], sorted[285], sorted[299])
    }
    print("  \(name), edit and text update: \(summary(edit))")
    print("  \(name), with layout and drawing the whole window: \(summary(total))")
  }
  print("\(doc.textContent.utf16.count) characters, \(view.projection.blocks.count) blocks, opened in \(opening)")
  measure("In text") { view }

  // The table nearest the middle, with the cell scrolled into view.
  let shown = view.projection.blocks
  let table = shown[(shown.count / 2)...].first { $0.table != nil }!
  view.scrollToVisible(view.attachmentRect(at: table.textStart)!)
  view.layoutSubtreeIfNeeded()
  let cell = table.table!.view.cellViews[4]
  window.makeFirstResponder(cell)
  cell.setSelectedRange(NSRange(location: 0, length: 0))
  measure("In a table cell") { view.active }
  #expect(view.active === cell)
}
