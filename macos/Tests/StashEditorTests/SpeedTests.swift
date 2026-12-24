import AppKit
import StashDocument
import StashModel
import Testing

@testable import Stash
@testable import StashEditor
@testable import StashStorage

private func speedDocument(_ characters: Int) throws -> Node {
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
  return doc
}

/// Measures the work done for each typed character, from key to drawn text, without a screen.
/// Set STASH_SPEED and use a release build.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SPEED"] != nil), arguments: [17_185, 149_481, 27_232, 217_856])
func typingSpeed(characters: Int) async throws {
  let doc = try speedDocument(characters)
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
  window.close()
}

/// The app's normal window, note loading, autosave and deferred updates. No forced bitmap
/// capture. A hidden window measures main-thread work, not the time to a displayed frame.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SPEED"] != nil), arguments: [17_185, 149_481])
func storedEditorSpeed(characters: Int) async throws {
  let folder = URL.temporaryDirectory.appending(path: "stash-speed-\(UUID().uuidString)", directoryHint: .isDirectory)
  defer { try? FileManager.default.removeItem(at: folder) }
  let app = AppModel(library: Library())
  try await app.open(folder)
  let storage = try #require(app.storage)
  let sample = Note(title: "Harbour weekend", notebookIDs: [], content: try speedDocument(characters))
  app.library.add(sample)
  try #require(await app.save())
  app.library.adopt(sample.id) { $0.content = nil }
  let window = try await ShellTests.window(app, NSSize(width: 1800, height: 1129))
  defer { window.close() }
  let clock = ContinuousClock()
  let start = clock.now
  app.open(sample.id)
  while app.note == nil && clock.now - start < .seconds(10) { try await Task.sleep(for: .milliseconds(1)) }
  let note = try #require(app.note)
  window.contentView!.layoutSubtreeIfNeeded()
  window.displayIfNeeded()
  let opened = clock.now
  let view = note.view
  try #require(view.window === window)
  let blocks = view.projection.blocks
  let middle = try #require(blocks[(blocks.count / 2)...].first { $0.node.type.name == "paragraph" && $0.length > 10 })
  view.setSelectedRange(NSRange(location: middle.textStart, length: 0))
  view.scrollRangeToVisible(view.selectedRange())
  note.focus()
  try await Task.sleep(for: .milliseconds(250))
  try #require(window.firstResponder === view)
  let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
    windowNumber: window.windowNumber, context: nil, characters: "x", charactersIgnoringModifiers: "x",
    isARepeat: false, keyCode: 7))
  var keys: [Double] = []
  let typing = clock.now, cpu = Darwin.clock()
  for i in 1...54 {
    let before = clock.now
    view.keyDown(with: event)
    window.contentView!.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    keys.append((clock.now - before) / .milliseconds(1))
    try await Task.sleep(until: typing + .milliseconds(100 * i), clock: .continuous)
  }
  let elapsed = (clock.now - typing) / .seconds(1)
  let percent = 100 * Double(Darwin.clock() - cpu) / Double(CLOCKS_PER_SEC) / elapsed
  keys.sort()
  print(String(format: "%d characters from disk: opened %.2f ms, key and layout median %.2f ms, 95%% %.2f ms, worst %.2f ms, CPU %.2f%%",
    characters, (opened - start) / .milliseconds(1), keys[27], keys[51], keys[53], percent))
  #expect(view.selectedRange() == NSRange(location: middle.textStart + keys.count, length: 0))
  #expect(note.doc.textContent.utf16.count == characters + keys.count)
  // Continuous typing should have saved at least one draft before the explicit flush.
  let autosaved = try await storage.file.content(of: sample.id)
  #expect(autosaved.textContent.utf16.count > characters)
  try #require(await app.save())
  let saved = try await storage.file.content(of: sample.id)
  #expect(saved == note.doc)
}

/// The same amount of prose as a few long paragraphs, or many short ones. This isolates
/// the edit and suggestion work from bitmap capture, disk I/O and the rest of the window.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SPEED"] != nil), arguments: [1, 200], [false, true])
func proseTypingSpeed(linesPerParagraph: Int, folded: Bool) throws {
  let line = "Write down the next step while the rest of the team reviews the plan. "
  let text = String(repeating: line, count: linesPerParagraph)
  let schema = Schema.notes
  let paragraphs = (0..<(2200 / linesPerParagraph)).map { _ in
    schema.nodes["paragraph"]!.create(nil, Fragment(schema.text(text)))
  }
  func heading(_ title: String) -> Node {
    schema.nodes["heading"]!.create(["level": .int(1)], Fragment(schema.text(title)))
  }
  let blocks = [heading("Earlier"), paragraphs[0], heading("Today")] + paragraphs.dropFirst()
  let doc = schema.nodes["doc"]!.create(nil, Fragment(blocks))
  let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 820),
    styleMask: .borderless, backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  defer { window.close() }
  let start = ContinuousClock.now
  let note = try OpenNote(id: "prose", title: "Meeting notes", doc: doc)
  let opened = ContinuousClock.now
  let view = note.view
  window.contentView = note.scroll
  note.focus()
  if folded { view.toggleHeading(at: 0) }
  note.scroll.layoutSubtreeIfNeeded()
  try #require(view.bounds.width > 600)
  let middle = view.projection.blocks[paragraphs.count / 2 + (folded ? 1 : 2)]
  view.setSelectedRange(NSRange(location: middle.textStart + text.utf16.count / 2, length: 0))
  view.scrollRangeToVisible(view.selectedRange())
  note.scroll.layoutSubtreeIfNeeded()
  var samples: [Double] = []
  for _ in 0..<100 {
    let before = ContinuousClock.now
    view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
    note.scroll.layoutSubtreeIfNeeded()
    samples.append((ContinuousClock.now - before) / .milliseconds(1))
  }
  samples.sort()
  print(String(format: "%d paragraphs of %d characters \(folded ? "with fold" : "without fold"): built editor %.2f ms, edit median %.2f ms, 95%% %.2f ms",
    paragraphs.count, text.utf16.count, (opened - start) / .milliseconds(1), samples[50], samples[95]))
  #expect(view.folds.ranges.isEmpty == !folded)
  #expect(note.doc.textContent.utf16.count == doc.textContent.utf16.count + samples.count)
  let caret = try #require(view.cursorLine)
  #expect(caret.minY >= view.writingRect.minY && caret.maxY <= view.writingRect.maxY)
}
