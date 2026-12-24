import AppKit
import PDFKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashModel
@testable import StashStorage

@MainActor @Suite(.serialized)
struct PDFTests {
  let folder = URL.temporaryDirectory.appending(path: "stash-pdf-\(UUID().uuidString)")
  let app = AppModel(library: Library())
  let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800), styleMask: .titled, backing: .buffered, defer: false)

  init() async throws {
    try await app.open(folder)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: MainWindow(app: app))
    host.sizingOptions = []
    window.contentView = host
    window.setContentSize(NSSize(width: 1280, height: 800))
    window.appearance = NSAppearance(named: .aqua)
    window.contentView?.layoutSubtreeIfNeeded()
  }
  private func finish() {
    app.leavePDF()
    window.contentView = nil
    try? FileManager.default.removeItem(at: folder)
  }
  private func fixture(_ file: String) -> URL {
    URL(filePath: #filePath).appending(path: "../../../../tests/pdf/fixtures/\(file).pdf").standardizedFileURL
  }
  private func open(_ file: String) async throws -> PDFReader {
    await app.importPDF(fixture(file))
    let reader = try #require(app.pdfs.reader)
    for _ in 0..<60 where reader.count == 0 && reader.error == nil { try await Task.sleep(for: .milliseconds(30)) }
    try await settle()
    return reader
  }
  private func settle() async throws {
    try await Task.sleep(for: .milliseconds(240))
    window.contentView?.layoutSubtreeIfNeeded()
  }

  @Test func searchFindsImportedPDFByName() async throws {
    defer { finish() }
    let reader = try await open("text")
    app.leavePDF()
    app.present(.search)
    try await settle()
    let field = try #require(window.firstResponder as? LineView)
    field.insertText("TEXT", replacementRange: NSRange(location: NSNotFound, length: 0))
    try await settle()
    try snapshot("pdf-search")
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    try await settle()
    #expect(app.overlay == nil && app.pdfs.reader?.item.id == reader.item.id)
  }

  @Test func deepBookmarksKeepTheDestinationAndSpaceForTheTitle() async throws {
    defer { finish() }
    let reader = try await open("text")
    let document = try #require(reader.view.document)
    let page = try #require(document.page(at: 2))
    let root = PDFOutline()
    var parent = root, path = IndexPath(), expanded = Set<IndexPath>()
    for i in 1...32 {
      let child = PDFOutline()
      child.label = "Chapter \(i) with a long descriptive title"
      parent.insertChild(child, at: 0)
      path.append(0)
      expanded.insert(path)
      parent = child
    }
    parent.destination = PDFDestination(page: page, at: .zero)
    let sibling = PDFOutline()
    sibling.label = "Appendix"
    root.insertChild(sibling, at: 1)
    document.outlineRoot = root
    let rows = PDFBookmarks.rows(root, expanded: expanded)
    try #require(rows.count == 33)
    #expect(rows[31].bookmark.destination?.page === page)
    #expect(rows[31].indent <= 64 && rows[32].indent == 0)
    #expect(Set(rows.map(\.id)).count == rows.count)
    expanded.remove(IndexPath(index: 0))
    #expect(PDFBookmarks.rows(root, expanded: expanded).map(\.name) == [rows[0].name, "Appendix"])
    expanded.insert(IndexPath(index: 0))
    let contents = PDFContents(reader: reader, dismissOnJump: true)
    let bookmarks = PDFBookmarks(root: root, contents: contents, expanded: expanded)
    let host = NSHostingView(rootView: VStack(alignment: .leading, spacing: 2) { bookmarks }.frame(width: 240))
    host.setFrameSize(host.fittingSize)
    try #require(host.bounds.width == 240 && host.bounds.height > 900)
    if let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] {
      let rect = CGRect(x: 0, y: host.isFlipped ? host.bounds.maxY - 380 : 0, width: 240, height: 380)
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: rect))
      host.cacheDisplay(in: rect, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: "deep-bookmarks.png"))
    }
  }

  @Test func contentsAndToolsKeepReadingPosition() async throws {
    defer { finish() }
    let reader = try await open("text")
    let view = try #require(window.contentView)
    let initial = view.convert(reader.view.bounds, from: reader.view)
    #expect(abs(initial.minY - 56) <= 1, "A single title bar and divider precede the page")
    reader.go(3)
    try await settle()
    reader.showsContents = true
    try await settle()
    try snapshot("contents")
    let withContents = view.convert(reader.view.bounds, from: reader.view)
    #expect(withContents.width < initial.width && withContents.minX >= 250)
    #expect(reader.position.page == 3)
    reader.showsContents = false
    try await settle()
    #expect(reader.position.page == 3)
    #expect(view.convert(reader.view.bounds, from: reader.view).width == initial.width)
    reader.go(reader.count)
    try await settle()
    let scroll = try #require(reader.view.documentView?.enclosingScrollView)
    let clip = scroll.contentView
    var end = clip.bounds
    end.origin.y = clip.isFlipped ? 1e8 : -1e8
    clip.scroll(to: clip.constrainBoundsRect(end).origin)
    try await settle()
    try snapshot("last-page")
    let last = try #require(reader.view.document?.page(at: reader.count - 1))
    let bounds = reader.view.convert(last.bounds(for: reader.view.displayBox), from: last)
    let bottom = view.convert(bounds, from: reader.view).maxY
    #expect(view.bounds.maxY - bottom >= 66, "Last line must clear the tools")
    #expect(await app.save())
  }

  @Test func shortcutCyclesBetweenPDFAndNoteTabs() async throws {
    defer { finish() }
    app.newNote(titled: "Keep open")
    let id = try #require(app.noteID)
    let reader = try await open("text")
    try await settle()
    try snapshot("tabs-pdf")
    app.cycleTab(1)
    try await settle()
    try snapshot("tabs-note")
    #expect(app.noteID == id && app.pdfs.reader == nil)
    app.cycleTab(-1)
    #expect(app.pdfs.reader?.item.id == reader.item.id)
  }

  @Test func capturesAndReopens() async throws {
    defer { finish() }
    let reader = try await open("text")
    #expect(reader.count == 6)
    #expect(app.library.notes.isEmpty)
    let page = try #require(reader.view.document?.page(at: 1))
    let selection = try #require(page.selection(for: NSRange(location: 0, length: 25)))
    reader.view.setCurrentSelection(selection, animate: false)
    let (citation, quote) = try #require(reader.capture(quote: true))
    #expect(citation.page == 2 && !citation.regions.isEmpty)
    #expect(PDFCitation(link: try #require(citation.link)) == citation)
    #expect(PDFCitation(link: citation.link! + "&page=3") == nil)
    #expect(PDFCitation(link: citation.link!.replacingOccurrences(of: "/v1/", with: "/v2/")) == nil)
    #expect(PDFCitation(link: citation.link!.replacingOccurrences(of: "page=2", with: "page=0")) == nil)
    await app.pdfAction(.quote)
    try await settle()
    let note = try #require(app.pdfNote)
    #expect(note.doc.plainText.contains("(p. 2)") && note.doc.plainText.contains(String(quote!.prefix(6))))
    #expect(app.library.notes.count == 1)
    let editor = note.view.editor
    let before = editor.state.selection
    await app.pdfAction(.reference)
    #expect(before == editor.state.selection)
    #expect(try editor.undo())
    #expect(note.doc.plainText.contains("(p. 2)"))
    #expect(try editor.redo())
    await app.pdfAction(.reference)
    let size = note.doc.childCount
    editor.placeCursor(near: note.doc.content.size - 1)
    try editor.perform { try $0.insertText("Keep this later writing"); return true }
    app.undoToast()
    #expect(note.doc.childCount == size - 1 && note.doc.plainText.contains("Keep this later writing"))
    await app.pdfAction(.reference)
    let inserted = note.doc.child(note.doc.childCount - 2)
    editor.placeCursor(near: note.doc.content.size - inserted.nodeSize - 1)
    try editor.perform { try $0.insertText("Changed link"); return true }
    app.undoToast()
    #expect(note.doc.plainText.contains("Changed link"))
    #expect(await app.save())
    app.open(note.id)
    #expect(app.note === note && app.pdfs.reader == nil)
    app.follow(.pdf(citation.link!), from: note.id, inNewTab: false)
    try await settle()
    #expect(app.pdfNote === note)
    #expect(app.pdfs.reader?.view.visiblePages.contains { $0.document?.index(for: $0) == 1 } == true)
    app.hidePDFNote()
    await app.pdfAction(.takeNotes)
    #expect(app.pdfNote === note && app.library.notes.count == 1)
    #expect(await app.save())
  }

  @Test func readingSurvivesRotationResizeAndRepeatImport() async throws {
    defer { finish() }
    let reader = try await open("rotated")
    let storage = try #require(app.storage)
    reader.zoom(.scale(2))
    reader.go(4)
    try await settle()
    let clip = try #require(reader.view.documentView?.enclosingScrollView?.contentView)
    let page = try #require(reader.view.document?.page(at: 3))
    #expect(reader.view.visiblePages.contains(page))
    let original = clip.bounds.origin
    clip.scroll(to: CGPoint(x: original.x + 100, y: original.y + (clip.isFlipped ? 160 : -160)))
    try await settle()
    let reading = reader.position
    #expect(reading.page == 4 && reading.y > 0.05 && reading.zoom == .scale(2))
    #expect(await app.save())
    let stored = try await storage.listPDFs()
    #expect(stored.documents.first?.reading == reading)
    app.leavePDF()
    window.setContentSize(NSSize(width: 900, height: 650))
    let restored = try await open("rotated")
    #expect(app.pdfs.library.documents.count == 1 && reader.item.id == restored.item.id)
    #expect(restored.position.page == 4 && restored.position.zoom == .scale(2))
    #expect(abs(restored.position.y - reading.y) < 0.01 && abs(restored.position.x - reading.x) < 0.01)
    await app.pdfAction(.takeNotes)
    try await settle()
    #expect(abs(restored.position.y - reading.y) < 0.01, "Expected \(reading), got \(restored.position)")
    #expect(await app.save())
  }

  @Test func searchesDistantPages() async throws {
    defer { finish() }
    let reader = try await open("large")
    #expect(reader.count == 300)
    reader.query = "Needle on the distant page"
    for _ in 0..<100 where reader.searching { try await Task.sleep(for: .milliseconds(50)) }
    try await settle()
    #expect(reader.matches.count == 1)
    #expect(reader.view.visiblePages.contains { $0.document?.index(for: $0) == 289 })
    reader.query = ""
    #expect(reader.matches.isEmpty)
    #expect(await app.save())
  }

  @Test func handlesImagesAndUnavailableFiles() async throws {
    defer { finish() }
    let scanned = try await open("scanned")
    #expect(scanned.count == 1 && scanned.capture(quote: true) == nil)
    await app.pdfAction(.reference)
    #expect(app.pdfNote?.doc.plainText.contains("(p. 1)") == true)
    let encrypted = try await open("encrypted")
    #expect(encrypted.error?.contains("Password") == true)
    let corrupt = try await open("corrupt")
    #expect(corrupt.error != nil)
    #expect(await app.save())
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsReader() async throws {
    defer { finish() }
    let reader = try await open("text")
    window.setContentSize(NSSize(width: 1280, height: 800))
    try await settle()
    try snapshot("single")
    let page = try #require(reader.view.document?.page(at: 0))
    reader.view.setCurrentSelection(page.selection(for: NSRange(location: 0, length: 55)), animate: false)
    await app.pdfAction(.quote)
    try await settle()
    for (name, appearance, width, height) in [("wide", NSAppearance.Name.aqua, 1280, 800), ("narrow", .darkAqua, 900, 650), ("compact", .aqua, 700, 650)] {
      window.appearance = NSAppearance(named: appearance)
      window.setContentSize(NSSize(width: width, height: height))
      try await settle()
      try snapshot("p5-\(name)")
    }
    app.pdfs.compactNote = false
    window.setContentSize(NSSize(width: 728, height: 480))
    try await settle()
    try snapshot("small-split")
    reader.showsContents = true
    try await settle()
    try snapshot("floating-contents")
    #expect(await app.save())
  }

  private func snapshot(_ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] else { return }
    let view = try #require(window.contentView)
    let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: image)
    let target = URL(filePath: folder).appending(path: "\(name).png")
    try image.representation(using: .png, properties: [:])!.write(to: target)
  }
}
