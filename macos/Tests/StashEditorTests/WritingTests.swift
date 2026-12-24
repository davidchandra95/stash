import AppKit
import StashModel
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor

@MainActor @Suite(.serialized)
struct WritingTests {
  let app = AppModel.sample()
  let note: OpenNote
  let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 500), styleMask: .titled, backing: .buffered, defer: false)
  var editor: NoteEditor { note.view.editor }

  init() throws {
    note = try OpenNote(id: "writing", title: "Writing", doc: Schema.notes.emptyDocument)
    app.connectLinks(note)
    window.contentView = note.scroll
    note.view.frame.size = window.contentView!.bounds.size
    note.view.focus()
  }

  private func type(_ text: String) {
    for character in text {
      note.view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
    }
  }

  // AppKit only sends the click to a visible window.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_VISIBLE_SPEED"] != nil))
  func toolbarFadesAndRemainsClickableWhileTyping() async throws {
    let screen = NSHostingView(rootView: NoteScreen(app: app, note: note))
    screen.sizingOptions = []
    window.contentView = screen
    try await Task.sleep(for: .milliseconds(120))
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    window.makeKey()
    let original = note.doc
    type("Train")
    try await Task.sleep(for: .milliseconds(400))

    // Find the faded view under the middle of the dock.
    let center = NSPoint(x: screen.bounds.midX, y: WritingDock.bottom + WritingDock.padding + WritingDock.buttonHeight / 2)
    var hit = window.contentView?.superview?.hitTest(center)
    while let view = hit, view.alphaValue == 1 { hit = view.superview }
    let dock = try #require(hit)
    #expect(abs(dock.alphaValue - 0.14) < 0.01)
    #expect(window.firstResponder === note.view)
    app.preferences.alwaysShowsToolbar = true
    try await Task.sleep(for: .milliseconds(100))
    #expect(dock.alphaValue == 1)

    // Undo sits one button to the left of Redo in both widths.
    let undo = dock.convert(NSPoint(x: dock.bounds.maxX - WritingDock.padding - 62, y: dock.bounds.midY), to: nil)
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(NSEvent.mouseEvent(with: kind, location: undo, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      NSApp.sendEvent(event)
      try await Task.sleep(for: .milliseconds(50))
    }
    try await Task.sleep(for: .milliseconds(200))
    #expect(note.doc == original)
    #expect(window.firstResponder === note.view)
  }

  @Test func typingKeepsCursorAboveDock() async throws {
    window.setContentSize(NSSize(width: 420, height: 360))
    for _ in 0..<20 {
      type("Train")
      note.view.press(.enter)
      try await Task.sleep(for: .milliseconds(10))
      let line = try #require(note.view.rect(at: editor.state.selection.head))
      try #require(line.maxY <= note.view.visibleRect.maxY - 68)
    }
  }

  @Test func movingDownKeepsCursorAboveDock() async throws {
    window.setContentSize(NSSize(width: 420, height: 360))
    for _ in 0..<16 { type("Train"); note.view.press(.enter) }
    editor.select(1)
    note.view.scroll(.zero)
    for _ in 0..<12 {
      note.view.doCommand(by: #selector(NSResponder.moveDown(_:)))
      try await Task.sleep(for: .milliseconds(10))
      let line = try #require(note.view.rect(at: editor.state.selection.head))
      try #require(line.maxY <= note.view.visibleRect.maxY - 68)
    }
    #expect(editor.state.selection.head > 60)
  }

  @Test func scrollingWithPickerOpen() async throws {
    window.setContentSize(NSSize(width: 420, height: 360))
    for _ in 0..<14 { type("Train"); note.view.press(.enter) }
    type("/")
    try await Task.sleep(for: .milliseconds(40))
    let line = try #require(note.view.rect(at: editor.state.selection.head))
    note.view.scroll(NSPoint(x: 0, y: line.minY - 70))
    try await Task.sleep(for: .milliseconds(40))
    let frame = try #require(note.linkList?.frame)
    #expect(frame.minY >= note.view.visibleRect.minY)
    #expect(frame.maxY <= note.view.visibleRect.maxY - 68)
    note.view.scroll(.zero)
    try await Task.sleep(for: .milliseconds(40))
    #expect(note.linkList == nil && note.picker == nil)
    #expect(note.doc.textContent.hasSuffix("/"))
  }

  @Test func resizingWithSelectedText() async throws {
    type("The last train to the coast leaves at seven.")
    editor.select(25, 39)
    _ = try #require(note.selectionBar)
    window.setContentSize(NSSize(width: 304, height: 450))
    try await Task.sleep(for: .milliseconds(75))
    let bar = try #require(note.selectionBar)
    #expect(note.view.visibleRect.contains(bar.frame))
    #expect(bar.rootView.compact)
    #expect(editor.state.selection.from == 25 && editor.state.selection.to == 39)
  }

  @Test func slashPickerLeavesRoomForDock() throws {
    window.setContentSize(NSSize(width: 450, height: 450))
    type("/")
    let menu = try #require(note.linkList)
    #expect(menu.frame.maxY <= note.view.visibleRect.maxY - 68)
    #expect(menu.frame.minY >= note.view.visibleRect.minY)
  }

  @Test func scrollingAwayFromSelection() async throws {
    for _ in 0..<25 { type("Travel"); note.view.press(.enter) }
    try await Task.sleep(for: .milliseconds(80))
    note.view.scroll(.zero)
    editor.select(1, 5)
    try await Task.sleep(for: .milliseconds(40))
    let bar = try #require(note.selectionBar)
    #expect(note.view.visibleRect.contains(bar.frame))
    note.view.scroll(NSPoint(x: 0, y: 320))
    try await Task.sleep(for: .milliseconds(40))
    #expect(bar.isHidden || !note.view.visibleRect.intersects(bar.frame))
    note.view.scroll(.zero)
    try await Task.sleep(for: .milliseconds(40))
    #expect(!bar.isHidden && note.view.visibleRect.contains(bar.frame))
  }

  @Test func selectingLongNote() throws {
    for _ in 0..<24 {
      type("Travel")
      note.view.press(.enter)
    }
    editor.select(1, note.doc.content.size - 1)
    let bar = try #require(note.selectionBar)
    #expect(note.view.visibleRect.contains(bar.frame))
  }

  @Test func acceptsTagBeforeLayout() throws {
    let opening = try OpenNote(id: "opening", title: "Travel", doc: Schema.notes.emptyDocument)
    app.connectLinks(opening)
    for character in "#travel" {
      opening.view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    #expect(opening.picker?.isForTags == true)
    opening.view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(opening.doc.tags == ["travel"])
  }

  @Test func slashSearchAndEscape() throws {
    type("Files/a")
    #expect(note.picker == nil)
    type(" /h3")
    let picker = try #require(note.picker)
    #expect(picker.options.first?.title == "Heading 3")
    #expect(note.linkList?.superview === note.view)
    note.view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(note.picker == nil)
    #expect(note.doc.child(0).attrs["level"]?.int == 3)
    #expect(note.doc.textContent == "Files/a ")
    try editor.undo()
    #expect(note.doc.textContent == "Files/a /h3")
    type(" /")
    note.view.doCommand(by: #selector(NSResponder.moveRight(_:)))
    #expect(note.picker?.parent != nil)
    note.view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
    #expect(note.picker?.parent == nil)
    note.view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    type("task")
    #expect(note.picker == nil && note.doc.textContent.hasSuffix("/task"))
  }

  @Test func taskChipRefreshesAndLinksBothWays() async throws {
    let source = app.addNote(titled: "Travel", in: nil)
    app.open(source.id)
    let open = try #require(app.note)
    open.view.insertText("Buy tickets", replacementRange: NSRange(location: NSNotFound, length: 0))
    open.view.editor.select(1, 12)
    open.makeTasks()
    let id = try #require(open.doc.mentionedTasks.first)
    let task = try #require(app.library.task(id))
    #expect(try await app.notesMentioning(task).contains(source.id))
    let item = try #require(open.view.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) as? InlineAttachment)
    #expect(item.task?.done == false)
    #expect(item.task?.mark === TaskStage.toDo.mark)
    open.view.toggleTask?(id)
    app.library.updateTask(id) { $0.title = "Buy two tickets" }
    try await Task.sleep(for: .milliseconds(90))
    #expect(item.task?.done == true && item.title == "Buy two tickets")
    #expect(item.task?.mark === TaskStage.done.mark)
    let reloaded = try Node(json: open.doc.json)
    #expect(reloaded.mentionedTasks == [id])
    #expect(reloaded.child(0).child(0).attrs["fallbackTitle"]?.string == "Buy tickets")
  }

  @Test func taskMentionAndSmartEntry() throws {
    let task = TaskItem(title: "📝 Unique event")
    app.library.add(task)
    type("me@example.com")
    #expect(note.picker == nil)
    type(" @unique")
    #expect(note.picker?.options.first?.taskID == task.id)
    note.chooseLink(0)
    #expect(note.doc.mentionedTasks == [task.id] && note.doc.textContent == "me@example.com  ")
    type("/task")
    let query = try #require(editor.state.writingQuery)
    let composer = app.composer()
    composer.text = "Plan lunch tomorrow"
    let newTask = try #require(composer.submit())
    note.insertNewTask(newTask, replacing: query)
    #expect(app.library.task(newTask.id)?.due != nil)
    #expect(note.doc.mentionedTasks == [task.id, newTask.id])
    #expect(!note.doc.textContent.contains("/task"))
    let stale = TaskItem(title: "Stale submission")
    note.insertNewTask(stale, replacing: query)
    #expect(app.library.task(stale.id) == nil)
  }

  @Test func selectionToInboxPreservesOrderAndUndo() throws {
    type("  Buy 🥛  ")
    note.view.press(.enter)
    type("Plan   lunch")
    let original = note.doc
    editor.select(1, note.doc.content.size - 1)
    #expect(note.selectionBar?.superview === note.view)
    note.makeTasks()
    let tasks = note.doc.mentionedTasks.compactMap { app.library.task($0) }
    #expect(tasks.map(\.title) == ["Buy 🥛", "Plan lunch"])
    #expect(tasks.allSatisfy { $0.projectID == nil })
    #expect(note.selectionBar == nil)
    #expect(try editor.undo())
    #expect(note.doc == original)
    #expect(try editor.redo())
    #expect(note.doc.mentionedTasks == tasks.map(\.id))
    editor.select(1, note.doc.content.size - 1)
    #expect(editor.state.taskSources.isEmpty)
  }

  @Test func convertingChecklistPreservesStatus() throws {
    type("[x] Book tickets")
    #expect(editor.state.listKind == .task)
    note.makeTasks()
    let id = try #require(note.doc.mentionedTasks.first)
    #expect(app.library.task(id)?.stage == .done)
    #expect(editor.state.listKind == .bullet)
    #expect(try editor.undo())
    #expect(editor.state.listKind == .task)
  }

  @Test func reviewedSpeechInsertsAtCurrentCursorWithoutReplacingText() throws {
    type("Keep this")
    editor.select(6, 10)
    #expect(!note.insertTranscript("   "))
    #expect(note.insertTranscript("**my** <text> "))
    #expect(note.doc.textContent == "Keep **my** <text> this")
    #expect(note.doc.child(0).child(0).marks.isEmpty)
    #expect(try editor.undo())
    #expect(note.doc.textContent == "Keep this")
  }

  @Test func colorsAndSections() throws {
    type("Blue text")
    editor.select(1, 5)
    let menu = WritingMenu(note: note)
    menu.colors(highlight: false)[5].action()
    menu.colors(highlight: true)[3].action()
    #expect(note.doc.child(0).child(0).marks.count == 2)
    menu.colors(highlight: false)[0].action()
    #expect(note.doc.child(0).child(0).marks.map(\.type.name) == ["highlight"])
    editor.select(10)
    note.view.press(.enter)
    type("/collap")
    note.chooseLink(0)
    #expect(note.doc.child(1).type.name == "collapsible")
    #expect(editor.state.selection.to - editor.state.selection.from == 7)
    type("More")
    #expect(note.doc.child(1).textContent == "More")
    try note.doc.check()
  }

  @Test func noLostTextOnUnsupportedCommands() throws {
    type("/outdent")
    note.chooseLink(0)
    #expect(note.doc.textContent == "/outdent")
    editor.select(1, note.doc.content.size - 1)
    note.runWriting { try $0.setBlock("codeBlock") }
    editor.select(1)
    type("/table @foo")
    #expect(note.picker == nil)
    #expect(editor.state.writingQuery == nil)
  }
}

extension WritingTests {
  @Test func movingBlocksKeepsSelectionAndContent() throws {
    type("First")
    note.view.press(.enter)
    type("Second")
    let original = note.doc
    let block = try #require(WritingBlock(note.doc, at: 2))
    editor.select(2, 4)
    #expect(note.runWriting { try $0.changeBlock(block, .down) })
    #expect(editor.state.selection.from == 10)
    #expect(note.doc.textContent == "SecondFirst")
    try note.doc.check()
    try editor.undo()
    #expect(note.doc == original)
    let second = try #require(WritingBlock(note.doc, at: 9))
    #expect(note.runWriting { try $0.changeBlock(second, .duplicate) })
    #expect(note.doc.textContent == "FirstSecondSecond")
    #expect(note.runWriting { try $0.changeBlock(second, .delete) })
    #expect(note.doc == original)
    try note.doc.check()
  }

  @Test func movingAListItemAcrossBlocks() throws {
    type("- Book tickets")
    note.view.press(.enter)
    type("Shop")
    let block = try #require(WritingBlock(note.doc, at: 3))
    #expect(block.isItem)
    #expect(note.runWriting { try $0.moveBlock(block, to: $0.doc.content.size) })
    #expect(note.doc.textContent == "ShopBook tickets")
    #expect(note.doc.child(2).type.name == "mixedList")
    try note.doc.check()
  }

  @Test func blockHandleAndSections() throws {
    type("Plan a weekend")
    let position = try #require(note.view.rect(at: 1))
    note.hoverBlock(CGPoint(x: position.minX, y: position.midY))
    let handle = try #require(note.handle)
    #expect(handle.block.node === note.doc.child(0))
    #expect(handle.actions(note).contains { $0.title == "Turn into" })
    #expect(note.runWriting { try $0.insertSection(wrapping: true) })
    #expect(note.runWriting { try $0.changeSection(.collapseAll) })
    #expect(!note.view.string.contains("weekend"))
    #expect(note.runWriting { try $0.changeSection(.expandAll) })
    #expect(note.view.string.contains("weekend"))
    #expect(note.runWriting { try $0.changeSection(.unwrap) })
    #expect(note.doc.textContent == "SectionPlan a weekend")
    try note.doc.check()
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsEditorAtWindowSizes() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    defer { Look.current.follow(Preferences()) }
    for dark in [false, true] {
      let model = AppModel.sample()
      model.preferences.accent = dark ? .teal : .blue
      model.preferences.alwaysShowsToolbar = true
      model.show(.notes)
      model.open("week")
      let open = try #require(model.note)
      let original = open.doc
      let screen = NSHostingView(rootView: MainWindow(app: model))
      screen.sizingOptions = []
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = screen
      for size in [NSSize(width: 1280, height: 800), NSSize(width: 900, height: 650)] {
        window.setContentSize(size)
        try await Task.sleep(for: .milliseconds(200))
        open.view.focus()
        open.view.editor.select(7, 21)
        for tool in ["selection", "slash"] {
          if tool == "slash" {
            open.view.editor.select(open.doc.firstChild!.nodeSize - 1)
            open.view.press(.enter)
            open.view.insertText("/", replacementRange: NSRange(location: NSNotFound, length: 0))
          }
          try await Task.sleep(for: .milliseconds(180))
          let frame = try #require(tool == "slash" ? open.linkList?.frame : open.selectionBar?.frame)
          #expect(open.view.writingRect.contains(frame))
          let image = try #require(screen.bitmapImageRepForCachingDisplay(in: screen.bounds))
          screen.cacheDisplay(in: screen.bounds, to: image)
          let name = "\(dark ? "dark" : "light")-\(Int(size.width))-\(tool).png"
          try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
        }
        open.view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        open.view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        open.view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        #expect(open.doc == original)
      }
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsWritingDock() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let library = URL.temporaryDirectory.appending(path: "stash-writing-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: library) }
    let live = AppModel(library: Library())
    try await live.open(library)
    live.newNote(titled: "Weekend plans")
    let open = try #require(live.note)
    let screen = NSHostingView(rootView: NoteScreen(app: live, note: open).environment(live.reminders))
    screen.sizingOptions = []
    window.contentView = screen
    for character in "Take the early train. #travel" {
      open.view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    open.view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(open.doc.tags == ["travel"])
    open.settle()
    #expect(live.library.note(open.id)?.tags == ["travel"])
    try await Task.sleep(for: .milliseconds(1300))
    for (name, width, appearance) in [("wide", 780.0, NSAppearance.Name.aqua), ("split", 354.0, .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      window.setContentSize(NSSize(width: width, height: 400))
      for tool in ["dock", "dictation"] {
        open.dictation = tool == "dictation" ? Dictation(try #require(live.storage)) : nil
        try await Task.sleep(for: .milliseconds(250))
        let image = try #require(screen.bitmapImageRepForCachingDisplay(in: screen.bounds))
        screen.cacheDisplay(in: screen.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name)-\(tool).png"))
      }
    }
    #expect(await live.save())
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsWritingTools() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    note.view.setTitle("Weekend plans")
    type("Book the early train to the coast.")
    note.view.press(.enter)
    type("Remember the map. ")
    note.insertNewTask(TaskItem(title: "Pack lunch"), replacing: nil)
    note.view.press(.enter)
    note.settle()
    for (name, width, appearance) in [("light", 740.0, NSAppearance.Name.aqua), ("dark", 440.0, .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      window.setContentSize(NSSize(width: width, height: 500))
      note.scroll.layoutSubtreeIfNeeded()
      for tool in ["selection", "handle", "slash"] {
        if tool == "selection" {
          editor.select(10, 21)
        } else if tool == "handle" {
          editor.placeCursor(near: note.doc.content.size - 1)
          let frame = try #require(note.view.rect(at: 1))
          note.hoverBlock(CGPoint(x: frame.minX, y: frame.midY))
        } else {
          type("/")
          let list = try #require(note.linkList)
          #expect(note.view.visibleRect.contains(list.frame))
        }
        try await Task.sleep(for: .milliseconds(160))
        let view = note.scroll
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name)-\(tool).png"))
        if tool == "slash" { note.view.doCommand(by: #selector(NSResponder.deleteBackward(_:))) }
      }
    }
  }
}
