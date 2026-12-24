import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashModel

@MainActor @Suite(.serialized)
struct NotebookPickerTests {
  private let library = Library(notebooks: [
    Notebook(id: "personal", name: "Personal", tint: .lime),
    Notebook(id: "read", name: "To Read", tint: .lime, parentID: "personal"),
    Notebook(id: "projects", name: "Fun Projects", tint: .lime),
    Notebook(id: "work", name: "Work", tint: .blue),
    Notebook(id: "chain", name: "chain-gate", tint: .lime, parentID: "work"),
    Notebook(id: "job", name: "Job Prep", tint: .teal, parentID: "work"),
    Notebook(id: "ideas", name: "Ideas", tint: .teal, parentID: "job"),
    Notebook(id: "learn", name: "Learning", tint: .amber),
    Notebook(id: "more", name: "Ideas", tint: .coral, parentID: "learn"),
  ])

  @Test func creatingInsideAnotherNotebook() async throws {
    let app = AppModel.sample()
    let parent = app.library.addNotebook(named: "Research", tint: .blue)
    app.open(parent)
    var draft = app.notebookDraft()
    #expect(draft.parentID == parent.id)
    draft.tint = .pink
    var closed = false
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 344, height: 310), styleMask: .borderless, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: NotebookForm(app: app, draft: draft) { closed = true })
    window.contentView = host
    for dark in [false, true] {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      try await Task.sleep(for: .milliseconds(160))
      try snapshot(host, "new-notebook", dark)
    }
    let field = try #require(window.firstResponder as? LineView)
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(!closed)
    field.insertText("  Drafts  ", replacementRange: NSRange(location: NSNotFound, length: 0))
    try await Task.sleep(for: .milliseconds(60))
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    let child = try #require(app.library.children(of: parent.id).first)
    #expect(closed && child.name == "Drafts" && child.tint == .pink)
    #expect(app.scope == .notebook(child.id))
    var nested = app.notebookDraft()
    #expect(nested.parentID == child.id)
    nested.name = "Travel"
    app.addNotebook(nested)
    let leaf = try #require(app.library.children(of: child.id).first)
    #expect(app.library.notebookPath(to: leaf.id).map(\.id) == [parent.id, child.id, leaf.id])
    #expect(app.scope == .notebook(leaf.id))
    let note = app.library.addNote(titled: "Packing", in: leaf.id)
    #expect(app.library.notes(in: .notebook(parent.id)).map(\.id) == [note.id])
    app.library.updateNotebook(parent.id) { $0.rootID = "linked" }
    #expect(app.notebookDraft().parentID == nil)
    #expect(app.notebookDraft(in: parent.id).parentID == parent.id)
  }

  @Test func editingPreservesContentsAndPosition() async throws {
    let app = AppModel.sample()
    let target = try #require(app.library.notebook("beds"))
    app.open(target)
    app.editNotebook(target.id)
    let item = try #require(app.editedNotebook)
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 344, height: 250), styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    let host = NSHostingView(rootView: NotebookForm(app: app, draft: item, editing: true) { app.editedNotebook = nil })
    window.contentView = host
    try await Task.sleep(for: .milliseconds(180))
    try snapshot(host, "edit-notebook", false)
    let field = try #require(window.firstResponder as? LineView)
    #expect(field.selectedRange().length == item.name.utf16.count)
    field.insertText("  Seedlings ", replacementRange: NSRange(location: NSNotFound, length: 0))
    try await Task.sleep(for: .milliseconds(80))
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    let saved = try #require(app.library.notebook(target.id))
    #expect(saved.name == "Seedlings" && saved.parentID == target.parentID)
    #expect(app.editedNotebook == nil && app.scope == .notebook(target.id))
    #expect(app.library.notes(in: app.scope).map(\.id) == ["garden"])
    app.library.updateNotebook(target.id) { $0.rootID = "linked" }
    app.editNotebook(target.id)
    #expect(app.editedNotebook == nil)
  }

  @Test func destinationsAndSearch() throws {
    let options = NotebookOptions(library, current: "work") { _ in }
    #expect(options.rows.first?.id == nil)
    #expect(options.visible("", collapsed: ["work"]).compactMap(\.id) == ["personal", "read", "projects", "work", "learn", "more"])
    #expect(options.visible("IDEAS", collapsed: ["work"]).map(\.path) == ["Work › Job Prep", "Learning"])
    #expect(options.visible("work ideas", collapsed: ["work"]).compactMap(\.id) == ["ideas"])
    #expect(options.visible("unknown", collapsed: []).isEmpty)
    library.updateNotebook("read") { $0.rootID = "link" }
    let folder = NotebookOptions(library, current: "read", linked: true) { _ in }
    #expect(folder.rows.first?.depth == 0 && folder.rows.first?.path == "")
    library.updateNotebook("personal") { $0.rootID = "link" }
    let linked = NotebookOptions(library, current: "read", linked: true) { _ in }
    #expect(linked.rows.map(\.id) == ["personal", "read"])
    let regular = NotebookOptions(library, current: nil, linked: false) { _ in }
    #expect(regular.rows.first?.id == nil)
    #expect(!regular.rows.contains { $0.id == "read" })
  }

  @Test func notebookRowsMatchActionMenuRows() {
    let options = NotebookOptions(library, current: "work") { _ in }
    var items = options.rows.map { MenuChoice($0.title, "notebook") {} }
    items.insert(.divider, at: 1)
    let menu = NSHostingView(rootView: DropdownList(items: items, width: 282) {})
    let picker = NSHostingView(rootView: NotebookPicker(options: options) {})
    let submenu = NSHostingView(rootView: NotebookPicker(options: options, back: {}) {})
    // Both menus have one divider and 5 points of padding at each end.
    #expect(menu.fittingSize.height == CGFloat(options.rows.count) * 32 + 9 + 10)
    #expect(picker.fittingSize.height == menu.fittingSize.height)
    #expect(submenu.fittingSize.height == menu.fittingSize.height + 32 + 9)
  }

  @Test(arguments: [false, true]) func typingAndChoosing(dark: Bool) async throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 408), styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    var chosen: [String?] = []
    var closed = false
    let options = NotebookOptions(library, current: "work") { chosen.append($0) }
    let host = NSHostingView(rootView: NotebookPicker(options: options) { closed = true }
      .frame(width: 340, height: 408).background(Color.fill))
    window.contentView = host
    try await Task.sleep(for: .milliseconds(130))
    try snapshot(host, "notebooks", dark)
    let field = try #require(window.firstResponder as? LineView)
    #expect(field.font?.pointSize == 15)
    func type(_ value: String) async throws {
      field.insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
      try await Task.sleep(for: .milliseconds(90))
    }
    try await type("ideas")
    try snapshot(host, "search", dark)
    field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    try await Task.sleep(for: .milliseconds(80))
    #expect(!closed && field.string.isEmpty)
    field.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    try await Task.sleep(for: .milliseconds(90))
    try snapshot(host, "collapsed", dark)
    try await type("ideas")
    field.doCommand(by: #selector(NSResponder.moveDown(_:)))
    try await Task.sleep(for: .milliseconds(90))
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    try await Task.sleep(for: .milliseconds(80))
    #expect(closed && chosen == ["more"])
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsNoteMenus() async throws {
    let app = AppModel.sample()
    let note = try #require(app.library.note("garden"))
    let items = NoteItems(app: app, note: note, place: .open)
    let host = NSHostingView(rootView: HStack(alignment: .top, spacing: 20) {
      DropdownList(items: items.choices, width: 264) {}
      NotebookPicker(options: items.notebooks) {}
    }.padding(20).background(Color.paper))
    let window = NSWindow(contentRect: .init(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    for dark in [false, true] {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      try await Task.sleep(for: .milliseconds(150))
      try snapshot(host, "note-menus", dark)
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsNoteHeader() async throws {
    for width in [720, 900, 1280] {
      let app = AppModel.sample()
      app.open("garden")
      app.library.updateNote("garden") { $0.status = .active }
      if let id = app.library.note("garden")?.notebookIDs.first, width == 720 {
        app.library.updateNotebook(id) { $0.name = String(repeating: "Long notebook title ", count: 4) }
      }
      let size = CGSize(width: width, height: width == 1280 ? 800 : 650)
      let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .titled, backing: .buffered, defer: false)
      let host = NSHostingView(rootView: MainWindow(app: app))
      host.sizingOptions = []
      window.contentView = host
      window.setContentSize(size)
      for dark in [false, true] {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        try await Task.sleep(for: .milliseconds(180))
        try snapshot(host, "header-\(width)", dark)
      }
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsNotebookNavigation() async throws {
    let app = AppModel.sample()
    app.show(.notes)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 860), styleMask: .titled, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: MainWindow(app: app))
    host.sizingOptions = []
    window.contentView = host
    func draw(_ name: String, width: Int, height: Int, dark: Bool) async throws {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.setContentSize(CGSize(width: width, height: height))
      try await Task.sleep(for: .milliseconds(250))
      try snapshot(host, name, dark)
    }
    for dark in [false, true] { try await draw("notes", width: 1240, height: 860, dark: dark) }
    let spring = app.library.addNotebook(named: "Spring planting", tint: .teal, parentID: "beds")
    let seeds = app.library.addNotebook(named: "Seedlings", tint: .amber, parentID: spring.id)
    app.move("garden", to: seeds.id)
    app.open(seeds)
    for dark in [false, true] { try await draw("nested", width: 900, height: 650, dark: dark) }
    for i in 1...18 { app.library.addNotebook(named: "Season \(i)", tint: .blue, parentID: spring.id) }
    app.library.updateNotebook(seeds.id) { $0.name = String(repeating: "A long notebook title ", count: 8) }
    app.noteFilter.tag = String(repeating: "VeryLongTag", count: 6)
    try await draw("overflow", width: 720, height: 520, dark: false)
    app.show(.projects)
    try await draw("projects", width: 1240, height: 860, dark: false)
  }

  private func snapshot(_ view: NSView, _ name: String, _ dark: Bool) throws {
    guard let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] else { return }
    let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: image)
    let url = URL(filePath: folder).appending(path: "\(name)-\(dark ? "dark" : "light").png")
    try image.representation(using: .png, properties: [:])!.write(to: url)
  }
}
