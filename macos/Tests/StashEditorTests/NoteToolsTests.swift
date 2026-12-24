import AppKit
import StashModel
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor

/// Finding in a note, links between notes, and notes side by side, in a real window.
@MainActor @Suite(.serialized)
struct NoteToolsTests {
  private let app = AppModel.sample()
  private let window: NSWindow

  init() async throws {
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let content = NSHostingView(rootView: MainWindow(app: app))
    content.sizingOptions = []
    window.contentView = content
    window.setContentSize(NSSize(width: 1240, height: 700))
    try await settle()
  }
  private func settle(_ seconds: Double = 0.15) async throws { try await Task.sleep(for: .seconds(seconds)) }
  private func key(_ characters: String, code: UInt16 = 0) async throws {
    window.firstResponder!.keyDown(with: NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    try await settle(0.01)
  }
  private func type(_ text: String) async throws { for character in text { try await key(String(character)) } }
  private func document(_ blocks: String...) throws -> Node { try Node(json: JSONValue(data: Data(#"{"type":"doc","content":[\#(blocks.joined(separator: ","))]}"#.utf8))) }
  private func p(_ text: String) -> String { #"{"type":"paragraph","content":[{"type":"text","text":"\#(text)"}]}"# }
  private func link(_ id: String) -> String { #"{"type":"paragraph","content":[{"type":"noteReference","attrs":{"noteId":"\#(id)","fallbackTitle":"Old name"}}]}"# }
  private func open(_ id: String, _ title: String, _ content: Node) async throws -> OpenNote {
    app.library.add(Note(id: id, title: title, notebookIDs: ["work"], content: content))
    app.open(id)
    try await settle()
    return try #require(app.note)
  }
  private func isVisible(_ note: OpenNote, _ position: Int) throws -> Bool {
    let rect = try #require(note.view.rect(at: position))
    return note.view.visibleRect.minY <= rect.minY && note.view.visibleRect.maxY >= rect.maxY
  }

  @Test func countsAndPreviewsChangeOnlyWhenTheDraftSettles() async throws {
    let note = try await open("reading", "Reading", document(p("One word"), p("Two")))
    var edits = 0
    note.onEdit = { edits += 1 }
    let first = note.counts
    #expect(first.words == 3 && first.characters == 11)
    note.view.editor.select(1)
    note.view.insertText("Café\u{a0}👨‍👧   ", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(note.counts == first && note.draft?.content === note.doc)
    #expect(app.library.note(note.id)?.text == "One word Two")
    note.view.editor.select(3)
    note.view.editor.select(1, 4)
    #expect(edits == 1, "Moving or selecting text must not restart an autosave")
    note.settle()
    #expect(note.counts.words == 5 && note.counts.characters == note.doc.textContent.utf16.count)
    #expect(app.library.note(note.id)?.text == "Café 👨‍👧 One word Two")
    note.view.undo(nil)
    note.settle()
    #expect(note.counts == first && app.library.note(note.id)?.text == "One word Two")
    #expect(edits == 2 && note.draft == nil)
  }

  // MARK: Finding

  @Test func findsAndReplaces() async throws {
    let filler = (0..<80).map { p("Line \($0)") }.joined(separator: ",")
    let table = #"{"type":"table","content":[{"type":"tableRow","content":[{"type":"tableCell","content":[\#(p("a needle here"))]},{"type":"tableCell","content":[\#(p("b"))]}]}]}"#
    let closed = #"{"type":"collapsible","attrs":{"collapsed":true},"content":[{"type":"collapsibleHeader","content":[\#(p("Closed"))]},{"type":"collapsibleBody","content":[\#(p("hidden needle"))]}]}"#
    let note = try await open("find", "Find", document(p("Needle first"), filler, table, filler, closed, p("end")))
    app.findInNote()
    for _ in 0..<40 where !(window.firstResponder is LineView) { try await settle(0.05) }
    #expect(window.firstResponder is LineView, "The field takes the cursor")
    try await type("needle")
    let finder = try #require(note.finder)
    #expect(finder.status == "1 of 3")
    try await key("\r", code: 36)
    #expect(finder.status == "2 of 3" && window.firstResponder is LineView)
    #expect(try isVisible(note, note.view.matches[1].from), "It scrolls to a match in a table")
    #expect(!note.view.string.contains("hidden needle"))
    try await key("\r", code: 36)
    #expect(note.view.string.contains("hidden needle"), "A closed section opens")
    #expect(try isVisible(note, note.view.matches[2].from))
    #expect(!note.canUndo, "Opening it to look inside doesn't change the note")
    app.moveMatch(1)
    #expect(finder.status == "1 of 3")

    finder.replacement = "pin"
    finder.replace()
    #expect(note.doc.firstChild?.textContent == "pin first" && finder.status == "1 of 2")
    #expect(finder.replaceAll() == "Replaced 2 matches" && finder.status == "None")
    #expect(note.view.string.contains("hidden pin"))
    note.view.undo(nil)
    try await settle(0.4)
    #expect(finder.count == 2, "All of them are one step, and what comes back is found again")
    try await key("\u{1B}", code: 53)
    #expect(note.finder == nil && window.firstResponder is BlockTextView)
    #expect(note.view.matches.isEmpty && !note.view.editor.state.selection.isEmpty, "The match stays selected")
  }
  @Test func followsTypingWhileFinding() async throws {
    let note = try await open("typing", "Typing", document(p("one two one")))
    note.view.find("one")
    #expect(note.view.matches.map(\.from) == [1, 9])
    note.view.editor.select(1)
    note.view.insertText("x ", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(note.view.matches.map(\.from) == [3, 11], "Marks move along at once")
    note.view.insertText("one ", replacementRange: NSRange(location: NSNotFound, length: 0))
    try await settle(0.5)
    #expect(note.view.matches.count == 3, "New ones are found after a pause")
  }

  // MARK: Links

  @Test func linksToANoteWhileTyping() async throws {
    let garden = try #require(app.library.note("garden"))
    let note = try await open("source", "Source", document(p("above"), p("See ")))
    note.view.editor.select(12)
    try await type("[[" + garden.title.prefix(4).lowercased())
    let picker = try #require(note.picker)
    #expect(picker.options.first?.noteID == "garden" && picker.options.last?.noteID == nil)
    #expect(note.linkList?.superview === note.view)
    let line = try #require(note.view.rect(at: picker.query.from)), list = try #require(note.linkList?.frame)
    #expect(list.height == CGFloat(picker.options.count) * 32 + 10, "Link suggestions use the same rows and insets as the action menu")
    #expect(list.minY == line.maxY + 6 && line.height > 10 && line.minX > list.minX - 1,
      "It is under the brackets: \(list) \(line)")
    let middle = note.view.convert(NSPoint(x: list.midX, y: list.minY + 24), to: window.contentView!.superview)
    #expect(window.contentView!.superview!.hitTest(middle)?.isDescendant(of: note.linkList!) == true, "The list gets its clicks")
    app.notePane = .info
    try await settle()
    let moved = try #require(note.view.rect(at: picker.query.from))
    #expect(note.linkList?.frame.minY == moved.maxY + 6 && note.linkList!.frame.maxX <= note.view.bounds.width, "It follows the page")
    app.notePane = nil
    try await key("\u{F701}", code: 125)
    #expect(picker.selected == 1 && window.firstResponder === note.view, "Arrows move in the list")
    try await key("\u{F700}", code: 126)
    try await key("\r", code: 36)
    #expect(note.doc.linkedNotes == ["garden"] && note.picker == nil && note.linkList?.superview == nil)
    #expect(note.doc.child(1).childCount == 2)

    try await type(" [[Brand new")
    #expect(note.picker?.options.map(\.noteID) == [nil])
    try await key("\t", code: 48)
    let made = try #require(app.library.notes.first { $0.title == "Brand new" })
    #expect(app.noteID == "source" && made.notebookIDs == ["work"] && note.doc.linkedNotes == ["garden", made.id])

    try await type(" [[x")
    try await key("\u{1B}", code: 53)
    try await type("y")
    #expect(note.picker == nil, "Escape leaves the brackets as text")
    #expect(note.doc.child(1).lastChild?.text == " [[xy")
  }
  @Test func linksFromATableCell() async throws {
    let table = #"{"type":"table","content":[{"type":"tableRow","content":[{"type":"tableCell","content":[\#(p("a"))]},{"type":"tableCell","content":[\#(p("b"))]}]}]}"#
    let note = try await open("cell", "Cell", document(table, p("end")))
    note.view.editor.select(5)
    note.view.focus()
    try await settle()
    try await type("[[")
    let picker = try #require(note.picker)
    try await key("\u{F701}", code: 125)
    try await key("\u{F701}", code: 125)
    try await key("\u{F700}", code: 126)
    #expect(picker.selected == 1 && note.picker === picker)
    try await key("\t", code: 48)
    #expect(note.doc.linkedNotes == [try #require(picker.options[1].noteID)] && note.doc.firstChild?.textContent == "ab")
  }
  @Test func makesTagsWhileTyping() async throws {
    let known = try #require(app.library.noteTags.first)
    let note = try await open("tags", "Tags", document(p("On ")))
    note.view.editor.select(4)
    try await type("#" + known.prefix(2))
    #expect(note.picker?.isForTags == true && note.linkList?.superview === note.view)
    #expect(note.picker?.options.first { $0.tag == known } != nil && note.picker?.options.last?.isNew == true)
    #expect(app.library.tagOptions(for: "g").first?.tag == "garden", "Tags that start with the letters come first")
    try await settle(1)
    #expect(note.picker != nil && note.linkList?.superview === note.view, "It stays while typing pauses")
    note.view.setSelectedRange(note.view.selectedRange())
    #expect(note.picker != nil, "It stays when the cursor is put where it was")
    note.picker!.selected = try #require(note.picker!.options.firstIndex { $0.tag == known })
    try await key("\r", code: 36)
    #expect(note.doc.tags == [known] && note.doc.childCount == 1 && note.picker == nil)
    #expect(note.doc.textContent == "On #" + known)

    try await type(" #Brand-new")
    #expect(note.picker?.options.map(\.title) == ["#brand-new"])
    try await key("\r", code: 36)
    #expect(note.doc.tags == [known, "brand-new"] && note.doc.textContent.hasSuffix("#Brand-new"), "It keeps its capitals")
    note.view.undo(nil)
    #expect(note.doc.tags == [known] && note.doc.textContent.hasSuffix("#Brand-new") && note.picker == nil)
    note.view.redo(nil)

    try await type(" #plain")
    try await key("\u{1B}", code: 53)
    #expect(note.picker == nil)
    try await type("er next")
    #expect(note.doc.tags == [known, "brand-new"], "A word that isn't chosen stays text")
    note.view.editor.select(note.doc.content.size - 7)
    try await settle()
    #expect(note.picker == nil, "Moving the cursor offers nothing")

    note.settle()
    #expect(app.library.note("tags")?.tags == ["brand-new", known].sorted())
    let place = try #require(note.view.rect(at: 6))
    let tagPoint = NSPoint(x: place.minX + 1, y: place.midY)
    #expect(note.view.pointer(at: tagPoint, modifiers: []) == .iBeam)
    #expect(note.view.pointer(at: tagPoint, modifiers: .command) == .pointingHand)
    #expect(note.view.click(at: tagPoint, withCommand: true))
    #expect(app.area == .notes && app.noteID == nil && app.noteFilter.tag == known)
    #expect(app.library.notes(in: app.scope, filter: app.noteFilter, sort: app.noteSort).contains { $0.id == "tags" })
  }
  @Test func linksAddresses() async throws {
    let note = try await open("addresses", "Addresses", document(p("See ")))
    func links() -> [String] {
      var links: [String] = []
      note.doc.descendants { node, _, _, _ in
        if let link = node.marks.first(where: { $0.type.name == "link" }) { links.append(node.text! + " > " + link.attrs["href"]!.string!) }
        return true
      }
      return links
    }
    note.view.editor.select(5)
    try await type("(https://example.com/a).")
    #expect(links().isEmpty)
    try await key("\r", code: 36)
    #expect(links() == ["https://example.com/a > https://example.com/a"])
    try await type("example.com ")
    #expect(links().last == "example.com > http://example.com")
    note.view.undo(nil)
    #expect(links().count == 1)

    let editor = note.view.editor
    editor.select(1)
    try editor.perform { try $0.insertLinkedText("at https://a.dev/x, notes.md and me@example.com\nnext ") }
    #expect(links().prefix(2) == ["https://a.dev/x > https://a.dev/x", "me@example.com > mailto:me@example.com"])
    editor.select(1, 3)
    #expect(try editor.perform { try $0.linkSelection(to: "https://example.com/b\n") })
    #expect(links().first == "at > https://example.com/b")
    #expect(try !editor.perform { try $0.linkSelection(to: "two words") })
  }
  @Test func followsLinksAndGoesBack() async throws {
    let target = try await open("target", "Target", document(p("Text")))
    let note = try await open("from", "From", document(p("above"), link("target")))
    #expect(app.tabs == ["from"])
    let start = note.view.editor.state.doc.firstChild!.nodeSize + 1
    var rect = try #require(note.view.rect(at: start))
    rect.origin.x += 8
    #expect(note.view.pointer(at: NSPoint(x: rect.minX, y: rect.midY), modifiers: []) == .pointingHand)
    #expect(note.view.click(at: NSPoint(x: rect.minX, y: rect.midY)))
    try await settle()
    #expect(app.noteID == "target" && app.tabs == ["target"] && app.previousNote?.id == "from")
    #expect(app.note !== target)
    // A link shows the title its note has now.
    app.note?.view.setTitle("Renamed")
    app.goBack()
    try await settle()
    #expect(app.noteID == "from" && app.note === note && app.previousNote == nil && app.tabs == ["from"])
    let shown = note.view.textStorage!.attribute(.attachment, at: 6, effectiveRange: nil) as? InlineAttachment
    #expect(shown?.title == "Renamed")
    app.goBack()
    #expect(app.noteID == nil)

    app.open("from")
    app.follow(.note("target"), from: "from", inNewTab: true)
    #expect(app.tabs == ["from", "target"] && app.previousNote == nil)
    app.trashNote("target")
    #expect(app.noteID == "from")
    app.follow(.note("target"), from: "from", inNewTab: false)
    #expect(app.noteID == "from" && app.toast?.action == "Restore")
    app.undoToast()
    #expect(app.noteID == "target" && app.library.note("target")?.isTrashed == false)
    app.follow(.note("nowhere"), from: "from", inNewTab: false)
    #expect(app.toast?.message == "That note was deleted")
  }
  @Test func pastesACopiedTaskLinkAndFollowsIt() async throws {
    let note = try await open("paste-task", "Plans", document(p("See ")))
    let task = try #require(app.library.task("task-1"))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    app.copyTaskLink(task.id, to: board)
    #expect(board.string(forType: .string) == "stash://task/task-1")
    #expect(Node.task(inLink: "stash://task/../x") == nil)
    note.view.editor.select(5)
    note.view.pasteText(from: board, linked: true)
    let reference = try #require(note.doc.firstChild?.lastChild)
    #expect(reference.type.name == "taskReference" && reference.label() == task.title)
    #expect(try await app.notesMentioning(task).contains(note.id))
    note.view.open(reference, inNewTab: false)
    #expect(app.area == .tasks && app.selectedTaskID == task.id)
    app.library.updateTask(task.id) { $0.title = "Renamed task" }
    let renamed = try #require(app.library.task(task.id))
    #expect(try await app.notesMentioning(renamed).contains(note.id))
  }

  @Test func pastesACopiedLink() async throws {
    let note = try await open("paste", "Paste", document(p("x")))
    let board = NSPasteboard.general, before = board.string(forType: .string)
    defer {
      board.clearContents()
      if let before { board.setString(before, forType: .string) }
    }
    app.copyLink(to: "garden")
    note.view.editor.select(2)
    note.view.pasteAsPlainText(nil)
    #expect(note.doc.linkedNotes == ["garden"] && note.doc.firstChild?.lastChild?.label() == app.library.note("garden")?.title)
  }

  // MARK: Side by side

  @Test func writesInTwoNotes() async throws {
    let first = try await open("left", "Left", document(p("left")))
    app.openBeside("garden")
    try await settle()
    let second = try #require(app.besideNote)
    #expect(app.noteID == "left" && second.view.window === window && app.writingNote === second)
    window.makeFirstResponder(first.view)
    #expect(app.writingNote === first, "Menus work on the note with the cursor")
    app.open("garden")
    #expect(app.notePane == nil && app.note === second, "A note is only open once")
    app.leaveNote()
    #expect(app.note == nil && app.openNote("left") == nil)
  }
  @Test func duplicatesAndEditsNotebooks() async throws {
    let before = app.library.notes.count
    app.duplicate("garden")
    try await settle()
    let copy = try #require(app.library.notes.last), garden = try #require(app.library.note("garden"))
    #expect(app.library.notes.count == before + 1 && copy.title == garden.title + " copy" && copy.id != garden.id)
    #expect(copy.content == garden.content && copy.notebookIDs == garden.notebookIDs && !copy.isPinned && copy.tags == garden.tags)

    app.scope = .notebook("work")
    app.editNotebook("work")
    var work = try #require(app.editedNotebook)
    (work.name, work.tint) = (" Studio ", .pink)
    app.save(work)
    #expect(app.library.notebook("work")?.name == "Studio" && app.library.notebook("work")?.tint == .pink && app.overlay == nil)
    app.askToDeleteNotebook("work")
    #expect(app.notebookBeingDeleted?.id == "work")
    let inside = app.library.notes(in: .notebook("work")).map(\.id)
    app.deleteNotebook("work", .init(includesChildren: true, trashesNotes: true))
    try await settle()
    #expect(app.library.notebook("work") == nil && app.scope == .all && inside.allSatisfy { app.library.note($0)?.isTrashed == true })
  }
  @Test func exportsANotebook() async throws {
    let folder = URL.temporaryDirectory.appending(path: "stash-export-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = Library()
    let top = library.addNotebook(named: "Trips", tint: .blue), sub = library.addNotebook(named: "2026/27", tint: .blue, parentID: top.id)
    let image = #"{"type":"paragraph","content":[{"type":"image","attrs":{"src":"data:image/png;base64,AAAA","alt":"Map"}}]}"#
    library.add(Note(id: "a", title: "Plan", notebookIDs: [top.id], content: try document(link("b"), image)))
    library.add(Note(id: "b", title: "Harbour?", notebookIDs: [sub.id], content: try document(link("a"), link("c"), image)))
    library.add(Note(id: "c", title: "Elsewhere", notebookIDs: [], content: try document(p("x"))))
    let exporter = Exporter(library: library) { $0.content! }
    for name in ["Trips", "Trips 2"] {
      let result = try await exporter.write(notebook: top, into: folder)
      #expect(result.place.lastPathComponent == name && result.count == 2 && result.failed.isEmpty)
    }
    func read(_ path: String) throws -> String { try String(contentsOf: folder.appending(path: path), encoding: .utf8) }
    #expect(try read("Trips/Plan.md") == "# Plan\n\n[Harbour?](2026-27/Harbour-.md)\n\n![Map](images/1.png)\n")
    #expect(try read("Trips/2026-27/Harbour-.md") == "# Harbour?\n\n[Plan](../Plan.md)\n\n[Elsewhere](upnote2://note/c)\n\n![Map](../images/1.png)\n")
    #expect(try Data(contentsOf: folder.appending(path: "Trips/images/1.png")).count == 3)
    let all = try await exporter.write(notebook: nil, into: folder)
    #expect(all.count == 3 && FileManager.default.fileExists(atPath: all.place.appending(path: "Trips/2026-27/Harbour-.md").path))
    try await exporter.write(library.note("a")!, asHTML: false, to: folder.appending(path: "One.md"))
    #expect(try read("One.md").contains("![Map](One%20images/1.png)"))
  }
}
