import AppKit
import StashDocument
import Testing

@testable import Stash
@testable import StashEditor

/// Measures the work done for each typed character, from key to drawn text, without a screen.
/// Set `STASH_SPEED` and use a release build: `swift test -c release --filter typingSpeed`.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SPEED"] != nil), arguments: [17_185, 149_481, 27_232, 217_856])
func typingSpeed(characters: Int) async throws {
  let sample = URL(filePath: #filePath).appending(path: "../../../Sources/Stash/Resources/sample.json")
    .standardizedFileURL
  let json = try JSONValue(data: Data(contentsOf: sample))
  let base = try Node(json: json)
  var blocks: [JSONValue] = []
  let size = base.textContent.utf16.count
  for _ in 0..<(characters / size) { blocks += json["content"]!.array! }
  if characters % size != 0 {
    let text = String(repeating: "a", count: characters % size)
    blocks.append(.object(["type": .string("paragraph"), "content": .array([.object(["type": .string("text"), "text": .string(text)])])]))
  }
  let doc = try Node(json: .object(["type": .string("doc"), "content": .array(blocks)]))
  #expect(doc.textContent.utf16.count == characters)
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
  view.toolbarInset = WritingDock.inset
  view.frame.size.width = 1080
  window.makeFirstResponder(view)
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
  if characters == 17_185 || characters == 149_481 {
    // Process time includes layout callbacks between keystrokes. No live library
    // or screen capture is involved. This is not input-to-display latency.
    let start = clock.now, cpu = Darwin.clock()
    for key in 1...54 {
      view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
      view.layoutSubtreeIfNeeded()
      view.textLayoutManager!.textViewportLayoutController.layoutViewport()
      view.cacheDisplay(in: view.visibleRect, to: image)
      try await Task.sleep(until: start + .milliseconds(100 * key), clock: .continuous)
    }
    let seconds = (clock.now - start) / .seconds(1)
    let percent = 100 * Double(Darwin.clock() - cpu) / Double(CLOCKS_PER_SEC) / seconds
    print(String(format: "  Offscreen process CPU at 10 keys/s: %.2f%%", percent))
  }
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
