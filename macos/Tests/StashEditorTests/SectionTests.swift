import AppKit
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor

@MainActor @Suite(.serialized)
struct SectionTests {
  private let app = AppModel.sample()
  private let schema = Schema.notes
  private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 640), styleMask: .titled, backing: .buffered, defer: false)

  private func block(_ text: String, _ type: String = "paragraph", _ attrs: Attrs? = nil) -> Node {
    schema.nodes[type]!.create(attrs, Fragment(schema.text(text)))
  }
  private func heading(_ title: String, _ level: Int = 1) -> Node {
    block(title, "heading", ["level": .int(level)])
  }
  private func open(_ blocks: [Node]) throws -> OpenNote {
    let doc = schema.nodes["doc"]!.create(nil, Fragment(blocks))
    let note = try OpenNote(id: "sections", title: "Field notes", doc: doc)
    app.connectLinks(note)
    window.contentView = note.scroll
    note.view.frame.size = note.scroll.bounds.size
    note.view.focus()
    note.scroll.layoutSubtreeIfNeeded()
    return note
  }

  @Test func nestedFoldsAndSearch() throws {
    let parent = heading("Trip"), child = heading("Tickets", 2)
    let note = try open([parent, child, block("Train fare"), heading("Home"), block("Coffee")])
    let view = note.view, original = note.doc
    view.editor.select(parent.nodeSize + child.nodeSize + 3)
    view.toggleHeading(at: parent.nodeSize)
    #expect(view.editor.state.selection.head == parent.nodeSize + child.nodeSize - 1)
    view.hoverHeading(at: 0)
    let button = try #require(view.foldButtons[0])
    button.performClick(nil)
    #expect(!view.string.contains("Tickets") && view.string.contains("Home"))
    #expect(view.foldButtons[parent.nodeSize] == nil)
    view.toggleHeading(at: 0)
    #expect(view.string.contains("Tickets") && !view.string.contains("Train fare"))
    view.toggleHeading(at: 0)
    view.find("Train fare")
    #expect(view.string.contains("Train fare"))
    #expect(view.folds.ranges.isEmpty)
    #expect(note.doc == original)
    #expect(try !view.editor.undo())
  }

  @Test func cursorAndDestructiveKeysRespectHiddenText() throws {
    let first = heading("Day"), body = block("Hidden"), next = heading("Night")
    let note = try open([first, body, next, block("Visible")])
    let view = note.view, original = note.doc
    let end = first.nodeSize - 1, after = first.nodeSize + body.nodeSize + 1
    view.editor.select(end)
    view.toggleHeading(at: 0)
    view.doCommand(by: #selector(NSResponder.moveRight(_:)))
    #expect(view.editor.state.selection.head == after)
    #expect(!view.string.contains("Hidden"))
    view.press(.backspace)
    #expect(view.string.contains("Hidden"))
    view.editor.select(end)
    view.toggleHeading(at: 0)
    view.press(.delete)
    #expect(view.string.contains("Hidden"))
    view.toggleHeading(at: 0)
    view.editor.select(end - 1, after + 1)
    view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(view.string.contains("Hidden"))
    #expect(note.doc == original)
  }

  @Test func foldingWithFocusInATableReturnsFocusToHeading() throws {
    let table = try #require(OpenNote.sample().doc.content.children.first { $0.isTable })
    let title = heading("Data")
    let note = try open([title, table, block("End")])
    note.view.editor.select(title.nodeSize + 4)
    note.view.focus()
    #expect(window.firstResponder is CellTextView)
    note.view.toggleHeading(at: 0)
    #expect(window.firstResponder === note.view)
    #expect(note.view.editor.state.selection.head == title.nodeSize - 1)
    note.view.reveal(title.nodeSize + 4, atTop: true)
    #expect(note.view.folds.ranges.isEmpty)
    #expect(note.doc.child(1) == table)
  }

  @Test func enterAfterHiddenSectionAndUndo() throws {
    let first = heading("Day", 2), body = block("Hidden")
    let note = try open([first, body, heading("Night"), block("Visible")])
    let view = note.view, original = note.doc
    view.editor.select(first.nodeSize - 1)
    view.toggleHeading(at: 0)
    view.press(.enter)
    #expect(note.doc.child(1) == body)
    #expect(note.doc.child(2).attrs["level"]?.int == 2)
    #expect(view.editor.state.selection.head == first.nodeSize + body.nodeSize + 1)
    #expect(!view.string.contains("Hidden"))
    #expect(try view.editor.undo())
    #expect(note.doc == original)
    #expect(try view.editor.redo())
    #expect(note.doc.child(2).type.name == "heading")
  }

  @Test func duplicateHeadingSurvivesEditingAndReopening() throws {
    let suite = UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let title = heading("Repeat"), body = block("First"), pos = title.nodeSize + body.nodeSize
    let note = try open([title, body, title, block("Second")])
    note.rememberFolds(in: defaults)
    note.view.toggleHeading(at: pos)
    let restored = try open(note.doc.content.children)
    restored.rememberFolds(in: defaults)
    #expect(restored.view.string.contains("First") && !restored.view.string.contains("Second"))
    restored.view.editor.select(1)
    restored.view.insertText("A", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(restored.view.folds.ranges[pos + 1] != nil)
    restored.view.editor.select(pos + 2)
    restored.view.insertText("B", replacementRange: NSRange(location: NSNotFound, length: 0))
    restored.settle()
    let renamed = try open(restored.doc.content.children)
    renamed.rememberFolds(in: defaults)
    #expect(renamed.view.string.contains("BRepeat") && !renamed.view.string.contains("Second"))
    renamed.view.restoreFolds([])
    #expect(renamed.view.string.contains("Second"))
  }

  @Test func typingAroundNestedFoldsKeepsVisibleBlocksInPlace() throws {
    let intro = block("Start"), parent = heading("Trip"), child = heading("Tickets", 2)
    let note = try open([intro, parent, child, block("Fare"), heading("Home"), block("End")])
    let view = note.view
    view.toggleHeading(at: intro.nodeSize + parent.nodeSize)
    view.toggleHeading(at: intro.nodeSize)
    let untouched = view.projection.blocks[2].style
    func checkPositions() {
      let fresh = Projection(note.doc, folds: view.folds)
      #expect(view.projection.blocks.map(\.docStart) == fresh.blocks.map(\.docStart))
      #expect(view.projection.blocks.map(\.textStart) == fresh.blocks.map(\.textStart))
      #expect(view.projection.blocks.map(\.node) == fresh.blocks.map(\.node))
      #expect(view.projection.blocks[2].style === untouched)
      #expect(view.folds.ranges.count == 2)
      #expect(!view.string.contains("Tickets") && !view.string.contains("Fare"))
    }
    for index in [0, 1, 3] {
      view.editor.select(view.projection.blocks[index].docStart)
      view.insertText("🍎", replacementRange: NSRange(location: NSNotFound, length: 0))
      checkPositions()
    }
    #expect(try view.editor.undo())
    checkPositions()
    #expect(try view.editor.redo())
    checkPositions()
    view.toggleHeading(at: intro.nodeSize + 2)
    #expect(view.string.contains("Tickets") && !view.string.contains("Fare"))
    view.restoreFolds([])
    #expect(view.string.contains("Fare"))
  }

  private let source = "const name = \"🍎\";\n// Unit price\nconst cost = 4;"
  @Test func codeUsesUTF16AndChangingLanguageOnlyChangesAttributes() throws {
    let code = block(source, "codeBlock", ["language": .string("js")])
    let note = try open([code])
    let storage = note.view.textStorage!
    func color(_ token: String) -> NSColor? {
      let index = (storage.string as NSString).range(of: token).location
      return storage.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
    }
    #expect(color("const") != color("name"))
    #expect(color("🍎") != color("name"))
    #expect(color("4") != color("name"))
    #expect(color("//") == Theme.secondary)
    let handle = BlockHandle(note, try #require(WritingBlock(note.doc, at: 1)))
    let menu = try #require(handle.actions(note).first { $0.title == "Language" }?.children?())
    try #require(menu.first { $0.title == "Plain text" }).action()
    #expect(note.doc.child(0).textContent == source)
    #expect(color("const") == color("name"))
    #expect(try note.view.editor.undo())
    #expect(note.doc.child(0) == code)
    #expect(color("const") != color("name"))
  }

  @Test func highlightedLanguagesMatchTheMenu() {
    let samples = [
      "bash": "echo hello", "css": ".page { color: red; }", "go": "func main() {}", "javascript": "const x = 2",
      "json": #"{"count":1}"#, "markdown": "# Title", "python": "def greet():", "rust": "fn main() {}",
      "sql": "SELECT * FROM projects", "typescript": "let id: number = 1", "xml": "<title>Hello</title>", "yaml": "title: Hello",
    ]
    #expect(Set(samples.keys) == Set(CodeHighlight.languages.dropFirst()))
    for (language, snippet) in samples {
      let text = NSMutableAttributedString(string: snippet)
      CodeHighlight.apply(to: text, language: language)
      let colored = (0..<text.length).contains { text.attribute(.foregroundColor, at: $0, effectiveRange: nil) != nil }
      #expect(colored, "Missing colors for \(language)")
    }
  }

  @Test func codeHoverInNarrowEditor() throws {
    let note = try open([block(source, "codeBlock", ["language": .string("javascript")])])
    window.setContentSize(NSSize(width: 304, height: 420))
    note.scroll.layoutSubtreeIfNeeded()
    let first = try #require(note.view.rect(at: 1))
    note.hoverBlock(NSPoint(x: first.midX, y: first.midY))
    let button = try #require(note.handle?.copyButton)
    let layout = try #require(note.view.textLayoutManager)
    let fragment = try #require(layout.textLayoutFragment(for: layout.documentRange.location))
    let line = try #require(fragment.textLineFragments.first)
    let baseline = first.minY + line.glyphOrigin.y
    if let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] {
      let bounds = note.scroll.bounds
      let rep = try #require(note.scroll.bitmapImageRepForCachingDisplay(in: bounds))
      note.scroll.cacheDisplay(in: bounds, to: rep)
      try rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appendingPathComponent("p2-narrow.png"))
    }
    #expect(button.frame.maxY <= baseline - 14)
    #expect(note.view.visibleRect.contains(button.frame))
    note.hoverBlock(NSPoint(x: button.frame.midX, y: button.frame.midY))
    #expect(note.handle?.copyButton === button)
    note.hoverBlock(nil)
    #expect(button.superview == nil)
  }

  @Test func plainAndUnsupportedCodeStayPlain() {
    for name in ["plaintext", "mermaid", "not-a-language"] {
      let text = NSMutableAttributedString(string: source)
      CodeHighlight.apply(to: text, language: name)
      #expect(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) == nil)
    }
  }

  private func drawing(preview: String, revision: Int = 3) -> Node {
    schema.nodes["drawing"]!.create(["data": .object([
      "version": .int(1), "revision": .int(3), "previewRevision": .int(revision), "preview": .string(preview),
      "scene": .object(["preserve": .bool(true)]),
    ])])
  }
  private func png() throws -> String {
    let image = NSImage(size: NSSize(width: 240, height: 80), flipped: false) { _ in
      NSColor.systemBlue.setFill()
      NSBezierPath(roundedRect: NSRect(x: 0, y: 10, width: 90, height: 60), xRadius: 12, yRadius: 12).fill()
      NSColor.systemOrange.setFill()
      NSBezierPath(ovalIn: NSRect(x: 160, y: 5, width: 70, height: 70)).fill()
      return true
    }
    let tiff = try #require(image.tiffRepresentation)
    let rep = try #require(NSBitmapImageRep(data: tiff))
    let data = try #require(rep.representation(using: .png, properties: [:]))
    return "data:image/png;base64," + data.base64EncodedString()
  }

  @Test func redrawsReuseTheLoadedPictureAtTheCurrentSize() async throws {
    let preview = try png()
    let note = try open([drawing(preview: preview), block("After")])
    let view = note.view
    let attachment = try #require(view.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) as? ImageAttachment)
    let picture = try #require(attachment.picture)
    let offscreen = ImageAttachment(drawing(preview: preview))
    #expect(!offscreen.uses(picture))
    #expect(offscreen.picture === picture && offscreen.uses(picture))
    let position = try #require(view.textLayoutManager?.documentRange.location)
    func rendered(_ width: CGFloat) throws -> NSImage {
      let rect = CGRect(x: 0, y: 0, width: width, height: width / 3)
      return try #require(attachment.image(for: rect, attributes: [:], location: position, textContainer: view.textContainer))
    }
    let loading = picture.pixels == nil ? try rendered(180) : nil
    for _ in 0..<100 where picture.pixels == nil { try await Task.sleep(for: .milliseconds(10)) }
    try #require(picture.pixels != nil)
    let original = try rendered(180)
    #expect(original !== loading)
    #expect(try rendered(180) === original)
    let smaller = try rendered(120)
    #expect(smaller !== original && smaller.size == NSSize(width: 120, height: 40))
    #expect(try rendered(120) === smaller)
    let bitmap = try #require(smaller.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) })
    #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 6, y: bitmap.pixelsHigh / 2)).alphaComponent > 0.9)
    #expect(try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)).alphaComponent < 0.1)
  }

  @Test func drawingOnlyShowsItsCurrentEmbeddedImage() throws {
    let preview = try png(), current = drawing(preview: preview)
    let note = try open([current, block("After")])
    let image = try #require(note.view.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) as? ImageAttachment)
    #expect(image.picture != nil)
    #expect(ImageAttachment(drawing(preview: preview, revision: 2)).picture == nil)
    #expect(ImageAttachment(drawing(preview: "https://example.org/file.png")).picture == nil)
    #expect(ImageAttachment(drawing(preview: "data:image/png;base64,iVBORw0KGgo=")).picture == nil)
    note.view.editor.select(current.nodeSize + 1)
    note.view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(note.doc.child(0) == current)
    #expect(try note.view.editor.undo())
    #expect(note.doc.child(0) == current)
    let original = try #require(WritingBlock(note.doc, at: 0))
    #expect(note.runWriting { try $0.changeBlock(original, .down) })
    #expect(note.doc.child(1) == current)
    #expect(try note.view.editor.undo())
    #expect(note.runWriting { try $0.changeBlock(original, .duplicate) })
    #expect(note.doc.child(1).attrs["data"] == current.attrs["data"])
    #expect(note.doc.child(1).attrs["id"] != current.attrs["id"])
    #expect(note.runWriting { try $0.changeBlock(original, .delete) })
    #expect(note.doc.child(0).attrs["data"] == current.attrs["data"])
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func sectionSnapshots() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let preview = try png(), title = heading("Earlier ideas"), body = block("Hidden")
    let code = block(source, "codeBlock", ["language": .string("javascript")])
    let note = try open([title, body, heading("Orchard", 1), code, drawing(preview: preview), drawing(preview: preview, revision: 1), block("Next steps")])
    note.view.toggleHeading(at: 0)
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(150))
      let point = try #require(note.view.rect(at: title.nodeSize + body.nodeSize + note.doc.child(2).nodeSize + 1))
      note.hoverBlock(NSPoint(x: point.midX, y: point.midY))
      note.scroll.layoutSubtreeIfNeeded()
      let bounds = note.scroll.bounds
      let rep = try #require(note.scroll.bitmapImageRepForCachingDisplay(in: bounds))
      note.scroll.cacheDisplay(in: bounds, to: rep)
      try rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("p2-\(name).png"))
    }
  }
}
