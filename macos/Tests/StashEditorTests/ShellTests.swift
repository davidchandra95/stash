import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor
@testable import StashModel
@testable import StashStorage

/// Uses the whole app window with real key events, in a window that is never shown.
@MainActor @Suite(.serialized)
struct ShellTests {
  private let app = AppModel.sample()
  private let window: NSWindow

  init() async throws { window = try await Self.window(app) }
  static func window(_ app: AppModel, _ size: NSSize = NSSize(width: 1240, height: 840), dark: Bool = false) async throws -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let content = NSHostingView(rootView: MainWindow(app: app))
    content.sizingOptions = []
    window.contentView = content
    window.setContentSize(size)
    content.layoutSubtreeIfNeeded()
    try await settle()
    return window
  }
  /// Waits without blocking the main thread, so queued work gets done.
  private static func settle(_ seconds: Double = 0.1) async throws { try await Task.sleep(for: .seconds(seconds)) }
  private func settle(_ seconds: Double = 0.1) async throws { try await Self.settle(seconds) }

  private func key(_ characters: String, code: UInt16 = 0) async throws {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    window.firstResponder!.keyDown(with: event)
    try await settle(0.01)
  }
  private func type(_ text: String) async throws { for character in text { try await key(String(character)) } }
  private func returnKey() async throws { try await key("\r", code: 36) }
  private func backspace() async throws { try await key("\u{7F}", code: 51) }
  /// The order of the list on screen, as its views see it.
  private static var drag: TaskDrag? { TaskDrag.latest }
  private func escape() async throws { try await key("\u{1B}", code: 53) }
  private func down() async throws { try await key("\u{F701}", code: 125) }

  private func fields(_ view: NSView? = nil) -> [LineView] {
    let view = view ?? window.contentView!
    return (view as? LineView).map { [$0] } ?? view.subviews.flatMap { fields($0) }
  }
  private func field(_ placeholder: String) throws -> LineView {
    try #require(fields().first { $0.owner.placeholder.hasPrefix(placeholder) })
  }

  // MARK: Mouse

  private func click(_ target: NSWindow, _ point: CGPoint) async throws {
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(NSEvent.mouseEvent(with: kind, location: target.contentView!.convert(point, to: nil),
        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
      NSApp.sendEvent(event)
      try await settle(0.05)
    }
    try await settle(0.25)
  }

  private func press(_ popup: NSWindow, _ key: String, _ code: UInt16) async throws {
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: popup.windowNumber, context: nil,
      characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    NSApp.sendEvent(event)
    try await settle(0.12)
  }

  /// This check briefly installs a real status item for the sample library.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_TEST_PANEL"] != nil))
  func capturesFromTheMenuBar() async throws {
    if NSApp.activationPolicy() == .prohibited { NSApp.setActivationPolicy(.accessory) }
    let bar = MenuBar(app)
    app.bringForward = { _ in }
    app.menuBar = bar
    defer {
      bar.hide()
      app.preferences.showsMenuBarIcon = false
      app.menuBar = nil
    }
    app.preferences.showsMenuBarIcon = true
    bar.update()
    try await settle(0.3)
    app.closeMain()
    try #require(bar.isInstalled && app.isMainClosed)
    bar.show()
    try await settle(0.4)
    let panel = bar.panel, content = try #require(panel.contentView)
    try #require(bar.isShown && panel.isVisible)
    func snapshot(_ name: String) throws {
      guard let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] else { return }
      let image = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
      content.cacheDisplay(in: content.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: name + ".png"))
    }
    let task = try #require(fields(content).first)
    panel.makeFirstResponder(task)
    task.insertText("Book train", replacementRange: NSRange(location: NSNotFound, length: 0))
    try await settle(0.4)
    try snapshot("capture-task")
    try await click(panel, CGPoint(x: 180, y: 110))
    let picker = try #require(panel.childWindows?.first { $0.isVisible })
    try await press(picker, "\u{f703}", 124)
    try await press(picker, "\r", 36)
    try await settle(0.3)
    for _ in 0..<20 where picker.isVisible { try await settle(0.05) }
    #expect(!app.library.tasks.contains { $0.title == "Book train" }, "Return must confirm the date before submitting the task")
    try #require(bar.isShown && panel.isVisible && !picker.isVisible)
    panel.makeFirstResponder(task)
    task.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    try await settle(0.3)
    let saved = try #require(app.library.tasks.first { $0.title == "Book train" })
    #expect(saved.due == app.calendar.today.adding(days: 1))
    try await click(panel, CGPoint(x: 116, y: 452))
    try snapshot("capture-notes")
    let note = try #require(fields(content).first { $0.owner.placeholder == "Write a quick note" })
    panel.makeFirstResponder(note)
    note.insertText("Tickets", replacementRange: NSRange(location: NSNotFound, length: 0))
    note.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    try await settle(0.3)
    try snapshot("capture-added")
    #expect(app.library.notes.last?.title == "Tickets" && app.isMainClosed)
    let firstPinnedY: CGFloat = 150
    let firstRecentY = firstPinnedY + 3 * DropdownList.rowHeight + 36 // Three pinned notes and the Recent heading.
    try await click(panel, CGPoint(x: 106, y: firstRecentY))
    #expect(!bar.isShown && !app.isMainClosed && app.note?.title == "Tickets")
    app.closeMain()
    bar.show()
    try await settle(0.3)
    try await click(panel, CGPoint(x: 106, y: firstPinnedY))
    #expect(!bar.isShown && !app.isMainClosed && app.noteID == "garden")
    let menu = bar.contextMenu()
    #expect(menu.items.map(\.title) == ["Show Stash", "Settings…", "", "Hide Menu Bar Icon", "Quit Stash"])
    menu.performActionForItem(at: 1)
    #expect(app.overlay == .settings && !app.isMainClosed)
    app.dismissOverlay()
    app.closeMain()
    menu.performActionForItem(at: 3)
    #expect(!bar.isInstalled && !app.isMainClosed)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_TEST_PANEL"] != nil))
  func recordsShortcutInNarrowSettings() async throws {
    if NSApp.activationPolicy() == .prohibited { NSApp.setActivationPolicy(.accessory) }
    window.setContentSize(NSSize(width: 760, height: 560))
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    window.makeKey()
    app.showSettings(.shortcuts)
    try await settle(0.4)
    try await click(window, CGPoint(x: 684, y: 160))
    let picker = try #require(window.childWindows?.first { $0.isVisible })
    func combination(_ key: String, _ code: UInt16) async throws {
      let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: picker.windowNumber, context: nil,
        characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
      NSApp.sendEvent(event)
      try await settle(0.3)
    }
    try await combination("k", 40)
    #expect(picker.isVisible && app.keyLabel(.newNote) == "⌘N", "Search already owns this shortcut")
    try await combination("p", 35)
    #expect(!picker.isVisible && app.keyLabel(.newNote) == "⌘P")
  }

  @Test func givesTheTopBarItsClicks() async throws {
    let frame = try #require(window.contentView?.superview)
    for area in Area.allCases {
      app.show(area)
      try await settle()
      for x in [400.0, 556, 640, 1125, 1190] {
        let hit = frame.hitTest(NSPoint(x: x, y: window.frame.height - 28))
        #expect(hit === window.contentView, "Buttons get their clicks")
      }
      let handle = frame.hitTest(NSPoint(x: 200, y: window.frame.height - 28))
      #expect(handle.map { String(describing: Swift.type(of: $0)) } == "Handle", "The space between them moves the window")
    }
  }

  // MARK: Tasks

  @Test func taskDescriptionAcceptsReturnAndGrows() async throws {
    app.show(.tasks)
    app.selectedTaskID = "task-1"
    app.library.updateTask("task-1") { $0.details = "" }
    try await settle()
    func editor(in view: NSView) -> NSTextView? {
      if let text = view as? NSTextView, text.accessibilityLabel() == "Description" { return text }
      for child in view.subviews { if let match = editor(in: child) { return match } }
      return nil
    }
    let view = try #require(editor(in: window.contentView!))
    let initial = view.frame.height
    #expect(window.makeFirstResponder(view))
    try await type("Line one")
    try await returnKey()
    try await type("Line two")
    try await settle()
    #expect(app.library.task("task-1")?.details == "Line one\nLine two")
    #expect(view.frame.height > initial)
    #expect(window.firstResponder === view)
    app.selectTask("task-2")
    try await settle()
    #expect(app.selectedTaskID == "task-2")
    #expect(app.library.task("task-1")?.details == "Line one\nLine two")
  }

  @Test func advancesTaskStatusUntilDone() throws {
    let task = TaskItem(title: "Check the dates")
    app.library.add(task)
    for expected in [TaskStage.doing, .done] {
      let current = try #require(app.library.task(task.id))
      let next = try #require(current.stage.next)
      app.move(current, to: next)
      #expect(app.library.task(task.id)?.stage == expected)
    }
    let done = try #require(app.library.task(task.id))
    #expect(done.stage.next == nil)
    app.toggle(done)
    #expect(app.library.task(task.id)?.stage == .doing)
    let reopened = try #require(app.library.task(task.id))
    app.toggle(reopened)
    #expect(app.library.task(task.id)?.isDone == true)
    app.undoToast()
    #expect(app.library.task(task.id)?.stage == .doing)
  }

  @Test func cancelsAndReopensFromTheTaskMenu() throws {
    var task = TaskItem(title: "Post the letter")
    task.stage = .doing
    task.projectID = "shop"
    app.library.add(task)
    let menu = MenuChoice.stages(task.stage) { app.move(task, to: $0) }
    try #require(menu.last?.title == "Won't do")
    menu.last?.action()
    let closed = try #require(app.library.task(task.id))
    #expect(closed.isCancelled && closed.stage.next == .toDo)
    app.library.updateTask(task.id) { $0.title = "Buy stamps first" }
    app.undoToast()
    #expect(app.library.task(task.id)?.stage == .doing && app.library.task(task.id)?.title == "Buy stamps first")
    app.move(task, to: .cancelled)
    app.reveal(closed)
    #expect(app.projectID == "shop" && app.selectedTaskID == task.id)
    app.library.updateTask(task.id) { $0.projectID = nil }
    app.reveal(try #require(app.library.task(task.id)))
    #expect(app.taskList == .inbox && app.selectedTaskID == task.id)
    app.move(closed, to: .toDo)
    #expect(app.library.task(task.id)?.isOpen == true)
    app.undoToast()
    #expect(app.library.task(task.id)?.stage == .cancelled)
  }

  @Test func submenuBackKeepsTheParentOpen() {
    var navigation = DropdownNavigation()
    let root = [MenuChoice.group("Status", "circle") { MenuChoice.stages(.doing) { _ in } }]
    let opened = navigation.navigate(root[0], at: 0)
    #expect(opened)
    let page = navigation.rows(root)
    #expect(page.first?.title == "Back")
    let navigatedOnLeaf = navigation.navigate(page[2], at: 2)
    #expect(!navigatedOnLeaf)
    let wentBack = navigation.navigate(page[0], at: 0)
    #expect(wentBack)
    #expect(navigation.rows(root).first?.title == "Status")
  }

  @Test func taskDropdownChoicesReflectSelection() {
    var priority = Priority.medium
    let priorities = MenuChoice.priorities(priority) { priority = $0 }
    #expect(priorities.map(\.title) == ["High", "Medium", "Low", "None"])
    #expect(priorities.filter(\.selected).map(\.title) == ["Medium"])
    #expect(priorities.map(\.icon) == ["flag.fill", "flag.fill", "flag.fill", "flag"])
    priorities[3].action()
    #expect(priority == .none)
    var stage = TaskStage.toDo
    let stages = MenuChoice.stages(stage) { stage = $0 }
    #expect(stages.map(\.title) == ["To do", "Doing", "Done", "Won't do"])
    #expect(stages.map(\.icon) == ["circle.dotted", "circle-play", "circle-check", "circle-x"])
    #expect(stages.compactMap(\.taskStage) == TaskStage.allCases)
    #expect(stages.allSatisfy { $0.taskStage?.mark != nil })
    #expect(stages.allSatisfy { $0.taskStage?.menuImage?.size.width == IconSize.compact })
    for scheme in [ColorScheme.light, .dark] {
      var environment = EnvironmentValues()
      environment.colorScheme = scheme
      for (choice, status) in zip(stages, TaskStage.allCases) {
        #expect(choice.tint.resolve(in: environment) == status.color.resolve(in: environment))
      }
    }
    #expect(priorities.allSatisfy { $0.taskStage == nil })
    #expect(stages.filter(\.selected).map(\.title) == ["To do"])
    stages[1].action()
    #expect(stage == .doing)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsTaskDropdowns() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    for dark in [false, true] {
      let menuWindow = NSWindow(contentRect: .init(x: 0, y: 0, width: 440, height: 220), styleMask: .borderless, backing: .buffered, defer: false)
      menuWindow.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      let menus = NSHostingView(rootView: HStack(spacing: 20) {
        DropdownList(items: MenuChoice.priorities(.medium) { _ in }, width: DropdownList.defaultWidth) {}
        DropdownList(items: MenuChoice.stages(.toDo) { _ in }, width: DropdownList.defaultWidth) {}
      }.frame(width: 440, height: 220).background(Color.fill))
      menuWindow.contentView = menus
      try await settle()
      let preview = menus.bitmapImageRepForCachingDisplay(in: menus.bounds)!
      menus.cacheDisplay(in: menus.bounds, to: preview)
      try preview.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "menus-\(dark ? "dark" : "light").png"))
      for size in [NSSize(width: 900, height: 650), NSSize(width: 1280, height: 800)] {
        let sample = AppModel.sample()
        sample.show(.tasks)
        sample.selectedTaskID = "task-1"
        sample.library.updateTask("task-1") {
          $0.title = "Call the library"
          $0.details = "Bring the old card.\nAsk about the new opening hours.\nCheck the return date."
          $0.priority = .medium
        }
        let host = try await Self.window(sample, size, dark: dark)
        let content = host.contentView!
        try await settle()
        let image = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: image)
        let name = "task-menus-\(Int(size.width))-\(dark ? "dark" : "light").png"
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
      }
    }
  }

  @Test func addsATaskFromAnywhere() async throws {
    app.open("garden")
    try await settle()
    let note = try #require(app.note)
    #expect(window.firstResponder === note.view)
    let before = app.library.tasks.count

    app.present(.quickAdd)
    try await settle(0.3)
    #expect(window.firstResponder is LineView, "The box takes the cursor")
    try await type("Submit travel form by next Wed p1")
    let draft = app.quickComposer.draft
    #expect(draft.title == "Submit travel form" && draft.priority == .high)
    #expect(draft.words.map(\.text) == ["by next Wed", "p1"])
    try await returnKey()
    try await settle(0.3)
    #expect(app.library.tasks.count == before + 1)
    #expect(app.library.tasks.last?.title == "Submit travel form")
    #expect(app.overlay == nil && app.noteID == "garden", "It closes without changing the page")
    #expect(window.firstResponder === note.view, "The cursor goes back to the note")
    #expect(app.toast?.message.hasPrefix("Added for ") == true)
    app.undoToast()
    #expect(app.library.tasks.count == before)
  }

  @Test func keepsWordsAsTextAndPicksFromLists() async throws {
    app.present(.quickAdd)
    try await settle(0.3)
    let composer = app.quickComposer
    try await type("Read tomorrow")
    #expect(composer.draft.due != nil)
    try await backspace()
    #expect(composer.draft.due == nil && composer.text == "Read tomorrow", "The word stays, as plain text")
    try await backspace()
    #expect(composer.text == "Read tomorro")
    try await type("w @gar")
    #expect(composer.draft.due != nil, "A word that was edited is read again")
    #expect(composer.suggestions.map(\.title) == ["Two garden beds", "Garden zine"])
    try await down()
    try await returnKey()
    #expect(composer.draft.projectID == "zine" && composer.text == "Read tomorrow ")
    try await type("#err")
    try await returnKey()
    #expect(composer.draft.tags == ["errands"])
    try await type("!!")
    #expect(composer.suggestions.count == 3)
    try await escape()
    #expect(composer.suggestions.isEmpty && app.overlay == .quickAdd, "Escape closes the list first")
    try await type("2")
    #expect(composer.draft.priority == .medium)
    #expect(composer.draft.title == "Read")
    try await escape()
    try await settle(0.3)
    #expect(app.overlay == nil && composer.draft.isEmpty)
  }

  @Test func addsOnTopOfAList() async throws {
    app.show(.tasks)
    try await settle()
    window.makeFirstResponder(try field("Add a task"))
    try await type("Sweep the path")
    try await returnKey()
    try await type("Oil the gate")
    try await returnKey()
    try await settle()
    let today = try #require(app.library.sections(.today).first { $0.title == "Today" })
    #expect(today.tasks.prefix(2).map(\.title) == ["Oil the gate", "Sweep the path"])
    #expect(window.firstResponder is LineView, "Ready for the next one")

    let task = today.tasks[0]
    app.selectedTaskID = task.id
    try await settle()
    app.toggle(task)
    #expect(app.library.sections(.today).last?.tasks.map(\.id) == [task.id])
    app.deleteTask(task.id)
    #expect(app.selectedTaskID == nil && app.library.task(task.id) == nil)
    app.undoToast()
    #expect(app.library.task(task.id)?.isDone == true)
  }

  @Test func editsATaskInItsRow() async throws {
    app.show(.tasks)
    app.taskList = .inbox
    try await settle()
    let task = try #require(app.library.sections(.inbox).first?.tasks[1])
    app.editTask(task.id)
    try await settle()
    let line = try #require(window.firstResponder as? LineView, "The name takes the cursor")
    #expect(line.string == task.title && line.selectedRange().location == (task.title as NSString).length)
    try await type(" soon p1 #errands")
    try await down()
    try await settle()
    try await type("With a map")
    #expect((window.firstResponder as? NSTextView)?.string == "With a map")
    try await returnKey()
    try await settle()
    let after = try #require(app.library.task(task.id))
    #expect(app.taskEdit == nil && after.title == task.title + " soon" && after.priority == .high && after.tags.contains("errands"))
    #expect(after.details == "With a map" && after.sort == task.sort)
    app.undoToast()
    #expect(app.library.task(task.id) == task)

    app.editTask(task.id)
    try await settle()
    try await type(" never")
    try await escape()
    #expect(app.taskEdit == nil && app.library.task(task.id) == task, "Escape drops it")
    app.editTask(task.id)
    try await settle()
    try await type(" kept")
    app.show(.home)
    #expect(app.library.task(task.id)?.title == task.title + " kept", "Going elsewhere keeps it")
    app.undoToast()

    app.show(.tasks)
    try await settle()
    app.hoveredTaskID = task.id
    app.editTaskAtPointer()
    #expect(app.taskEdit?.id == task.id)
    app.finishEdit(saving: false)
  }

  @Test func dragsTasksIntoOrder() async throws {
    app.show(.tasks)
    app.taskList = .next7
    try await settle(0.2)
    let drag = try #require(Self.drag)
    let sections = app.library.sections(.next7)
    let today = sections[1], tomorrow = sections[2]
    #expect(today.title == "Today" && tomorrow.title == "Tomorrow" && drag.sections == sections)
    func frame(_ id: String) throws -> CGRect { try #require(drag.frames[id]).offsetBy(dx: drag.list.minX, dy: drag.list.minY) }
    func move(_ id: String, to y: CGFloat) throws {
      let start = try frame(id)
      drag.hold(try #require(app.library.task(id)), at: CGPoint(x: start.minX + 10, y: start.midY))
      drag.move(to: CGPoint(x: start.minX + 12, y: start.midY + 1))
      #expect(drag.task == nil, "A click is not a drag")
      drag.move(to: CGPoint(x: start.minX + 10, y: y))
      #expect(drag.task?.id == id)
    }
    func drop() -> Bool {
      guard let (task, target) = drag.finish() else { return false }
      app.place(task, in: target.section, at: target.index)
      return true
    }
    let ids = today.tasks.map(\.id), last = ids.last!
    try move(last, to: try frame(ids[0]).minY + 4)
    #expect(drag.target?.index == 0 && drag.target?.section.title == "Today")
    #expect(drop() && drag.task == nil)
    #expect(app.library.sections(.next7)[1].tasks.map(\.id) == [last] + ids.dropLast())
    try await settle()

    let before = try #require(app.library.task(last))
    try move(last, to: try frame(tomorrow.tasks[0].id).maxY - 3)
    #expect(drop())
    #expect(app.library.task(last)?.due == app.today.adding(days: 1) && app.library.task(last)?.time == before.time)
    app.undoToast()
    #expect(app.library.task(last) == before)
    try await settle()

    let overdue = sections[0].tasks[0].id
    try move(ids[0], to: try frame(overdue).minY)
    #expect(drag.target?.section.title == "Today", "Nothing becomes overdue")
    drag.cancel()
    try move(ids[0], to: try frame(ids[0]).midY + 5)
    #expect(!drop(), "Letting go where it was changes nothing")
    #expect(app.library.task(ids[0])?.due == app.today)
  }

  @Test func showsTheNewOrder() async throws {
    app.show(.tasks)
    app.taskList = .next7
    try await settle(0.2)
    let drag = try #require(Self.drag)
    /// The tasks from top to bottom, as they are on screen.
    func shown() -> [String] { drag.frames.sorted { $0.value.minY < $1.value.minY }.map(\.key) }
    func expected() -> [String] { app.library.sections(.next7).flatMap(\.tasks).map(\.id) }
    #expect(shown() == expected().filter { drag.frames[$0] != nil })
    func place(_ id: String, _ section: Int, _ index: Int) async throws {
      let task = try #require(app.library.task(id)), sections = app.library.sections(.next7)
      app.place(task, in: sections[section], at: index)
      try await settle(0.5)
      #expect(shown() == expected().filter { drag.frames[$0] != nil })
    }
    func dragged(_ id: String, onto other: String) async throws {
      func frame(_ id: String) throws -> CGRect { try #require(drag.frames[id]).offsetBy(dx: drag.list.minX, dy: drag.list.minY) }
      let start = try frame(id), end = try frame(other)
      drag.hold(try #require(app.library.task(id)), at: CGPoint(x: start.minX + 10, y: start.midY))
      for step in 1...8 {
        drag.move(to: CGPoint(x: start.minX + 10, y: start.midY + (end.minY + 3 - start.midY) * CGFloat(step) / 8))
        try await settle(0.02)
      }
      let (task, target) = try #require(drag.finish())
      app.place(task, in: target.section, at: target.index)
      try await settle(0.6)
      #expect(shown() == expected().filter { drag.frames[$0] != nil })
    }
    let ids = app.library.sections(.next7)[1].tasks.map(\.id)
    try await dragged(ids[3], onto: ids[0])
    try await dragged(ids[0], onto: app.library.sections(.next7)[2].tasks[1].id)
    app.undoToast()
    try await settle(0.5)
    try await place(ids[3], 1, 0)
    try await place(ids[0], 2, 1)
    app.undoToast()
    try await settle(0.5)
    #expect(shown() == expected().filter { drag.frames[$0] != nil })
  }

  @Test func opensTheAddBox() async throws {
    app.show(.tasks)
    app.taskList = .inbox
    try await settle()
    let line = try #require(fields().first { $0.owner.placeholder.hasPrefix("Add a task") })
    let box = try #require(line.enclosingScrollView)
    let closed = box.convert(box.bounds, to: nil)
    window.makeFirstResponder(line)
    try await settle(0.1)
    #expect(box.convert(box.bounds, to: nil) == closed, "The name stays where it was")
    try await type("Buy stamps p2 #town")
    try await returnKey()
    try await settle(0.1)
    let added = try #require(app.library.sections(.inbox).first?.tasks.first)
    #expect(added.title == "Buy stamps" && added.priority == .medium && added.tags == ["town"])
    #expect(window.firstResponder === line && line.string.isEmpty, "Ready for the next one")
    try await type("Never mind")
    try await escape()
    try await settle(0.1)
    #expect(line.string.isEmpty && window.firstResponder !== line && app.library.sections(.inbox).first?.tasks.first?.id == added.id)
  }

  @Test func keepsTheAddBoxClosed() async throws {
    app.show(.tasks)
    try await settle()
    let line = try #require(fields().first { $0.owner.placeholder.hasPrefix("Add a task") })
    window.makeFirstResponder(nil)
    #expect(!line.canBecomeKeyView, "Closing a popover does not put the cursor here")
  }

  @Test func addsWithTheMenu() {
    let composer = Composer(app.library)
    composer.text = "Read"
    composer.insert("!!")
    #expect(composer.text == "Read !!" && composer.suggestions.count == 3)
    composer.suggestions[0].choose()
    #expect(composer.draft.priority == .high && composer.draft.title == "Read")
    composer.insert("#")
    #expect(composer.text.hasSuffix(" #") && !composer.suggestions.isEmpty)
    composer.suggestions[0].choose()
    #expect(composer.draft.tags.count == 1)
    composer.removeTags()
    composer.setPriority(.none)
    #expect(composer.draft.tags.isEmpty && composer.draft.priority == .none && composer.draft.title == "Read")
    composer.setSchedule(Schedule(app.today, repeats: .init(.day)))
    composer.text += " tomorrow 9am"
    let task = composer.submit()
    #expect(task?.repeats == TaskRepeat(.day) && task?.due == app.today.adding(days: 1) && task?.time == Clock("9:00"))
    #expect(composer.isUntouched)
  }

  @Test func picksADateWithTheKeys() async throws {
    let start = Schedule(app.today)
    for (keys, expected) in [([124, 125, 36], start.day!.adding(days: 8)), ([124, 53], nil), ([124], start.day!.adding(days: 1))] as [([UInt16], Day?)] {
      var chosen: Schedule?
      let popover = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 324, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
      popover.isReleasedWhenClosed = false
      let content = NSHostingView(rootView: AnyView(SchedulePicker(start) { chosen = $0 }))
      popover.contentView = content
      try await settle(0.3)
      for code in keys {
        NSApp.sendEvent(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: popover.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
        try await settle(0.05)
      }
      content.rootView = AnyView(EmptyView())
      try await settle(0.3)
      #expect(chosen?.day == expected, "\(keys): Return and closing keep the choice, Escape drops it")
    }
  }

  @Test func completesATaskThatRepeats() throws {
    var task = TaskItem(title: "Stretch")
    task.schedule = Schedule(app.today, repeats: .init(.day))
    app.library.add(task)
    task = try #require(app.library.task(task.id))
    let count = app.library.tasks.count
    app.toggle(task)
    #expect(app.library.task(task.id)?.due == app.today.adding(days: 1) && app.library.tasks.count == count + 1)
    app.undoToast()
    #expect(app.library.task(task.id) == task && app.library.tasks.count == count)
  }

  @Test func changesATaskFromItsRow() throws {
    let task = try #require(app.library.sections(.inbox).first?.tasks[0])
    func current() -> TaskItem? { app.library.task(task.id) }
    app.setSchedule(Schedule(app.today.adding(days: 1)), of: task)
    #expect(current()?.due == app.today.adding(days: 1))
    app.undoToast()
    #expect(current() == task)
    app.setPriority(.high, of: task.id)
    #expect(current()?.priority == .high && app.library.sections(.high)[0].tasks.contains { $0.id == task.id })
    app.undoToast()
    #expect(current() == task)
    app.setProject("shop", of: task.id)
    #expect(app.library.tasks(in: "shop").filter { !$0.isDone }.last?.id == task.id)
    app.undoToast()
    #expect(current() == task)
    app.setTag("town", true, of: task.id)
    app.setTag("town", true, of: task.id)
    #expect(current()?.tags == task.tags + ["town"])
    app.setTag("town", false, of: task.id)
    #expect(current() == task)
  }

  @Test func scrollsWhileDragging() async throws {
    app.show(.tasks)
    app.taskList = .next7
    try await settle(0.2)
    let drag = try #require(Self.drag), task = app.library.sections(.next7)[1].tasks[0]
    let row = try #require(drag.frames[task.id]), top = drag.list.minY
    let start = CGPoint(x: drag.list.minX - 20, y: top + row.midY)
    let place = NSPoint(x: start.x, y: window.contentView!.bounds.height - start.y)
    func mouse(_ type: NSEvent.EventType) -> NSEvent {
      NSEvent.mouseEvent(
        with: type, location: place, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1)!
    }
    let handle = try #require(window.contentView!.superview!.hitTest(place) as? TaskGrip.Handle, "The handle can be pressed before it shows")
    handle.mouseDown(with: mouse(.leftMouseDown))
    drag.move(to: CGPoint(x: start.x, y: drag.viewport.maxY - 5))
    try await settle(0.8)
    let clip = try #require(drag.scrollView?.contentView)
    #expect(drag.list.minY < top && clip.bounds.maxY == clip.documentRect.maxY, "The list goes to its end")
    #expect(drag.target?.section == app.library.sections(.next7).last)
    drag.move(to: CGPoint(x: start.x, y: drag.viewport.minY + 5))
    try await settle(0.8)
    #expect(drag.list.minY == top && drag.target?.section.title == "Today")
    drag.cancel()
    #expect(drag.task == nil && drag.finish() == nil && app.library.task(task.id) == task)
  }

  // MARK: Projects

  @Test func creationFormExpandsAndDismissesOutside() async throws {
    let content = try #require(window.contentView)
    window.setContentSize(NSSize(width: 720, height: 480))
    window.alphaValue = 0
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    app.show(.projects)
    app.newProject(from: .page)
    try await settle(0.3)
    try await type("A draft")
    let field = try #require(window.firstResponder as? LineView)
    let before = content.convert(field.bounds, from: field)
    try await click(window, CGPoint(x: before.maxX - 18, y: before.midY - 43))
    let after = content.convert(field.bounds, from: field)
    #expect(after.minY < before.minY && after.minY > 0, "The options fit in the shortest window")
    #expect(field.string == "A draft" && app.overlay == .project)
    if let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] {
      let image = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
      content.cacheDisplay(in: content.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: "Project-options.png"))
    }
    try await click(window, CGPoint(x: 80, y: 180))
    #expect(app.overlay == nil && app.projectID == nil)
  }

  @Test func creationFormAcceptsProjectDetails() async throws {
    app.show(.projects)
    app.newProject(from: .page)
    try await settle(0.3)
    try await type("  Plants  ")
    try await key("\t", code: 48)
    try await type("Buy seeds")
    #expect((window.firstResponder as? NSTextView)?.string == "Buy seeds")
    try await key("\u{19}", code: 48)
    try await returnKey()
    try await settle(0.3)
    let project = try #require(app.library.project(app.projectID))
    #expect(project.name == "Plants" && project.details == "Buy seeds")
  }

  @Test func choosesDatesInProjectAndHabitForms() async throws {
    window.setContentSize(NSSize(width: 720, height: 480))
    window.alphaValue = 0
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    app.calendar.options.firstWeekday = 0
    let content = try #require(window.contentView)
    let book = app.library.addNotebook(named: "Hydrangea research, project planning and customer interviews", tint: .blue)
    func open(_ field: LineView, offset: CGFloat) async throws -> NSWindow {
      let rect = content.convert(field.bounds, from: field)
      try await click(window, CGPoint(x: rect.midX, y: rect.midY + offset))
      let popup = try #require(window.childWindows?.first(where: { $0.isVisible }))
      popup.alphaValue = 0
      return popup
    }
    app.show(.projects)
    app.newProject(from: .page)
    try await settle(0.35)
    let project = try #require(window.firstResponder as? LineView)
    try await type("Research")
    let books = try await open(project, offset: 45)
    defer { books.orderOut(nil) }
    let search = try #require(fields(books.contentView).first { $0.owner.placeholder == "Find a notebook" })
    search.insertText("hydrangea", replacementRange: search.selectedRange())
    try await settle()
    _ = search.owner.onKey(.submit, search.selectedRange())
    try await settle(0.3)
    #expect(!books.isVisible && app.overlay == .project)
    let ends = try await open(project, offset: 88)
    defer { ends.orderOut(nil) }
    try await press(ends, "\u{f701}", 125)
    try await press(ends, "\r", 36)
    try await settle(0.25)
    #expect(!ends.isVisible && app.overlay == .project && project.string == "Research")
    window.makeFirstResponder(project)
    try await returnKey()
    try await settle(0.25)
    let saved = try #require(app.library.project(app.projectID))
    #expect(saved.notebookID == book.id && saved.end == app.today.adding(days: 7))

    app.show(.habits)
    app.newHabit(from: .page)
    try await settle(0.35)
    let habit = try #require(window.firstResponder as? LineView)
    try await type("Stretch")
    let starts = try await open(habit, offset: 45)
    defer { starts.orderOut(nil) }
    try await press(starts, "\u{f703}", 124)
    try await press(starts, "\u{1b}", 53)
    try await settle(0.25)
    #expect(!starts.isVisible && app.overlay == .habit)
    func changeRepeat(down: Bool) async throws {
      let menu = try await open(habit, offset: 88)
      defer { menu.orderOut(nil) }
      try await press(menu, down ? "\u{f701}" : "\u{f700}", down ? 125 : 126)
      try await press(menu, "\r", 36)
      try await settle(0.25)
      #expect(!menu.isVisible && app.overlay == .habit)
    }
    try await changeRepeat(down: true)
    let rect = content.convert(habit.bounds, from: habit)
    // With Sunday first the leftmost button toggles stored weekday 7.
    try await click(window, CGPoint(x: rect.minX + 88, y: rect.midY + 130))
    try await changeRepeat(down: true)
    try await changeRepeat(down: false)
    window.makeFirstResponder(habit)
    try await returnKey()
    let newHabit = try #require(app.library.habits.last)
    #expect(newHabit.name == "Stretch" && newHabit.start == app.today)
    #expect(newHabit.frequency == .weekdays([1, 2, 3, 4, 5, 7]))
  }

  @Test func creationFormsKeepFocusAndCancelCleanly() async throws {
    let projects = app.library.projects.count, habits = app.library.habits.count
    for area in [Area.projects, .habits] {
      app.show(area)
      try await settle()
      if area == .projects { app.newProject(from: .page) } else { app.newHabit(from: .page) }
      try await settle(0.3)
      let name = try #require(window.firstResponder as? LineView)
      let content = try #require(window.contentView)
      let rect = content.convert(name.bounds, from: name)
      #expect(rect.minX > content.bounds.midX && rect.maxX < content.bounds.maxX)
      #expect(rect.minY > 140 && rect.minY < 220, "The name field is below the page button")
      try await type("   ")
      try await returnKey()
      #expect(app.overlay != nil)
      try await type("Temporary")
      try await escape()
      try await settle(0.25)
      #expect(app.overlay == nil && app.area == area)
    }
    #expect(app.library.projects.count == projects && app.library.habits.count == habits)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func creationCardPictures() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    func capture(_ width: Int, _ height: Int, dark: Bool, file: String) async throws {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.setContentSize(NSSize(width: width, height: height))
      try await settle(0.3)
      let view = try #require(window.contentView)
      let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: file))
    }
    for area in [Area.projects, .habits] {
      app.show(area)
      try await settle()
      if area == .projects { app.newProject(from: .page) } else { app.newHabit(from: .page) }
      for (width, height, dark) in [(1280, 800, false), (1280, 800, true), (900, 650, false), (900, 650, true), (720, 480, false)] {
        let file = "\(area.title)-\(width)-\(dark ? "dark" : "light").png"
        try await capture(width, height, dark: dark, file: file)
      }
      app.dismissOverlay()
      try await settle(0.25)
    }
    app.openProject("shelf")
    try await settle()
    app.editProject("shelf")
    try await capture(900, 650, dark: false, file: "edit-project-900.png")
    try await capture(1280, 800, dark: true, file: "edit-project-1280.png")
  }

  @Test func editingMatchesProjectCreationAndCancelsCleanly() async throws {
    let original = try #require(app.library.project("shelf"))
    app.openProject(original.id)
    app.newProject()
    try await settle(0.3)
    let creating = try #require(window.firstResponder as? LineView)
    let size = creating.bounds.size
    try await escape()
    try await settle(0.25)
    app.editProject(original.id)
    try await settle(0.3)
    let editing = try #require(window.firstResponder as? LineView)
    #expect(editing.bounds.size == size)
    #expect(editing.selectedRange() == NSRange(location: 0, length: original.name.utf16.count))
    try await type("Draft only")
    try await escape()
    try await settle(0.25)
    #expect(app.overlay == nil && app.library.project(original.id)?.name == original.name)
  }

  @Test func namesAProjectAtOnce() async throws {
    app.newProject()
    try await settle(0.3)
    try await type("Paper boats")
    try await returnKey()
    try await settle(0.3)
    let id = try #require(app.projectID)
    #expect(app.library.project(id)?.name == "Paper boats" && app.overlay == nil)

    // The form takes the cursor from the field behind it.
    let behind = try field("Add a task to this project")
    window.makeFirstResponder(behind)
    try await settle()
    app.editProject(id)
    try await settle(0.3)
    window.firstResponder?.tryToPerform(#selector(NSTextView.moveToEndOfDocument(_:)), with: nil)
    try await type(" two")
    #expect(behind.string.isEmpty)
    try await key("\t", code: 48)
    try await type("Fold ten")
    #expect((window.firstResponder as? NSTextView)?.string == "Fold ten", "Tab goes on to the description")
    try await key("\u{19}", code: 48)
    try await returnKey()
    try await settle(0.3)
    #expect(app.library.project(id)?.name == "Paper boats two" && app.library.project(id)?.details == "Fold ten")
  }

  @Test func keepsTheCursorInSightInALongTask() async throws {
    app.show(.tasks)
    try await settle()
    let line = try #require(fields().first)
    window.makeFirstResponder(line)
    try await type(String(repeating: "a long task title ", count: 12))
    try await settle()
    let length = (line.string as NSString).size(withAttributes: [.font: line.font!]).width
    #expect(length > line.visibleRect.width && line.visibleRect.maxX >= length.rounded(.down), "\(length) in \(line.visibleRect)")
    line.setSelectedRange(NSRange(location: 0, length: 0))
    line.scrollRangeToVisible(line.selectedRange())
    #expect(line.visibleRect.minX == 0)
    try await returnKey()
    try await settle()
    #expect(app.library.tasks.contains { $0.title.hasPrefix("a long task title") })
    #expect(line.string.isEmpty && line.visibleRect.minX == 0 && line.frame.width <= line.visibleRect.width + 1)

    // All at once, as when pasting, which also makes room for the Add button.
    line.insertText(String(repeating: "a pasted task title ", count: 12), replacementRange: line.selectedRange())
    try await settle()
    #expect(line.visibleRect.maxX >= line.frame.width - 1, "\(line.frame) in \(line.visibleRect)")
  }

  @Test func runsAProject() async throws {
    app.newProject()
    try await settle(0.3)
    let form = try #require(app.editedProject)
    #expect(app.overlay == .project)
    var project = form
    project.name = "Paint the hallway"
    app.save(project)
    try await settle(0.3)
    #expect(app.overlay == nil && app.area == .projects && app.projectID == project.id)
    window.makeFirstResponder(try field("Add a task to this project"))
    try await type("Buy rollers tomorrow")
    try await returnKey()
    try await settle()
    let task = try #require(app.library.tasks(in: project.id).first)
    #expect(task.title == "Buy rollers" && task.due == app.today.adding(days: 1))
    app.showsBoard = true
    app.selectTask(task.id)
    try await settle()
    #expect(app.area == .projects && app.selectedTaskID == task.id, "Details open next to the board")
    app.move(task, to: .doing)
    app.move(try #require(app.library.task(task.id)), to: .done)
    #expect(app.library.task(task.id)?.stage == .done)
    app.undoToast()
    #expect(app.library.task(task.id)?.stage == .doing)

    app.askToDeleteProject(project.id)
    #expect(app.projectBeingDeleted != nil && app.library.project(project.id) != nil, "It asks about the tasks first")
    app.deleteProject(project.id, withTasks: false)
    try await settle()
    #expect(app.projectID == nil && app.library.task(task.id)?.projectID == nil)
    app.undoToast()
    #expect(app.library.task(task.id)?.projectID == project.id)
  }

  @Test func boardUsesMeasuredCardGapsAndIgnoresTheOriginalPosition() throws {
    var board = BoardLayout()
    board.viewport = CGRect(x: 0, y: 0, width: 1100, height: 300)
    board.columns = [
      .toDo: CGRect(x: 0, y: 0, width: 356, height: 300),
      .doing: CGRect(x: 372, y: 0, width: 356, height: 300),
      .done: CGRect(x: 744, y: 0, width: 356, height: 300)
    ]
    board.headers[.done] = 40
    board.order = [.toDo: ["a", "b"], .doing: ["offscreen", "c"]]
    board.cards[.toDo] = ["a": CGRect(x: 14, y: 48, width: 328, height: 56), "b": CGRect(x: 14, y: 112, width: 328, height: 90)]
    board.cards[.doing] = ["c": CGRect(x: 14, y: 104, width: 328, height: 48)]
    let first = CGPoint(x: 100, y: 68)
    #expect(board.card(at: first)?.id == "a")
    #expect(board.drop(at: first, excluding: "a") == nil)
    #expect(board.drop(at: .init(x: 100, y: 190), excluding: "a") == .init(column: .toDo, index: 1, y: 206))
    #expect(board.drop(at: .init(x: 550, y: 100), excluding: "a") == .init(column: .doing, index: 1, y: 100))
    #expect(board.drop(at: .init(x: 900, y: 90), excluding: "b") == .init(column: .done, index: 0, y: 44))
    #expect(board.drop(at: .init(x: 1000, y: 500), excluding: "b") == nil)
    #expect(board.drop(at: .init(x: 360, y: 60), excluding: "a") == nil)
  }

  private func showProjectBoard() async throws -> TaskDrag {
    try await showCalendarForGestures()
    let project = Project(id: "launch", name: "Website launch", tint: .teal)
    app.library.add(project)
    let cards: [(String, TaskStage)] = [
      ("Review the final copy for the new pricing page and the help center", .toDo),
      ("Check the signup form", .toDo),
      ("Publish the release notes", .toDo),
      ("Collect design feedback", .doing),
      ("Test checkout on mobile", .doing),
      ("Record a video walkthrough", .cancelled),
      ("Update the screenshots", .done)
    ]
    for (n, entry) in cards.enumerated() {
      var task = TaskItem(id: "card-\(n)", title: entry.0)
      task.projectID = project.id
      task.stage = entry.1
      task.sort = Double(n)
      if n == 1 { task.priority = .high }
      if n == 3 { task.due = app.today }
      if n == 5 {
        task.schedule = Schedule(app.today.adding(days: 1), Clock("10:00"))
        task.reminders = [30]
      }
      app.library.add(task)
    }
    app.openProject(project.id)
    app.showsBoard = true
    try await settle(0.35)
    return try #require(Self.drag)
  }

  private func boardCard(_ index: Int, _ drag: TaskDrag) throws -> CGRect {
    let id = "card-\(index)"
    let stage = try #require(app.library.task(id)?.stage.column)
    let rect = try #require(drag.board.cards[stage]?[id])
    let bounds = try #require(drag.board.columns[stage])
    return rect.offsetBy(dx: bounds.minX, dy: bounds.minY)
  }

  private func liftCard(_ index: Int, _ drag: TaskDrag) async throws {
    let rect = try boardCard(index, drag)
    try await windowMouse(.leftMouseDown, CGPoint(x: rect.midX, y: rect.midY))
    try await windowMouse(.leftMouseDragged, CGPoint(x: rect.midX + 8, y: rect.midY))
    try #require(drag.task?.id == "card-\(index)")
  }

  @Test func movesCardsOnTheBoard() async throws {
    defer { window.orderOut(nil) }
    let drag = try await showProjectBoard()
    let project = "launch"
    let before = app.library.tasks(in: project)
    func ids(_ stage: TaskStage) -> [String] {
      app.library.tasks(in: project).filter { $0.stage.column == stage }.map(\.id)
    }
    let last = try boardCard(2, drag)
    let bottom = CGPoint(x: last.midX, y: last.maxY - 2)
    try await liftCard(0, drag)
    try await windowMouse(.leftMouseDragged, bottom)
    #expect(drag.boardDrop?.index == 2 && drag.boardDrop?.column == .toDo)
    try await windowMouse(.leftMouseUp, bottom)
    try await settle()
    #expect(drag.task == nil && app.selectedTaskID == nil)
    #expect(ids(.toDo) == ["card-1", "card-2", "card-0"])
    app.undoToast()
    try await settle()
    #expect(app.library.tasks(in: project) == before)
    let firstDoing = try boardCard(3, drag)
    let middle = CGPoint(x: firstDoing.midX, y: firstDoing.maxY + 3)
    try await liftCard(1, drag)
    try await windowMouse(.leftMouseDragged, middle)
    #expect(drag.boardDrop?.index == 1 && drag.boardDrop?.column == .doing)
    try await windowMouse(.leftMouseUp, middle)
    try await settle()
    #expect(ids(.doing) == ["card-3", "card-1", "card-4"])
    #expect(app.library.task("card-1")?.stage == .doing)
    app.undoToast()
    try await settle()
    try await liftCard(5, drag)
    try await windowMouse(.leftMouseDragged, middle)
    try await press(window, "\u{1b}", 53)
    try await windowMouse(.leftMouseDragged, bottom)
    try await windowMouse(.leftMouseUp, bottom)
    #expect(app.library.tasks(in: project) == before && drag.task == nil && drag.boardDrop == nil)
    try await liftCard(2, drag)
    let outside = CGPoint(x: middle.x, y: drag.board.viewport.minY - 20)
    try await windowMouse(.leftMouseDragged, outside)
    try await windowMouse(.leftMouseUp, outside)
    #expect(app.library.tasks(in: project) == before)
    let closed = try boardCard(5, drag)
    try await windowMouse(.leftMouseDown, CGPoint(x: closed.midX, y: closed.midY))
    try await windowMouse(.leftMouseUp, CGPoint(x: closed.midX, y: closed.midY))
    #expect(app.selectedTaskID == "card-5", "A click without a drag still opens details")
  }

  @Test func boardUsesTheKeyboardAndKeepsCheckboxClicksSeparate() async throws {
    defer { window.orderOut(nil) }
    let drag = try await showProjectBoard()
    let card = try boardCard(1, drag)
    let center = CGPoint(x: card.midX, y: card.midY)
    try await windowMouse(.leftMouseDown, center)
    try await windowMouse(.leftMouseUp, center)
    try await settle()
    try #require(app.selectedTaskID == "card-1")
    func move(_ key: String, code: UInt16) async throws {
      let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option, .function, .numericPad],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
        characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
      NSApp.sendEvent(event)
      try await settle()
    }
    try await move("\u{f700}", code: 126)
    #expect(app.library.tasks(in: "launch").first?.id == "card-1")
    try await move("\u{f701}", code: 125)
    #expect(app.library.tasks(in: "launch").prefix(2).map(\.id) == ["card-0", "card-1"])
    app.selectedTaskID = nil
    try await settle()
    let check = try boardCard(1, drag)
    let point = CGPoint(x: check.minX + 22, y: check.minY + 22)
    try await windowMouse(.leftMouseDown, point)
    try await windowMouse(.leftMouseUp, point)
    try await settle()
    #expect(app.library.task("card-1")?.isDone == true && app.selectedTaskID == nil)
  }

  @Test func inspectorCancelsFromTheMenuAndReopensWithTheArrow() async throws {
    defer { window.orderOut(nil) }
    _ = try await showProjectBoard()
    app.selectedTaskID = "card-1"
    try await settle(0.2)
    func tap(_ x: CGFloat, _ y: CGFloat) async throws {
      let point = CGPoint(x: window.contentView!.bounds.width - TaskPanel.width + x, y: y)
      try await windowMouse(.leftMouseDown, point)
      try await windowMouse(.leftMouseUp, point)
      try await settle(0.2)
    }
    // This sample has a single-line title and no separate work period.
    try await tap(64, 438)
    let menu = try #require(window.childWindows?.first { $0.isVisible })
    defer { menu.orderOut(nil) }
    menu.alphaValue = 0
    try await press(menu, "\u{f700}", 126)
    try await press(menu, "\r", 36)
    try await settle()
    #expect(app.library.task("card-1")?.stage == .cancelled)
    #expect(app.selectedTaskID == "card-1")
    try await tap(234, 438)
    #expect(app.library.task("card-1")?.stage == .toDo)
    app.undoToast()
    try await settle()
    #expect(app.library.task("card-1")?.stage == .cancelled)
    try await tap(64, 90)
    #expect(app.library.task("card-1")?.stage == .toDo)
  }

  @Test func boardKeepsTrackingWhileScrollingBothWays() async throws {
    defer { window.orderOut(nil) }
    window.setContentSize(NSSize(width: 970, height: 800))
    let drag = try await showProjectBoard()
    app.splitCalendar.options.split.isOpen = true
    try await settle(0.25)
    let view = drag.board.viewport
    try #require(view.width < 666)
    let right = CGPoint(x: view.maxX - 5, y: view.minY + 24)
    try await liftCard(0, drag)
    try await windowMouse(.leftMouseDragged, right)
    for _ in 0..<30 where drag.boardDrop?.column != .done { try await settle(0.05) }
    try #require(drag.boardDrop?.column == .done)
    try await windowMouse(.leftMouseUp, right)
    try await settle()
    #expect(app.library.tasks(in: "launch").first { $0.stage.column == .done }?.id == "card-0")
    app.undoToast()
    app.splitCalendar.options.split.isOpen = false
    for index in 7...45 {
      var item = TaskItem(id: "card-\(index)", title: "Extra task \(index)")
      item.projectID = "launch"
      item.sort = Double(index)
      app.library.add(item)
    }
    try await settle(0.35)
    let frame = try boardCard(0, drag)
    let bottom = CGPoint(x: frame.midX, y: drag.viewport.maxY - 8)
    let initialTop = drag.board.viewport.minY
    try await liftCard(0, drag)
    try await windowMouse(.leftMouseDragged, bottom)
    // Continue past the entire original card, even when many short rows fit.
    for _ in 0..<50 where drag.board.viewport.minY >= initialTop - frame.maxY || (drag.boardDrop?.index ?? 0) < 12 {
      try await settle(0.05)
    }
    try #require((drag.boardDrop?.index ?? 0) >= 12)
    #expect(drag.board.viewport.minY < initialTop - frame.maxY)
    let stop = CGPoint(x: bottom.x, y: bottom.y - 80)
    try await windowMouse(.leftMouseDragged, stop)
    try await settle(0.12)
    let slot = try #require(drag.boardDrop?.index)
    try await windowMouse(.leftMouseUp, stop)
    #expect(app.library.tasks(in: "launch").filter { $0.stage == .toDo }[slot].id == "card-0")
    app.undoToast()
    #expect(app.library.tasks(in: "launch").first?.id == "card-0")
  }

  @Test func dragsBoardCardsToTheCalendarAndBackToAnExactPosition() async throws {
    defer { window.orderOut(nil) }
    window.setContentSize(NSSize(width: 1280, height: 800))
    let list = try await showProjectBoard()
    let side = app.splitCalendar, calendar = side.drag
    side.options.split.isOpen = true
    side.options.hours = CalendarHours(first: 8, last: 18)
    side.date = app.today.adding(days: 35)!
    app.preferences.newTasks.length = 60
    try await settle(0.4)
    let original = try #require(app.library.task("card-1"))
    let slot = CGPoint(x: calendar.frame.minX + calendar.hoursArea.midX,
                       y: calendar.frame.minY + calendar.hoursArea.minY + 2 * calendar.hourHeight)
    let cancelled = try #require(app.library.task("card-5"))
    try await liftCard(5, list)
    try await windowMouse(.leftMouseDragged, slot)
    #expect(!calendar.fromList && !list.overCalendar)
    try await windowMouse(.leftMouseUp, slot)
    #expect(app.library.task("card-5") == cancelled)
    try await liftCard(1, list)
    try await windowMouse(.leftMouseDragged, slot)
    #expect(calendar.fromList && list.overCalendar && list.boardDrop == nil)
    try await windowMouse(.leftMouseUp, slot)
    try await settle(0.25)
    let scheduled = try #require(app.library.task("card-1"))
    #expect(scheduled.calendarWork == side.clock.work(Schedule(side.date, Clock("10:00"), to: Clock("11:00"))))
    #expect(scheduled.sort == original.sort && scheduled.stage == original.stage)
    let first = try boardCard(3, list)
    let target = CGPoint(x: first.midX, y: first.maxY + 4)
    let block = CGPoint(x: slot.x, y: slot.y + calendar.hourHeight / 2)
    try await windowMouse(.leftMouseDown, block)
    try await windowMouse(.leftMouseDragged, CGPoint(x: block.x - 12, y: block.y))
    try await windowMouse(.leftMouseDragged, target)
    #expect(list.boardDrop?.column == .doing && list.boardDrop?.index == 1)
    try await windowMouse(.leftMouseUp, target)
    try await settle()
    let cards = app.library.tasks(in: "launch").filter { $0.stage == .doing }
    #expect(cards.map(\.id) == ["card-3", "card-1", "card-4"])
    #expect(app.library.task("card-1")?.calendarWork == scheduled.calendarWork)
    app.undoToast()
    #expect(app.library.task("card-1") == scheduled)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsBoardAndCancelledTasks() async throws {
    defer { window.orderOut(nil) }
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let drag = try await showProjectBoard()
    for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      app.preferences.accent = mode == "light" ? .blue : .teal
      for (width, height) in [(1280, 800), (900, 650)] {
        window.setContentSize(NSSize(width: width, height: height))
        func capture(_ name: String) async throws {
          try await settle(0.22)
          let view = try #require(window.contentView)
          view.layoutSubtreeIfNeeded()
          let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
          view.cacheDisplay(in: view.bounds, to: bitmap)
          let png = try #require(bitmap.representation(using: .png, properties: [:]))
          try png.write(to: folder.appending(path: "\(name)-\(width)-\(mode).png"))
        }
        app.openProject("launch")
        app.showsBoard = true
        try await capture("board")
        let rect = try boardCard(3, drag)
        try await liftCard(1, drag)
        let point = CGPoint(x: rect.midX, y: rect.maxY + 4)
        try await windowMouse(.leftMouseDragged, point)
        try #require(drag.boardDrop?.column == .doing)
        try await capture("move")
        try await press(window, "\u{1b}", 53)
        try await windowMouse(.leftMouseUp, point)
        app.selectedTaskID = "card-5"
        try await capture("cancelled")
        let done = try #require(drag.board.columns[.done])
        #expect(done.minX >= drag.board.viewport.minX - 1 && done.maxX <= drag.board.viewport.maxX + 1)
        app.showsBoard = false
        try await capture("list")
        app.selectedTaskID = nil
      }
    }
    var skipped = TaskItem(title: "Book a meeting room")
    skipped.stage = .cancelled
    skipped.due = app.today.adding(days: -1)
    app.library.add(skipped)
    app.show(.tasks)
    app.taskList = .inbox
    for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.setContentSize(NSSize(width: 960, height: 780))
      window.appearance = NSAppearance(named: appearance)
      app.selectedTaskID = mode == "dark" ? skipped.id : nil
      try await settle(0.3)
      let view = try #require(window.contentView)
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: folder.appending(path: "inbox-cancelled-\(mode).png"))
    }
  }

  // MARK: Calendar

  /// The middle of a minute's place on a day.
  private func point(_ day: Int, minute: Double) -> CGPoint {
    let area = app.calendar.drag.hoursArea
    return CGPoint(x: area.minX + (CGFloat(day) + 0.5) * area.width / 7, y: area.minY + CGFloat(minute) / 60 * CGFloat(app.calendar.options.hourHeight))
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsPlanningViews() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    for (mode, appearance, width, height) in [("light", NSAppearance.Name.aqua, 900, 650), ("dark", .darkAqua, 1360, 850)] {
      window.setContentSize(NSSize(width: width, height: height))
      window.appearance = NSAppearance(named: appearance)
      func capture(_ name: String) async throws {
        try await settle(0.28)
        let view = try #require(window.contentView)
        view.layoutSubtreeIfNeeded()
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "p4-\(name)-\(mode).png"))
      }
      app.show(.projects)
      app.projectLayout = .cards
      try await capture("cards")
      app.projectLayout = .table
      try await capture("table")
      app.show(.habits)
      try await capture("habits")
      app.show(.calendar)
      app.calendar.options.dayCount = 14
      for view in CalendarView.allCases {
        app.calendar.view = view
        try await capture(view.rawValue)
      }
    }
  }

  @Test func linkedFolderInMainWindow() async throws {
    let data = Self.folder(), files = Self.folder()
    defer {
      try? FileManager.default.removeItem(at: data)
      try? FileManager.default.removeItem(at: files)
    }
    try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    let path = files.appending(path: "Field notes.md")
    let markdown = "## Next steps\n\nReview **the plan** and the [project](https://example.com).\n\n- [x] Read notes\n- [ ] Share findings\n"
    try Data(markdown.utf8).write(to: path)
    try await app.open(data)
    let storage = try #require(app.storage)
    try await storage.linkFolder(storage.scanFolder(files), named: "Research")
    let book = try #require(app.library.notebooks.first { $0.rootID != nil })
    let note = try #require(app.library.notes.first { $0.isLinked })
    app.open(book)
    try await settle()
    func capture(_ name: String) async throws {
      guard let dir = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] else { return }
      for (mode, appearance, width) in [("light", NSAppearance.Name.aqua, 900), ("dark", .darkAqua, 1200)] {
        window.setContentSize(NSSize(width: width, height: 740))
        window.appearance = NSAppearance(named: appearance)
        try await settle(0.25)
        let view = try #require(window.contentView)
        view.layoutSubtreeIfNeeded()
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: dir).appending(path: "p6-\(name)-\(mode).png"))
      }
    }
    try await capture("folder")
    app.open(note.id)
    try await settle(0.3)
    #expect(app.note?.doc.firstChild?.type.name == "heading")
    try await capture("note")
    #expect(await app.save())
    #expect(try Data(contentsOf: path) == Data(markdown.utf8))
    try Data("From another editor".utf8).write(to: path)
    try await storage.refreshFolder(try #require(book.rootID))
    #expect(app.note?.doc.textContent == "From another editor")
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsCrowdedCalendarAndLongLabels() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let project = Project(name: "Quarterly customer feedback and product development planning", tint: .violet)
    app.library.add(project)
    let week = app.today.startOfWeek(1).adding(days: 7)!.following(7)
    let names = ["Customer interviews with the international partnerships team",
                 "Review vendor proposals", "Book a meeting room", "Workshop", "Lunch and catch up"]
    let events = [(1, 540, 660), (1, 570, 615), (1, 585, 645), (3, 600, 720), (4, 750, 795)]
    var tasks: [TaskItem] = []
    for (index, event) in events.enumerated() {
      var task = TaskItem(title: names[index])
      task.schedule = Schedule(week[event.0], Clock(minutes: event.1), to: Clock(minutes: event.2))
      task.projectID = [project.id, "shop", "beds", "shop", project.id][index]
      task.tags = ["international-partnerships-working-group", "customer-research"]
      app.library.add(task)
      tasks.append(task)
    }
    var trip = TaskItem(title: "Annual planning retreat")
    trip.setCalendarWork(CalendarWork(.allDay(week[2], week[4]), linked: true))
    app.library.add(trip)
    var filter = TaskFilter(name: "Product planning and customer feedback across all regions")
    filter.tags = tasks[0].tags
    filter.projects = [project.id, "shop"]
    app.preferences.filters.append(filter)
    app.calendar.date = week[1]
    for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      app.preferences.accent = mode == "light" ? .blue : .teal
      for (width, height) in [(1280, 800), (900, 650), (720, 480)] {
        window.setContentSize(NSSize(width: width, height: height))
        func capture(_ name: String) async throws {
          try await settle(0.3)
          let view = try #require(window.contentView)
          view.layoutSubtreeIfNeeded()
          let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
          view.cacheDisplay(in: view.bounds, to: image)
          try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name)-\(width)-\(mode).png"))
        }
        app.show(.calendar)
        app.calendar.view = .week
        try await capture("overlap")
        app.selectTask(tasks[0].id)
        try await capture("inspector")
        app.openFilter(filter.id)
        try await capture("long-filter")
        app.editFilter(filter.id)
        try await capture("long-form")
        app.dismissOverlay()
      }
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsSplitCalendars() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let calendar = app.splitCalendar
    calendar.options.displayZone = "Asia/Tokyo"
    calendar.options.hours = CalendarHours(first: 8, last: 19)
    calendar.options.split.isOpen = true
    let day = calendar.today.adding(days: 7)!
    calendar.date = day
    app.calendar.date = day
    var tasks: [TaskItem] = []
    let work = [("Set up the display", 450, 510), ("Review the winter catalogue", 555, 645),
                ("Call the print shop", 600, 630), ("Lunch with the team", 720, 780),
                ("Prepare the inventory list", 870, 945), ("Check the lights", 1170, 1215)]
    for (index, event) in work.enumerated() {
      var task = TaskItem(title: event.0)
      task.projectID = index == 3 ? nil : "shop"
      task.isStarted = index == 1
      let date = Schedule(day, Clock(minutes: event.1), to: Clock(minutes: event.2))
      task.setCalendarWork(try #require(calendar.clock.work(date)))
      app.library.add(task)
      tasks.append(task)
    }
    let filter = TaskFilter(name: "Quarterly planning with partners and suppliers")
    app.preferences.filters.append(filter)
    for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      app.preferences.accent = mode == "light" ? .blue : .teal
      for (width, height) in [(1280, 800), (900, 650), (720, 480)] {
        window.setContentSize(NSSize(width: width, height: height))
        func capture(_ name: String) async throws {
          try await settle(0.32)
          let view = try #require(window.contentView)
          view.layoutSubtreeIfNeeded()
          let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
          view.cacheDisplay(in: view.bounds, to: bitmap)
          let png = try #require(bitmap.representation(using: .png, properties: [:]))
          try png.write(to: folder.appending(path: "\(name)-\(width)-\(mode).png"))
        }
        app.show(.tasks)
        app.taskList = .today
        calendar.view = .day
        try await capture("split-tasks")
        app.openProject("shop")
        app.showsBoard = false
        try await capture("split-project")
        app.showsBoard = true
        calendar.view = .days
        try await capture("split-board")
        app.openFilter(filter.id)
        calendar.view = .week
        try await capture("split-filter")
        calendar.view = .day
        app.selectTask(tasks[1].id)
        try await capture("split-inspector")
        app.show(.calendar)
        app.calendar.view = .week
        try await capture("hours")
      }
    }
  }

  @Test func splitCalendarMovesTasksAcrossTheDivider() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    let calendar = app.splitCalendar, drag = calendar.drag
    calendar.date = app.today.adding(days: 35)!
    calendar.options.split.isOpen = true
    calendar.options.displayZone = "Asia/Tokyo"
    calendar.options.hours = CalendarHours(first: 8, last: 18)
    app.preferences.newTasks.length = 60
    app.show(.tasks)
    app.taskList = .inbox
    var item = TaskItem(title: "Prepare for the review")
    item.isStarted = true
    item.due = calendar.date.adding(days: 1)
    app.library.add(item)
    try await settle(0.45)
    let original = try #require(app.library.task(item.id))
    let list = try #require(Self.drag)
    #expect(drag.list === list && calendar.view == .day && app.calendar.view == .week)
    let row = try #require(list.frames[item.id]).offsetBy(dx: list.list.minX, dy: list.list.minY)
    let handle = CGPoint(x: row.minX - 20, y: row.midY - 56)
    let landing = CGPoint(x: drag.frame.minX + drag.hoursArea.midX,
                          y: drag.frame.minY - 56 + drag.hoursArea.minY + 2 * drag.hourHeight)
    try await calendarMouse(.leftMouseDown, handle)
    try await calendarMouse(.leftMouseDragged, CGPoint(x: handle.x + 60, y: handle.y + 4))
    try await calendarMouse(.leftMouseDragged, landing)
    #expect(drag.fromList && list.overCalendar)
    #expect(app.library.task(item.id) == original)
    #expect(drag.drop == .time(calendar.date, minute: 600))
    try await calendarMouse(.leftMouseUp, landing)
    try await settle(0.25)
    let moved = try #require(app.library.task(item.id))
    #expect(moved.stage == .doing && moved.due == original.due)
    #expect(moved.work == calendar.clock.work(Schedule(calendar.date, Clock(minutes: 600), to: Clock(minutes: 660)), linked: false))
    #expect(!list.overCalendar && !drag.isActive)
    let block = CGPoint(x: landing.x, y: landing.y + 22)
    try await calendarMouse(.leftMouseDown, block)
    try await calendarMouse(.leftMouseDragged, CGPoint(x: landing.x - 20, y: block.y + 10))
    try await settle()
    try #require(list.canUnschedule && !list.unscheduleArea.isNull)
    let remove = CGPoint(x: list.unscheduleArea.midX, y: list.unscheduleArea.midY - 56)
    try await calendarMouse(.leftMouseDragged, remove)
    #expect(list.overUnschedule && list.incoming?.id == item.id)
    try await calendarMouse(.leftMouseUp, remove)
    try await settle()
    #expect(app.library.task(item.id) == original)
    #expect(!list.overUnschedule && list.incoming == nil)
    app.undoToast()
    #expect(app.library.task(item.id) == moved)
  }

  @Test func splitCalendarOptionsAndDraftStayInSync() async throws {
    app.show(.tasks)
    app.taskList = .inbox
    try await settle(0.25)
    let input = try field("Add a task")
    window.makeFirstResponder(input)
    try await type("Plan a review")
    app.preferences.calendar.split.isOpen = true
    try await settle(0.3)
    let side = app.splitCalendar
    side.view = .days
    side.dayCount = 4
    side.options.hours = CalendarHours(first: 9, last: 17)
    app.calendar.options.displayZone = "America/Los_Angeles"
    try await settle(0.3)
    #expect(side.clock == app.calendar.clock && side.today == app.calendar.today)
    #expect(app.calendar.options.hours == side.options.hours && app.calendar.view == .week)
    #expect(side.days.count == 4 && app.calendar.days.count == 7)
    #expect(abs(side.drag.hoursArea.height - 432) < 0.5)
    #expect(app.preferences.calendar.split.dayCount == 4)
    app.preferences.calendar.split.isOpen = false
    try await settle()
    #expect(try field("Add a task").string == "Plan a review")
    #expect(!app.showsCalendarSplit && side.drag.list == nil)
    app.preferences.calendar.split.isOpen = true
    app.taskList = .completed
    try await settle()
    #expect(!app.supportsCalendarSplit && !app.showsCalendarSplit)
    app.openProject("shop")
    try await settle()
    #expect(app.showsCalendarSplit && side.view == .days && side.dayCount == 4)
  }

  @Test func searchCalendarZonesByCityAndKeyboard() async throws {
    #expect(CalendarZoneList.matches("new york").contains("America/New_York"))
    #expect(CalendarZoneList.matches("Jakarta") == ["Asia/Jakarta"])
    var result: String? = "UTC"
    let host = NSHostingView(rootView: CalendarZoneList(selected: result) { result = $0 })
    window.contentView = host
    try await settle(0.2)
    let input = try field("Find a city or time zone")
    window.makeFirstResponder(input)
    try await type("no such zone")
    try await returnKey()
    #expect(result == "UTC")
    try await escape()
    #expect(input.string.isEmpty)
    try await type("tokyo")
    try await returnKey()
    #expect(result == "Asia/Tokyo")
    try await escape()
    try await type("This Mac")
    try await returnKey()
    #expect(result == nil)
  }

  @Test func resizeSplitAndScrollWideCalendarsWhileDragging() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    app.show(.tasks)
    let side = app.splitCalendar, drag = side.drag
    side.options.split.isOpen = true
    side.options.hours = CalendarHours(first: 8, last: 17)
    side.date = app.today.startOfWeek(side.options.firstWeekday).adding(days: 14)!
    try await settle(0.3)
    let divider = CGPoint(x: drag.frame.minX - 4, y: 350)
    let next = CGPoint(x: divider.x + 90, y: divider.y)
    try await calendarMouse(.leftMouseDown, divider)
    try await calendarMouse(.leftMouseDragged, next)
    try await calendarMouse(.leftMouseUp, next)
    try await settle(0.25)
    #expect(side.options.split.width == 370 && abs(drag.frame.width - 370) < 1)
    side.view = .week
    try await settle(0.35)
    let left = drag.hoursArea.minX
    let task = TaskItem(title: "Across the week")
    let edge = CGPoint(x: drag.frame.maxX - 3, y: drag.frame.minY + drag.hoursInSight.minY + 120)
    #expect(drag.previewFromList(task, at: edge))
    try await settle(0.45)
    #expect(drag.hoursArea.minX < left - 50)
    #expect(abs(drag.hoursArea.minX - drag.allDayArea.minX) < 1)
    #expect(drag.previewFromList(task, at: CGPoint(x: drag.frame.minX + 20, y: edge.y)))
    #expect(drag.drop == nil, "The pinned hour labels cannot receive a task")
    _ = drag.finish()
    side.reveal(side.days.last!)
    try await settle(0.25)
    #expect(drag.hoursArea.maxX <= drag.frame.width + 1)
    side.view = .month
    try await settle(0.35)
    #expect(drag.monthArea.width > drag.frame.width && drag.hoursArea.isNull)
    #expect(drag.monthInSight.maxY <= drag.frame.height + 1 && !drag.columnsInSight.isNull)
    let monthEdge = CGPoint(x: drag.frame.minX + 5, y: drag.frame.minY + drag.monthInSight.minY + 35)
    #expect(drag.previewFromList(task, at: monthEdge))
    for _ in 0..<30 where drag.monthArea.minX < -1 { try await settle(0.05) }
    #expect(drag.monthArea.minX >= -1)
    _ = drag.finish()
    side.view = .agenda
    try await settle()
    #expect(!drag.previewFromList(task, at: edge) && !drag.isActive)
  }

  @Test func splitProjectAddsATaskAtTheDisplayedTime() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    app.openProject("shop")
    let side = app.splitCalendar, drag = side.drag
    side.options.split.isOpen = true
    side.options.hours = CalendarHours(first: 9, last: 19)
    side.options.displayZone = "America/New_York"
    side.date = Day("2027-01-29")!
    try await settle(0.4)
    let point = CGPoint(x: drag.frame.minX + drag.hoursArea.midX,
                        y: drag.frame.minY + drag.hoursArea.minY + drag.hourHeight * 1.55)
    try await click(window, point)
    #expect(side.slot == .init(day: side.date, minute: 630))
    let popup = try #require(window.childWindows?.first(where: { $0.isVisible }))
    popup.alphaValue = 0
    defer { popup.orderOut(nil) }
    let input = try #require(fields(popup.contentView).first { $0.owner.placeholder == "What’s the plan?" })
    input.insertText("Confirm the workshop venue", replacementRange: input.selectedRange())
    _ = input.owner.onKey(.submit, input.selectedRange())
    try await settle(0.35)
    let added = try #require(app.library.tasks.first { $0.title == "Confirm the workshop venue" })
    #expect(added.projectID == "shop" && side.clock.schedule(of: added).time == Clock("10:30"))
    #expect(added.moment == side.clock.instant(side.date, minute: 630))
    let moment = added.moment
    side.options.displayZone = "Asia/Tokyo"
    #expect(side.clock.schedule(of: added).time == Clock("00:30"))
    #expect(side.clock.schedule(of: added).day == side.date.adding(days: 1))
    app.editTask(added.id)
    let edit = try #require(app.taskEdit?.composer)
    #expect(edit.draft.time == Clock("00:30"))
    edit.text = "Updated workshop"
    app.finishEdit()
    let updated = try #require(app.library.task(added.id))
    #expect(updated.title == "Updated workshop" && updated.moment == moment)
    #expect(updated.work == added.work && updated.schedule == added.schedule)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsCalendarPreferences() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    app.preferences.calendar.displayZone = "America/Los_Angeles"
    app.preferences.calendar.hours = CalendarHours(first: 8, last: 18)
    app.preferences.calendar.split.isOpen = true
    for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      let pages = [
        ("calendar-options", AnyView(CalendarOptions(calendar: app.splitCalendar))),
        ("calendar-zones", AnyView(CalendarZoneList(selected: app.calendar.options.displayZone) { _ in })),
      ]
      for (name, page) in pages {
        let view = NSHostingView(rootView: page)
        view.frame.size = view.fittingSize
        let panel = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: appearance)
        panel.contentView = view
        try await settle(0.35)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: folder.appending(path: "\(name)-\(mode).png"))
      }
    }
  }

  @Test func calendarBoardDropCompletesRepeatsAndUndoesTheMove() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    window.setContentSize(NSSize(width: 970, height: 840))
    let side = app.splitCalendar, drag = side.drag
    side.options.split.isOpen = true
    side.options.hours = CalendarHours(first: 8, last: 19)
    side.date = side.today.adding(days: 21)!
    var item = TaskItem(title: "Recurring status review")
    item.schedule = Schedule(side.date, Clock("10:00"), to: Clock("11:00"), repeats: .init(.week))
    app.library.add(item)
    let before = try #require(app.library.task(item.id))
    let count = app.library.tasks.count
    app.openProject("shop")
    app.showsBoard = true
    try await settle(0.4)
    let list = try #require(drag.list)
    let board = list.board.viewport
    try #require(!board.isNull && board.width < 666)
    let block = CGPoint(x: drag.frame.minX + drag.hoursArea.midX, y: drag.hoursArea.minY + drag.hourHeight * 2.5)
    let edge = CGPoint(x: board.maxX - 6, y: board.minY + 10)
    try await calendarMouse(.leftMouseDown, block)
    try await calendarMouse(.leftMouseDragged, CGPoint(x: block.x - 15, y: block.y + 1))
    try await calendarMouse(.leftMouseDragged, edge)
    for _ in 0..<30 where list.boardDrop?.column != .done { try await settle(0.05) }
    try #require(list.boardDrop?.column == .done)
    let done = try #require(list.board.columns[.done])
    let target = CGPoint(x: min(done.midX, board.maxX - 6), y: edge.y)
    try await calendarMouse(.leftMouseUp, target)
    try await settle()
    #expect(app.library.tasks.count == count + 1)
    let next = try #require(app.library.task(item.id))
    #expect(next.projectID == "shop" && !next.isDone && next.due == side.date.adding(days: 7))
    #expect(app.library.tasks.contains { $0.title == item.title && $0.isDone && $0.projectID == "shop" })
    app.undoToast()
    #expect(app.library.tasks.count == count && app.library.task(item.id) == before)
    try await settle(0.2)
    try await calendarMouse(.leftMouseDown, block)
    try await calendarMouse(.leftMouseDragged, CGPoint(x: block.x - 15, y: block.y + 1))
    try await calendarMouse(.leftMouseDragged, target)
    try #require(drag.isActive)
    try await press(window, "\u{1b}", 53)
    try await calendarMouse(.leftMouseUp, target)
    #expect(!drag.isActive && list.incoming == nil)
    #expect(app.library.tasks.count == count && app.library.task(item.id) == before)
  }

  @Test func calendarSplitDoesNotLeakBetweenLists() async throws {
    app.show(.tasks)
    app.preferences.calendar.split.isOpen = true
    try await settle(0.3)
    let side = app.splitCalendar, drag = side.drag
    try #require(!drag.frame.isNull && !drag.hoursArea.isNull)
    let first = drag.list
    app.openProject("shop")
    try await settle(0.3)
    #expect(drag.list != nil && first !== drag.list)
    #expect(!drag.frame.isNull && !drag.hoursArea.isNull && !drag.columnsInSight.isNull)
    app.show(.tasks)
    app.taskList = .next7
    try await settle(0.3)
    #expect(drag.list != nil && !drag.frame.isNull && !drag.hoursArea.isNull)
    #expect(drag.list?.sections.map(\.title).contains("Tomorrow") == true)
    app.show(.calendar)
    try await settle(0.3)
    #expect(drag.list == nil && drag.frame.isNull && drag.hoursArea.isNull)
    #expect(!app.calendar.drag.hoursArea.isNull)
  }

  @Test func calendarOptionsPickHoursAndZoneInPlace() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    app.show(.tasks)
    let side = app.splitCalendar
    side.options.split.isOpen = true
    side.options.hours = CalendarHours(first: 8, last: 19)
    try await settle(0.4)
    let frame = side.drag.frame
    try await click(window, CGPoint(x: frame.maxX - 32, y: frame.minY + 30))
    func child(of parent: NSWindow) throws -> NSWindow {
      let popup = try #require(parent.childWindows?.first { $0.isVisible })
      popup.alphaValue = 0
      return popup
    }
    let options = try child(of: window)
    defer { options.orderOut(nil) }
    let view = try #require(options.contentView)
    func choose(x: CGFloat, row: CGFloat) async throws {
      let y = view.bounds.midY + (row - 2.5) * 44 - 3
      try await click(options, CGPoint(x: view.bounds.midX + x, y: view.isFlipped ? y : view.bounds.height - y))
    }
    try await choose(x: 10, row: 2)
    let first = try child(of: options)
    defer { first.orderOut(nil) }
    try await press(first, "\u{f701}", 125)
    try await press(first, "\r", 36)
    try await settle(0.3)
    #expect(side.options.hours.first == 9 && options.isVisible)
    try await choose(x: 115, row: 2)
    let last = try child(of: options)
    defer { last.orderOut(nil) }
    try await press(last, "\u{f700}", 126)
    try await press(last, "\r", 36)
    try await settle(0.3)
    #expect(side.options.hours.last == 18 && options.isVisible)
    try await choose(x: 104, row: 3)
    let zones = try child(of: options)
    defer { zones.orderOut(nil) }
    let input = try #require(fields(zones.contentView).first { $0.owner.placeholder == "Find a city or time zone" })
    input.insertText("Jakarta", replacementRange: input.selectedRange())
    try await settle()
    _ = input.owner.onKey(.submit, input.selectedRange())
    try await settle(0.3)
    #expect(side.options.displayZone == "Asia/Jakarta" && !zones.isVisible && options.isVisible)
    #expect(app.preferences.calendar == app.calendar.options)
    #expect(app.calendar.options.hours == CalendarHours(first: 9, last: 18))
    try await choose(x: 0, row: 5.2)
    #expect(!app.showsCalendarSplit && !options.isVisible)
  }

  @Test func calendarCanReachTasksOutsideVisibleHours() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    app.show(.tasks)
    let side = app.splitCalendar
    side.options.split.isOpen = true
    side.options.hours = CalendarHours(first: 8, last: 18)
    side.date = side.today.adding(days: 21)!
    var task = TaskItem(title: "Morning preparations")
    task.schedule = Schedule(side.date, Clock("06:30"), to: Clock("07:00"))
    app.library.add(task)
    try await settle(0.35)
    let before = app.library.task(task.id)
    func dropdown() async throws -> NSWindow {
      let frame = side.drag.frame
      try await click(window, CGPoint(x: frame.maxX - 84, y: frame.minY + 113))
      let popup = try #require(window.childWindows?.first { $0.isVisible })
      popup.alphaValue = 0
      return popup
    }
    let first = try await dropdown()
    defer { first.orderOut(nil) }
    try await press(first, "\u{f701}", 125)
    try await press(first, "\r", 36)
    try await settle(0.25)
    #expect(app.selectedTaskID == task.id && side.options.hours.first == 8)
    app.selectedTaskID = nil
    try await settle(0.25)
    let last = try await dropdown()
    defer { last.orderOut(nil) }
    try await press(last, "\u{f700}", 126)
    try await press(last, "\r", 36)
    try await settle(0.25)
    #expect(side.options.hours == .full && app.calendar.options.hours == .full)
    #expect(app.library.task(task.id) == before)
  }

  @Test func splitCalendarUndoRestoresManualOrderAndKeepsLaterTyping() throws {
    app.show(.tasks)
    app.taskList = .next7
    app.preferences.calendar.split.isOpen = true
    let today = app.calendar.today, tomorrow = today.adding(days: 1)!
    let rows = app.library.sections(.next7, today: today, dates: app.taskDates)
    let current = try #require(rows.first { $0.order == .onDay(today) })
    let destination = try #require(rows.first { $0.order == .onDay(tomorrow) })
    app.library.arrange(current.tasks.map(\.id).reversed(), on: today)
    let before = app.library.tasks
    let original = try #require(app.library.task(current.tasks[0].id))
    app.dropOnList(original, at: .init(section: destination, index: 0, y: 0))
    #expect(app.library.task(original.id)?.due == tomorrow)
    app.undoToast()
    #expect(app.library.tasks == before)
    app.schedule(original, .time(tomorrow, minute: 570))
    app.library.updateTask(original.id) { $0.title = "Keep this newer title" }
    app.undoToast()
    var expected = original
    expected.title = "Keep this newer title"
    #expect(app.library.task(original.id) == expected)
  }

  @Test func calendarKeysRespectModifiersAndOverlays() async throws {
    app.show(.calendar)
    try await settle(0.25)
    func press(_ key: String, _ modifiers: NSEvent.ModifierFlags = []) -> Bool {
      app.useCalendarKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!)
    }
    window.makeFirstResponder(nil)
    #expect(press("d") && app.calendar.view == .day)
    #expect(press("\u{f703}") && app.calendar.date == app.today.adding(days: 1))
    #expect(press("\u{f702}") && app.calendar.date == app.today)
    #expect(press("3") && app.calendar.view == .month)
    #expect(press("y") && app.calendar.view == .year)
    #expect(press("5") && app.calendar.view == .agenda)
    #expect(press("w") && app.calendar.view == .week)
    #expect(!press("1", .command) && !press("m", .control))
    #expect(press("n") && app.calendar.slot?.fromHeader == true)
    #expect(!press("m"))
    app.calendar.slot = nil
    try await settle()
    app.present(.search)
    #expect(!press("d") && app.calendar.view == .week)
    app.dismissOverlay()
    app.show(.tasks)
    #expect(!press("d"))
  }

  @Test func calendarGridStaysInPlaceWhenTaskDetailsReplaceTheTray() async throws {
    app.show(.calendar)
    let task = try #require(app.library.unplanned().first)
    let grid = app.calendar.drag
    for width in [1060, 1280, 1512] {
      window.setContentSize(NSSize(width: width, height: 800))
      try await settle(0.3)
      let hours = grid.hoursArea, allDay = grid.allDayArea
      try #require(hours.width > 0 && allDay.width > 0)
      app.selectTask(task.id)
      try await settle(0.25)
      #expect(grid.hoursArea.width == hours.width && grid.allDayArea.width == allDay.width)
      app.selectedTaskID = nil
      try await settle(0.25)
      #expect(grid.hoursArea.width == hours.width && grid.allDayArea.width == allDay.width)
    }
  }

  @Test func calendarTrayAddsUnscheduledTasksWithTheMonthOpenOrCollapsed() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    let date = app.calendar.date
    let content = try #require(window.contentView)
    let width = content.bounds.width
    let addButtonY: CGFloat = 353
    #expect(!fields().contains { $0.owner.placeholder == "Add to Inbox" })

    func capture(_ view: NSView, _ name: String, in rect: CGRect) throws {
      guard let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] else { return }
      let image = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
      view.cacheDisplay(in: rect, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: name + ".png"))
    }

    func openInbox(at y: CGFloat) async throws -> NSWindow {
      try await click(window, CGPoint(x: width - 32, y: y))
      let popup = try #require(window.childWindows?.first { $0.isVisible })
      popup.alphaValue = 0
      let panel = try #require(popup.contentView)
      let input = try #require(fields(panel).first { $0.owner.placeholder == "Add to Inbox" })
      #expect(popup.firstResponder === input && input.string.isEmpty)
      #expect(popup.frame.width > TaskPanel.width)
      try capture(panel, "tray-add", in: panel.bounds)
      try await press(popup, "w", 13)
      try await press(popup, "t", 17)
      try await press(popup, "\u{f702}", 123)
      #expect(input.string == "wt" && app.calendar.date == date && app.calendar.view == .week)
      return popup
    }

    let tray = CGRect(x: width - TaskPanel.width, y: 56, width: TaskPanel.width, height: content.bounds.height - 56)
    try capture(content, "tray-month", in: tray)
    let first = try await openInbox(at: addButtonY)
    defer { first.orderOut(nil) }
    try await press(first, "\u{1b}", 53)
    try await settle(0.3)
    #expect(!first.isVisible && !app.library.tasks.contains { $0.title == "wt" })

    try await click(window, CGPoint(x: tray.minX + 66, y: 84))
    try capture(content, "tray-week", in: tray)
    let second = try await openInbox(at: addButtonY - 5 * 32)
    defer { second.orderOut(nil) }
    try await press(second, "\r", 36)
    try await settle(0.3)
    let saved = try #require(app.library.unplanned(today: app.calendar.today).first { $0.title == "wt" })
    #expect(!second.isVisible && saved.projectID == nil && saved.due == nil)
  }

  @Test func calendarPreviewAndUndoRespectWorkAndDeadline() throws {
    let drag = app.calendar.drag, days = app.today.following(7)
    drag.days = days
    drag.allDayArea = CGRect(x: 0, y: 0, width: 700, height: 80)
    drag.hoursArea = CGRect(x: 0, y: 80, width: 700, height: 24 * 54)
    drag.hoursInSight = drag.hoursArea
    let first = point(1, minute: 543), last = point(1, minute: 662)
    drag.select(on: days[1], timed: true, from: last, to: first)
    let selection = try #require(drag.finishSelection())
    let composer = app.composer(.init(calendarRange: selection.range))
    composer.text = "Prototype review"
    let task = try #require(composer.submit())
    #expect(task.schedule == Schedule(days[1], Clock("09:00"), to: Clock("11:15")))
    drag.select(on: days[1], timed: true, from: first, to: last)
    drag.cancel()
    drag.select(on: days[1], timed: true, from: first, to: point(2, minute: 720))
    #expect(drag.finishSelection() == nil)
    drag.select(on: days[1], timed: true, from: first, to: point(2, minute: 720))
    let wide = try #require(drag.finishSelection()?.range)
    let trip = app.composer(.init(calendarRange: wide))
    trip.text = "Trip"
    #expect(trip.submit()?.work == wide)
    trip.text = "Change time"
    trip.setSchedule(Schedule(days[3], Clock("12:00")))
    #expect(trip.submit()?.work == nil)
    let a = CGPoint(x: 120, y: 40), b = CGPoint(x: 470, y: 40)
    drag.select(on: days[1], timed: false, from: a, to: b)
    let span = try #require(drag.finishSelection()?.range)
    #expect(span.first == days[1] && span.last == days[4])
    var dated = TaskItem(title: "Independent deadline")
    dated.due = days[6]
    dated.place(.time(days[1], minute: 600), fromTray: true)
    dated.place(.length(60))
    app.library.add(dated)
    drag.move(dated, .resize(.start), to: first)
    #expect(drag.preview?.work?.start == Date(days[1], Clock("09:00")!))
    #expect(drag.landingTime == drag.preview)
    #expect(app.library.task(dated.id)?.work == dated.work)
    let move = try #require(drag.finish())
    app.reschedule(move.before, move.after)
    #expect(app.library.task(dated.id)?.due == days[6] && app.library.task(dated.id)?.work == move.after.work)
    app.undoToast()
    #expect(app.library.task(dated.id)?.work == dated.work)
    drag.move(dated, .chip(days[6]), to: a)
    #expect(drag.preview?.due == days[1])
    #expect(drag.landingTime == nil && drag.landingWork == nil)
    _ = drag.finish()
    var away = TaskItem(title: "Away")
    away.setCalendarWork(span)
    drag.move(away, .resize(.end), to: CGPoint(x: 560, y: 32))
    #expect(drag.finish()?.after.work?.last == days[5])
  }

  @Test func calendarKeepsVisibleTimeAndRevealsTheRequestedDate() async throws {
    window.setContentSize(NSSize(width: 900, height: 650))
    app.show(.calendar)
    try await settle(0.3)
    let calendar = app.calendar, drag = calendar.drag
    drag.scrollBy(-2000)
    try await settle()
    drag.scrollBy(540)
    try await settle()
    calendar.options.hourHeight = 72
    try await settle(0.25)
    #expect(abs(drag.minute(at: drag.hoursInSight.minY) - 600) < 2)
    let last = Day("2026-08-31")!
    calendar.date = last
    calendar.view = .month
    try await settle(0.3)
    #expect(drag.weekHeights.count == 6)
    drag.scrollBy(-2000)
    try await settle()
    #expect(drag.monthArea.maxY > drag.monthInSight.maxY)
    calendar.reveal(last)
    try await settle(0.2)
    #expect(abs(drag.monthArea.maxY - drag.monthInSight.maxY) < 1)
  }

  private func showCalendarForGestures() async throws {
    window.alphaValue = 0
    window.orderBack(nil)
    // An inactive test window normally discards gestures until the first activation.
    let host = NSHostingView(rootView: MainWindow(app: app).allowsWindowActivationEvents())
    host.sizingOptions = []
    window.contentView = host
    app.calendar.date = app.today.adding(days: 35)!
    app.show(.calendar)
    try await settle(0.4)
  }

  private func calendarMouse(_ kind: NSEvent.EventType, _ point: CGPoint) async throws {
    try await windowMouse(kind, CGPoint(x: point.x, y: point.y + 56))
  }

  private func windowMouse(_ kind: NSEvent.EventType, _ point: CGPoint) async throws {
    let content = try #require(window.contentView)
    let event = try #require(NSEvent.mouseEvent(with: kind, location: content.convert(point, to: nil),
      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    NSApp.sendEvent(event)
    try await settle(0.05)
  }

  @Test func popoverMotionRespectsPreferencesAndClosesImmediately() throws {
    var enabled = true
    let motion = PopoverMotion { enabled }
    defer { withExtendedLifetime(motion) {} }
    let picker = NSPopover()
    let controller = NSHostingController(rootView: Text("Picker"))
    picker.contentViewController = controller
    let panel = NSWindow(contentViewController: controller)
    defer { panel.orderOut(nil) }
    controller.view.wantsLayer = true
    let layer = try #require(panel.contentView?.layer)
    let center = NotificationCenter.default
    center.post(name: NSPopover.willShowNotification, object: picker)
    #expect(!picker.animates)
    center.post(name: NSPopover.didShowNotification, object: picker)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      #expect(layer.animation(forKey: "stash.popover")?.duration == 0.16)
    }
    picker.animates = true
    center.post(name: NSPopover.willCloseNotification, object: picker)
    #expect(!picker.animates)
    layer.removeAnimation(forKey: "stash.popover")
    enabled = false
    center.post(name: NSPopover.didShowNotification, object: picker)
    #expect(layer.animation(forKey: "stash.popover") == nil)
  }

  @Test func calendarDatePopoverOwnsArrowsAndEscape() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    let start = Day("2027-01-31")!
    app.calendar.date = start
    app.calendar.options.firstWeekday = 0
    try await settle()
    func chooser() async throws -> NSWindow {
      let title = CGPoint(x: 95, y: 32)
      try await calendarMouse(.leftMouseDown, title)
      try await calendarMouse(.leftMouseUp, title)
      try await settle(0.35)
      let popup = try #require(window.childWindows?.first(where: { $0.isVisible }))
      popup.alphaValue = 0
      return popup
    }
    let popup = try await chooser()
    defer { popup.orderOut(nil) }
    try await press(popup, "\u{f703}", 124)
    try await press(popup, "\u{f701}", 125)
    #expect(app.calendar.date == start)
    try await press(popup, "\r", 36)
    try await settle(0.3)
    #expect(app.calendar.date == start.adding(days: 8) && !popup.isVisible)
    let other = try await chooser()
    defer { other.orderOut(nil) }
    try await press(other, "\u{f702}", 123)
    try await press(other, "\u{1b}", 53)
    try await settle(0.3)
    #expect(app.calendar.date == start.adding(days: 8) && !other.isVisible)
  }

  @Test func tagPickerNavigatesUnfilteredAndLongLists() async throws {
    var source = TaskItem(title: "Tagged")
    source.tags = (0..<12).map { String(format: "test-group-%02d", $0) }
    app.library.add(source)
    var result: String?
    let host = NSHostingView(rootView: TagPicker(library: app.library, tags: []) { tag, _ in result = tag })
    window.contentView = host
    try await settle(0.2)
    let input = try field("Find or add a tag")
    window.makeFirstResponder(input)
    try await key("\u{f700}", code: 126)
    try await returnKey()
    #expect(result == app.library.taskTags.sorted().last)
    try await down()
    try await returnKey()
    #expect(result == app.library.taskTags.sorted().first)
    try await type("test-group-")
    for _ in 0..<9 { try await down() }
    try await returnKey()
    #expect(result == "test-group-09" && input.string.isEmpty)
    try await type("new tag")
    try await escape()
    #expect(input.string.isEmpty && result == "test-group-09")
    try await type("new tag")
    try await returnKey()
    #expect(result == "new-tag")
  }

  @Test func dragOnCalendarOpensRangeDraft() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    let mouse = calendarMouse
    let day = app.calendar.days[2]
    let a = point(2, minute: 548), b = point(2, minute: 653)
    try await mouse(.leftMouseDown, a)
    try await mouse(.leftMouseUp, a)
    try await settle(0.3)
    #expect(app.calendar.slot == .init(day: day, minute: 540))
    app.calendar.slot = nil
    try await settle(0.4)
    try await mouse(.leftMouseDown, a)
    try await mouse(.leftMouseDragged, point(2, minute: 560))
    try await mouse(.leftMouseDragged, point(2, minute: 600))
    try await mouse(.leftMouseDragged, b)
    let preview = app.calendar.drag.selection
    try await mouse(.leftMouseUp, b)
    try await settle(0.3)
    #expect(preview?.range?.compactSchedule == Schedule(day, Clock("09:00"), to: Clock("11:00")))
    #expect(app.calendar.slot == preview && !app.calendar.drag.isActive)
    let popover = try #require(window.childWindows?.first(where: { $0.isVisible }))
    popover.alphaValue = 0
    defer { popover.orderOut(nil) }
    let field = try #require(fields(popover.contentView).first { $0.owner.placeholder == "What’s the plan?" })
    field.insertText("Design review", replacementRange: field.selectedRange())
    _ = field.owner.onKey(.submit, field.selectedRange())
    try await settle(0.3)
    let saved = try #require(app.library.tasks.first { $0.title == "Design review" })
    #expect(saved.schedule == Schedule(day, Clock("09:00"), to: Clock("11:00")))
    #expect(app.calendar.slot == nil)
    let top = point(2, minute: 543), earlier = point(2, minute: 510)
    try await mouse(.leftMouseDown, top)
    try await mouse(.leftMouseDragged, point(2, minute: 530))
    try await mouse(.leftMouseDragged, earlier)
    try await mouse(.leftMouseUp, earlier)
    #expect(app.library.task(saved.id)?.schedule == Schedule(day, Clock("08:30"), to: Clock("11:00")))
    app.undoToast()
    #expect(app.library.task(saved.id)?.schedule == saved.schedule)
  }

  @Test func allDayRangeCanBeCreatedMovedAndResized() async throws {
    defer { window.orderOut(nil) }
    try await showCalendarForGestures()
    let days = app.calendar.days
    let strip = app.calendar.drag.allDayArea
    let width = strip.width / 7
    func at(_ column: CGFloat) -> CGPoint {
      CGPoint(x: strip.minX + width * column, y: strip.maxY - 18)
    }
    func drag(_ from: CGPoint, _ to: CGPoint) async throws {
      try await calendarMouse(.leftMouseDown, from)
      try await calendarMouse(.leftMouseDragged, CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
      try await calendarMouse(.leftMouseDragged, to)
      try await calendarMouse(.leftMouseUp, to)
      try await settle(0.25)
    }
    try await drag(at(3.5), at(1.5))
    let range = CalendarWork(.allDay(days[1], days[3]), linked: true)
    #expect(app.calendar.slot?.range == range)
    let popover = try #require(window.childWindows?.first(where: { $0.isVisible }))
    popover.alphaValue = 0
    defer { popover.orderOut(nil) }
    let input = try #require(fields(popover.contentView).first { $0.owner.placeholder == "What’s the plan?" })
    input.insertText("Planning retreat", replacementRange: input.selectedRange())
    _ = input.owner.onKey(.submit, input.selectedRange())
    try await settle(0.35)
    let saved = try #require(app.library.tasks.first { $0.title == "Planning retreat" })
    #expect(saved.work == range)
    try await drag(at(2.5), at(3.5))
    #expect(app.library.task(saved.id)?.work == range.shifted(days: 1))
    try await drag(at(5 - 9 / width), at(5.5))
    #expect(app.library.task(saved.id)?.work?.last == days[5])
    try await drag(at(2 + 9 / width), at(1.5))
    #expect(app.library.task(saved.id)?.work == CalendarWork(.allDay(days[1], days[5]), linked: true))
    app.calendar.view = .month
    try await settle(0.3)
    let month = app.calendar.drag.monthArea, cells = app.calendar.days
    func cell(_ index: Int) -> CGPoint {
      CGPoint(x: month.minX + (CGFloat(index % 7) + 0.6) * month.width / 7,
              y: month.minY + (CGFloat(index / 7) + 0.6) * month.height / CGFloat(cells.count / 7))
    }
    try await drag(cell(5), cell(9))
    #expect(app.calendar.slot?.range == CalendarWork(.allDay(cells[5], cells[9]), linked: true))
    app.calendar.slot = nil
  }

  @Test func plansOnTheCalendar() async throws {
    let monday = app.today.startOfWeek(1)
    var event = TaskItem(title: "Studio visit")
    (event.due, event.time, event.endTime) = (monday, Clock("10:00"), Clock("11:30"))
    app.library.add(event)
    event = try #require(app.library.task(event.id))
    app.show(.calendar)
    try await settle(0.3)
    let drag = app.calendar.drag
    #expect(drag.days.count == 7 && drag.hoursArea.height == 24 * 54 && drag.hoursInSight.height > 300)
    #expect(abs(drag.allDayArea.minX - drag.hoursArea.minX) < 1 && abs(drag.allDayArea.width - drag.hoursArea.width) < 1, "Dates line up with their days")
    func current() throws -> TaskItem { try #require(app.library.task(event.id)) }
    func finish() { if let moved = drag.finish() { app.reschedule(moved.before, moved.after) } }

    drag.scrollBy(-2000)
    try await settle(0.2)
    drag.scrollBy(9 * 54)
    try await settle(0.2)
    let scrolled = drag.hoursInSight.minY - drag.hoursArea.minY
    #expect(scrolled == 9 * 54 || scrolled == drag.hoursArea.height - drag.hoursInSight.height, "Dragging can scroll")

    var draft = TaskItem(title: "Draft due Friday")
    draft.due = monday.adding(days: 4)
    app.library.add(draft)
    drag.move(draft, .tray, to: point(1, minute: 12 * 60))
    finish()
    let planned = try #require(app.library.task(draft.id))
    #expect(planned.work?.first == monday.adding(days: 1) && planned.due == draft.due)
    #expect(!app.library.unplanned().contains { $0.id == draft.id })
    app.undoToast()
    #expect(app.library.task(draft.id)?.work == nil && app.library.task(draft.id)?.due == draft.due)

    let block = CalendarLayout.blocks([event], on: monday)[0]
    drag.move(event, .block(block, grab: 20), to: point(0, minute: 620))
    #expect(drag.preview == nil || drag.preview == event)
    drag.move(event, .block(block, grab: 20), to: point(2, minute: 14 * 60 + 25))
    #expect(try current() == event, "Nothing changes before letting go")
    finish()
    #expect(try current().when(monday) == "\(monday.adding(days: 2)!.name(today: monday)), 14:00 to 15:30")
    app.undoToast()
    #expect(try current() == event)

    drag.move(event, .resize(.end), to: point(0, minute: 13 * 60 + 5))
    finish()
    #expect(try current().endTime == Clock("13:00"))

    let top = CGPoint(x: point(4, minute: 0).x, y: drag.allDayArea.midY)
    drag.move(try current(), .task, to: top)
    finish()
    #expect(try current().due == monday.adding(days: 4) && current().time == nil)

    let before = try current()
    drag.move(before, .task, to: point(5, minute: 12 * 60))
    #expect(drag.preview?.time == Clock("12:00"))
    drag.cancel()
    drag.move(before, .task, to: point(5, minute: 12 * 60 + 30))
    finish()
    #expect(try current() == before, "Escape leaves the task where it was")
    drag.move(before, .task, to: CGPoint(x: -50, y: -50))
    finish()
    #expect(try current() == before, "So does letting go outside")

    app.calendar.view = .month
    try await settle(0.3)
    let month = drag.monthArea, rows = drag.days.count / 7
    drag.move(event, .task, to: CGPoint(x: month.minX + month.width / 14, y: month.minY + month.height / CGFloat(rows) * 1.5))
    finish()
    #expect(try current().due == drag.days[7] && current().time == Clock("10:00"), "A month keeps the time")
    #expect(drag.hoursArea.isNull)
  }

  @Test func addsATaskAtAClickedTime() async throws {
    app.show(.calendar)
    try await settle(0.3)
    let day = app.today.startOfWeek(1).adding(days: 3)!
    app.calendar.slot = .init(day: day, minute: 15 * 60 + 30)
    try await settle(0.3)
    app.calendar.move(by: 1)
    try await settle(0.2)
    #expect(app.calendar.slot == nil, "Moving on closes the box")
    let composer = Composer(app.library, .init(schedule: (day, Clock("15:30"))))
    composer.text = "Sketch"
    let task = try #require(composer.submit())
    #expect(task.due == day && task.time == Clock("15:30") && task.title == "Sketch")
    composer.text = "Sketch 17:00"
    #expect(composer.draft.time == Clock("17:00") && composer.draft.due == day, "A typed time wins and keeps the day")
  }

  // MARK: Habits

  @Test func keepsHabits() async throws {
    app.open("garden")
    try await settle()
    app.newHabit()
    try await settle(0.3)
    #expect(app.overlay == .habit && window.firstResponder is LineView, "The name takes the cursor")
    try await type("Water the ferns")
    try await returnKey()
    try await settle(0.3)
    let habit = try #require(app.library.habits.last)
    #expect(habit.name == "Water the ferns" && app.overlay == nil && app.noteID == "garden", "Adding stays on the page")
    app.undoToast()
    #expect(app.library.habit(habit.id) == nil)

    app.openHabit("morning")
    try await settle()
    #expect(app.area == .habits && app.noteID == nil && app.habitID == "morning")
    let morning = try #require(app.library.habit("morning")), yesterday = app.today.adding(days: -1)!
    let before = app.library.checkIn("morning", yesterday)
    app.toggle(morning, on: yesterday)
    #expect(app.library.checkIn("morning", yesterday).isDone != before.isDone && app.library.checkIn("morning", yesterday).note == before.note)
    app.toggle(morning, on: app.today.adding(days: 1)!)
    #expect(app.library.checkIn("morning", app.today.adding(days: 1)!) == CheckIn())

    app.setArchived(true, morning)
    #expect(app.habitID == nil && !app.library.habits(on: app.today).contains { $0.id == "morning" })
    app.undoToast()
    app.deleteHabit(morning)
    app.undoToast()
    #expect(app.library.habit("morning") == morning && app.library.checkIn("morning", yesterday).note == before.note)
    app.showsActivity = true
    try await settle()
    app.selectTask("task-1")
    app.openHabit("walk")
    #expect(!app.showsActivity && app.habitID == "walk")
  }
  @Test func savesAHabitNoteOnceTypingPauses() async throws {
    let day = app.today.adding(days: -2)!
    app.openHabit("draw", on: day)
    try await settle(0.3)
    let editor = try #require(focusable(window.contentView).last, "The note can be typed in")
    window.makeFirstResponder(editor)
    try await settle()
    let old = app.library.checkIn("draw", day).note
    try await type(" and feet")
    #expect(app.library.checkIn("draw", day).note == old, "Lists don't follow every key")
    try await settle(0.7)
    let new = app.library.checkIn("draw", day).note
    #expect(new != old && new.contains("and feet"))
    try await type(" too")
    app.habitDay = app.today
    try await settle(0.2)
    #expect(app.library.checkIn("draw", day).note.contains("and feet too"), "Going to another day saves at once")
    #expect(app.library.checkIn("draw", app.today).note == "The kettle, twice.")
  }
  private func focusable(_ view: NSView?) -> [NSView] {
    guard let view else { return [] }
    if view is NSTextField || view is NSTextView { return view is LineView ? [] : [view] }
    return view.subviews.flatMap { focusable($0) }
  }

  // MARK: Notes

  @Test func updatesListsOnceTypingPauses() async throws {
    app.open("garden")
    try await settle()
    let note = try #require(app.note), before = try #require(app.library.note("garden"))
    note.view.setSelectedRange(NSRange(location: 0, length: 0))
    try await type("Frost ")
    #expect(app.library.note("garden") == before, "Nothing outside the note changes while typing")
    try await settle(0.8)
    let after = try #require(app.library.note("garden"))
    #expect(after.text.hasPrefix("Frost ") && after.updated > before.updated)
    #expect(app.library.recentNotes.first?.id == "garden")

    try await type("again ")
    app.show(.tasks)
    #expect(app.library.note("garden")?.text.hasPrefix("Frost again ") == true, "Leaving saves at once")
    app.open("garden")
    try await settle()
    #expect(app.note === note && note.canUndo, "An open tab keeps its undo steps")
    let updated = app.library.note("garden")?.updated
    app.leaveNote()
    #expect(app.library.note("garden")?.updated == updated, "Reading a note does not change it")
  }

  @Test func shortcutBindingsKeepNativeDefaultsAndRespectOverrides() throws {
    let bindings = MacCommand.allCases.map { $0.key(in: app.preferences) }.filter { !$0.isEmpty }
    #expect(Set(bindings).count == bindings.count)
    for key in bindings { #expect(MacCommand.shortcut(key) != nil, "\(key)") }
    #expect(app.keyLabel(.quickOpen) == "⌘K")
    #expect(app.keyLabel(.previousTab) == "⌃⇧Tab")
    #expect(MacCommand.bold.conflict("Mod+k", in: app.preferences) != nil)
    #expect(MacCommand.bold.conflict("Mod+c", in: app.preferences) != nil)
    #expect(MacCommand.bold.conflict("n", in: app.preferences) != nil)
    app.preferences.shortcuts["quick-open"] = "Mod+p"
    app.preferences.shortcuts["link"] = "Mod+k"
    app.preferences.shortcuts["bold"] = ""
    #expect(app.keyLabel(.link) == "⌘K")
    #expect(app.keyLabel(.quickOpen) == "⌘P")
    #expect(app.shortcut(.bold) == nil)
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .option],
      timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "™", charactersIgnoringModifiers: "2", isARepeat: false, keyCode: 19))
    #expect(MacCommand.binding(for: event) == "Mod+Alt+2")
  }

  @Test func shortcutCommandsUseTheFocusedNote() async throws {
    app.newNote(titled: "Practice")
    try await settle(0.25)
    let note = try #require(app.note)
    app.runNoteCommand(.title)
    #expect(note.view.titleField.currentEditor() != nil)
    app.runNoteCommand(.editor)
    #expect(window.firstResponder === note.view)
    app.runNoteCommand(.h3)
    try await type("Sketch")
    #expect(note.doc.firstChild?.attrs["level"]?.int == 3)
    app.runNoteCommand(.paragraph)
    #expect(note.doc.firstChild?.type.name == "paragraph")
    app.runNoteCommand(.checklist)
    #expect(note.doc.firstChild?.firstChild?.listKind == .task)
    app.openBeside("soup")
    try await settle()
    let pinned = app.library.note("soup")?.isPinned
    app.runNoteCommand(.pin)
    #expect(app.library.note("soup")?.isPinned != pinned)
    app.present(.settings)
    app.runNoteCommand(.pin)
    #expect(app.library.note("soup")?.isPinned != pinned)
    app.dismissOverlay()
    app.settle()
    #expect(app.library.searchBodies("Sketch").contains { $0.id == note.id })
    #expect(!app.library.searchBodies("Practice").contains { $0.id == note.id })
  }

  @Test func shortcutTabOrderAndForwardHistory() {
    app.open("garden")
    app.open("week", followedFrom: "garden")
    app.open("soup", followedFrom: "week")
    app.goBack()
    app.goBack()
    #expect(app.noteID == "garden")
    app.goForward()
    #expect(app.noteID == "week" && app.previousNote?.id == "garden")
    app.goForward()
    #expect(app.noteID == "soup")
    app.goBack()
    app.open("small", followedFrom: "week")
    #expect(app.nextNote == nil)
    app.open("garden", inNewTab: true)
    app.cycleTab(1)
    #expect(app.noteID == "small")
    app.cycleTab(-1)
    #expect(app.noteID == "garden")
    app.present(.quickAdd)
    app.cycleTab(1)
    #expect(app.noteID == "garden")
  }

  @Test func opensAndClosesTabs() async throws {
    app.open("garden")
    app.open("week", inNewTab: true)
    app.open("soup", inNewTab: true)
    try await settle()
    #expect(app.tabs == ["garden", "week", "soup"])
    app.open("small")
    #expect(app.tabs == ["garden", "week", "small"], "Without a new tab the current one is reused")
    app.open("garden")
    #expect(app.tabs.count == 3 && app.noteID == "garden")
    app.closeTab("garden")
    #expect(app.noteID == "week")
    app.trashNote("week")
    #expect(app.noteID == "small" && app.library.note("week")?.isTrashed == true)
    app.undoToast()
    #expect(app.library.note("week")?.isTrashed == false)
    app.closeTab("small")
    #expect(app.note == nil && app.tabs.isEmpty)
    try await settle()
  }

  @Test func dropsNotesNothingWasWrittenIn() async throws {
    let count = app.library.notes.count
    app.show(.notes)
    app.scope = .notebook("work")
    app.newNote()
    try await settle()
    #expect(app.library.notes.last?.notebookIDs == ["work"])
    app.leaveNote()
    #expect(app.library.notes.count == count)
    app.newNote()
    try await settle()
    try await type("Plan")
    try await settle()
    app.leaveNote()
    #expect(app.library.notes.count == count + 1 && app.library.notes.last?.title == "Plan")
  }

  // MARK: Home and search

  @Test func startsFromHome() async throws {
    window.makeFirstResponder(try field("Write a note"))
    try await type("Call the framer tomorrow")
    try await returnKey()
    #expect(app.library.tasks.last?.title == "Call the framer", "A date makes it a task")
    #expect(app.note == nil)
    try await type("Ideas for the shed")
    try await returnKey()
    try await settle()
    #expect(app.note?.title == "Ideas for the shed")
  }

  @Test func searchesEverything() async throws {
    app.present(.search)
    try await settle(0.3)
    try await type("soup")
    try await returnKey()
    try await settle(0.3)
    #expect(app.noteID == "soup" && app.overlay == nil)
    #expect(window.firstResponder === app.note?.view)
    app.present(.search)
    try await settle(0.3)
    try await type("go to ta")
    try await returnKey()
    #expect(app.area == .tasks && app.note == nil)
    app.present(.search)  // Right away, while the last one still fades out.
    try await settle(0.3)
    try await type("new task")
    try await returnKey()
    try await settle(0.3)
    #expect(app.overlay == .quickAdd && window.firstResponder is LineView)
  }

  // MARK: Storage

  private static func folder() -> URL { .temporaryDirectory.appending(path: "stash-tests-\(UUID().uuidString)", directoryHint: .isDirectory) }

  @Test func openNotesFollowASync() async throws {
    let folder = Self.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = AppModel(library: Library())
    try await app.open(folder)
    let storage = try #require(app.storage)
    var ids: [String] = []
    for name in ["Kept", "Changed", "Deleted"] {
      app.newNote(titled: name)
      try #require(app.note).view.insertText("Body of \(name)")
      ids.append(app.noteID!)
      if name != "Deleted" { app.leaveNote() }
    }
    ids.dropLast().forEach { app.open($0, inNewTab: true) }
    #expect(await app.save())
    app.open(ids[0])
    let kept = try #require(app.note)
    let window = try await Self.window(app, NSSize(width: 1100, height: 700), dark: false)
    defer { window.close() }
    try await settle(0.3)
    // What an unsaved letter would be typed over.
    app.open(ids[1])
    try await settle(0.3)
    let old = try #require(app.note)
    old.view.insertText(" x")
    let content = try Node(json: JSONValue(data: Data(#"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"New"}]}]}"#.utf8)))
    app.library.adopt(ids[1]) { ($0.title, $0.content) = ("From afar", content) }
    storage.onSynced()
    let new = try #require(app.note)
    #expect(new !== old && new.title == "From afar" && new.doc == content)
    try await settle(0.9)
    #expect(app.library.note(ids[1])?.text == "New", "The old editor hands nothing over any more")
    #expect(window.firstResponder === new.view, "Typing goes on in the new one")
    new.view.insertText("er")
    #expect(await app.save())
    #expect(app.library.note(ids[1])?.title == "From afar")

    app.open(ids[2])
    app.library.adopt(ids[2]) { $0.isTrashed = true }
    storage.onSynced()
    #expect(!app.tabs.contains(ids[2]) && app.noteID != ids[2] && app.toast?.message.contains("Deleted") == true)
    app.open(ids[0])
    #expect(app.note === kept, "An unchanged note keeps its editor")
  }

  /// Only test-sync.sh starts a server for it.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SYNC_TEST_URL"] != nil))
  func connectsWithTheForm() async throws {
    let folder = Self.folder(), environment = ProcessInfo.processInfo.environment
    defer { try? FileManager.default.removeItem(at: folder) }
    let keyURL = URL(filePath: environment["STASH_SYNC_TEST_DIR"]!).appending(path: "form.key")
    let apiKey = try String(contentsOf: keyURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let app = AppModel(library: Library())
    try await app.open(folder)
    app.showSettings(.sync)
    let window = try await Self.window(app, NSSize(width: 1100, height: 700), dark: false)
    defer { window.close() }
    try await settle(0.5)
    for (index, text) in [environment["STASH_SYNC_TEST_URL"]!, apiKey].enumerated() {
      let field = try #require(window.firstResponder as? NSTextView, "The field \(index) has the cursor")
      field.insertText(text, replacementRange: field.selectedRange())
      try await settle(0.1)
      if index == 0 { field.insertTab(nil) } else { field.insertNewline(nil) }
      try await settle(0.1)
    }
    for _ in 0..<50 where app.storage?.sync.isConnected != true { try await settle(0.05) }
    #expect(app.storage?.sync.isConnected == true)
  }

  @Test func saysHowSyncingGoes() {
    let now = Date()
    var sync = SyncState()
    #expect(sync.summary(now: now) == "Sync is off")
    (sync.isConnected, sync.server) = (true, "https://stash.example.com")
    #expect(sync.summary(now: now) == "Not synced yet" && sync.serverName == "stash.example.com")
    (sync.lastSync, sync.pending) = (now.addingTimeInterval(-300), 1)
    #expect(sync.summary(now: now) == "Synced 5 min ago" && sync.waiting == "1 change to send")
    sync.lastSync = now
    #expect(sync.summary(now: now) == "Synced just now")
    sync.problem = "No"
    #expect(sync.summary(now: now) == "Couldn’t sync")
    sync.needsCredentials = true
    #expect(sync.summary(now: now) == "Couldn’t sync")
    sync.minutes = 5
    #expect(sync.summary(now: now) == "Automatic sync paused")
    sync.isRunning = true
    #expect(sync.summary(now: now) == "Syncing…" && sync.waiting.isEmpty)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsPausedSync() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!), data = Self.folder()
    defer { try? FileManager.default.removeItem(at: data) }
    try await app.open(data)
    let storage = try #require(app.storage)
    app.showSettings(.sync)
    let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 304), styleMask: .borderless, backing: .buffered, defer: false)
    panel.contentView = NSHostingView(rootView: SyncPopover(storage: storage, sync: {}, showSettings: {}))
    panel.contentView?.layoutSubtreeIfNeeded()
    try await settle()
    // Only the view state is connected. Never schedule a sync or read credentials.
    var state = SyncState()
    (state.isConnected, state.server, state.minutes) = (true, "https://stash.example.com", 5)
    (state.needsCredentials, state.pending) = (true, 3)
    state.problem = "Stash couldn’t access the sync API key in Keychain. Click Sync now to allow access or update the key in Sync settings."
    storage.sync = state
    for (mode, appearance, width, height) in [("light", NSAppearance.Name.aqua, 900, 650), ("dark", .darkAqua, 1280, 800)] {
      window.setContentSize(NSSize(width: width, height: height))
      for (name, target) in [("settings", window), ("popover", panel)] {
        target.appearance = NSAppearance(named: appearance)
        try await settle()
        let view = try #require(target.contentView)
        view.layoutSubtreeIfNeeded()
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "sync-\(name)-\(mode).png"))
      }
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsSettings() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!), data = Self.folder()
    defer { try? FileManager.default.removeItem(at: data) }
    let app = AppModel.sample()
    try await app.open(data)
    app.library.load(try Library.sample())
    let storage = try #require(app.storage)
    func draw(_ name: String, dark: Bool = false, _ content: some View, _ size: NSSize, _ sync: SyncState = SyncState()) async throws {
      let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = NSHostingView(rootView: content)
      window.orderFrontRegardless()
      // The screen first asks the library, which isn't connected.
      try await settle(0.3)
      storage.sync = sync
      try await settle(0.3)
      let view = window.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
      window.close()
    }
    var sync = SyncState()
    (sync.isConnected, sync.server, sync.minutes) = (true, "https://stash.example.com", 5)
    (sync.lastSync, sync.pending, sync.warnings) = (Date().addingTimeInterval(-300), 3, ["Garden plans: Both note versions were kept."])
    let day = app.today
    for (id, title, due, time, project) in [
      ("r1", "Send the quote", day.adding(days: -1)!, Clock("15:30"), nil), ("r2", "Return the borrowed drill", day.adding(days: -3)!, nil, nil),
      ("r3", "Close the shutters", day, Clock("23:59"), nil),
    ] as [(String, String, Day, Clock?, String?)] {
      var task = TaskItem(id: id, title: title)
      (task.schedule, task.projectID) = (Schedule(due, time), project)
      app.library.add(task)
    }
    await app.reminders.refresh()
    let popover = SyncPopover(storage: storage, sync: {}, showSettings: {})
    try await draw("sync-popover-off", popover, NSSize(width: 300, height: 170))
    for dark in [false, true] {
      let suffix = dark ? "-dark" : ""
      for page in SettingsPage.allCases where page != .sync {
        app.showSettings(page)
        try await draw("settings-\(page.rawValue)\(suffix)", dark: dark, MainWindow(app: app), NSSize(width: 1240, height: 800))
      }
      try await draw("reminders\(suffix)", dark: dark, ReminderList(app: app) { _ in }, NSSize(width: 400, height: 480))
      let picker = ReminderPicker(task: app.library.task("r3")!) { _ in }.environment(app.reminders)
      try await draw("reminder-picker\(suffix)", dark: dark, picker, NSSize(width: 290, height: 420))
      app.showSettings(.sync)
      try await draw("settings-off\(suffix)", dark: dark, MainWindow(app: app), NSSize(width: 1240, height: 800))
      try await draw("settings-on\(suffix)", dark: dark, MainWindow(app: app), NSSize(width: 1240, height: 800), sync)
      try await draw("sync-popover-on\(suffix)", dark: dark, popover, NSSize(width: 300, height: 330), sync)
    }
    sync.problem = "Could not reach the sync server. Check its URL and connection, then try again."
    try await draw("settings-problem", MainWindow(app: app), NSSize(width: 1240, height: 800), sync)
    app.showSettings(.shortcuts)
    try await draw("settings-shortcuts", MainWindow(app: app), NSSize(width: 760, height: 560))
  }

  @Test func settlingDoesNotRestartAutosave() async throws {
    let folder = Self.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = AppModel(library: Library())
    try await app.open(folder)
    let storage = try #require(app.storage)
    app.newNote(titled: "Before")
    let note = try #require(app.note)
    try #require(await app.save())

    note.title = "After"
    note.view.insertText("Latest draft", replacementRange: NSRange(location: NSNotFound, length: 0))
    // The list updates after 600 ms. The 750 ms deadline still starts at the last key.
    try await Task.sleep(for: .seconds(1))
    let saved = try await storage.file.loadedNote(note.id)
    #expect(saved.record.title == note.title)
    #expect(saved.content == note.doc)
    #expect(await app.save())
  }

  @Test func opensAndSavesStoredNotes() async throws {
    let folder = Self.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    var ids: [String] = []
    func start(_ use: (AppModel) async throws -> Void) async throws {
      let app = AppModel(library: Library())
      // The one before closes once its last background call is done.
      for _ in 0..<100 where app.storage == nil {
        do { try await app.open(folder) } catch { try await Task.sleep(for: .milliseconds(20)) }
      }
      try #require(app.storage != nil)
      try await use(app)
      #expect(await app.save() && app.storage?.problem == nil)
    }
    try await start { app in
      for name in ["First", "Second"] {
        app.newNote(titled: name)
        try #require(app.note).view.insertText("Body of \(name)")
        ids.append(app.noteID!)
      }
      app.newNote()
      let blank = app.noteID!
      app.leaveNote()
      #expect(app.library.note(blank) == nil)
    }
    try await start { app in
      #expect(app.library.notes.count == 2 && app.library.notes.allSatisfy { $0.content == nil })
      // Only the one asked for last opens.
      ids.forEach { app.open($0) }
      try await settle(0.3)
      #expect(app.noteID == ids[1] && app.tabs == [ids[1]])
      app.open(ids[0])
      app.show(.tasks)
      try await settle(0.3)
      #expect(app.noteID == nil && app.area == .tasks)
      app.open(ids[0])
      try await settle(0.3)
      let note = try #require(app.note)
      note.view.selectAll(nil)
      note.view.insertText("Changed")
      #expect(app.library.note(ids[0])?.text == "Body of First")
    }
    try await start { app in
      #expect(app.library.note(ids[0])?.text == "Changed" && app.library.note(ids[1])?.text == "Body of Second")
      #expect(app.library.note(ids[0])?.title == "First")
    }
  }

  // MARK: Settings and reminders

  @Test func followsSettings() async throws {
    let look = Look.current
    defer { look.follow(Preferences()) }
    app.open("garden")
    try await settle()
    let before = try #require(app.note)
    before.view.setSelectedRange(NSRange(location: 0, length: 0))
    try await type("- ")
    #expect(before.view.editor.state.listKind == .bullet)
    #expect(before.isTyping, "The toolbar steps back")
    let doc = before.doc

    app.showSettings(.writing)
    try await settle(0.2)
    (app.preferences.textSize, app.preferences.noteFont, app.preferences.writingWidth) = (.large, .serif, .wide)
    (app.preferences.accent, app.preferences.usesMarkdownShortcuts, app.preferences.checksSpelling) = (.teal, false, false)
    try await settle(0.2)
    let note = try #require(app.note)
    #expect(note !== before && note.doc == doc && note.canUndo && note.view.window === window, "The note keeps its text and undo steps")
    let font = try #require(note.view.typingAttributes[.font] as? NSFont)
    #expect(font.pointSize == 19 && font.fontName.contains("NewYork"), "\(font)")
    #expect(!note.view.isContinuousSpellCheckingEnabled)
    #expect(note.view.insertionPointColor === look.accent)
    #expect(note.view.textContainerInset.width == ((note.view.bounds.width - 820) / 2).rounded(.down) || note.view.bounds.width < 900)

    app.dismissOverlay()
    try await settle()
    #expect(window.firstResponder === note.view, "The cursor goes back to the note")
    note.view.undo(nil)
    #expect(note.doc != doc)
    note.view.setSelectedRange(NSRange(location: 0, length: 0))
    try await type("- ")
    #expect(note.view.string.hasPrefix("- "), "Without shortcuts it is only text")
  }

  @Test func keepsATypewriterLineInTheMiddle() async throws {
    defer { Look.current.follow(Preferences()) }
    app.preferences.isTypewriter = true
    app.open("harbour")
    try await settle(0.2)
    let note = try #require(app.note), clip = note.scroll.contentView
    note.view.setSelectedRange(NSRange(location: (note.view.string as NSString).length, length: 0))
    try await type("The end")
    let line = note.view.convert(try #require(note.view.cursorLine), to: clip)
    #expect(abs(line.midY - clip.bounds.midY) < 2, "\(line) \(clip.bounds)")
  }

  @Test func givesNewThingsWhatIsUsual() async throws {
    app.preferences.noteNotebookID = "personal"
    app.preferences.noteStatus = .active
    app.preferences.newTasks.priority = .medium
    app.preferences.newTasks.length = 90
    app.newNote(titled: "Ideas")
    let note = try #require(app.library.note(app.noteID!))
    #expect(note.notebookIDs == ["personal"] && note.status == .active)
    app.quickComposer.text = "Call 3pm"
    let task = app.quickComposer.draft.task()
    #expect(task.priority == .medium && task.endTime == Clock("16:30"), "Also in a box that was made before")
    let slot = app.composer(.init(schedule: (app.today, Clock("23:00"))))
    #expect(slot.draft.endTime == Clock("00:30") && slot.isUntouched)
    app.preferences.noteNotebookID = "deleted"
    app.show(.home)
    app.newNote(titled: "Loose")
    #expect(app.library.note(app.noteID!)?.notebookIDs == [])

    app.calendar.options.firstWeekday = 0
    #expect(app.preferences.calendar.firstWeekday == 0, "The calendar's own options are the same ones")
    app.preferences.calendar.hourHeight = 72
    #expect(app.calendar.options.hourHeight == 72)
  }

  @Test func findsSettings() async throws {
    app.showSettings(.appearance)
    try await settle(0.4)
    let root = try #require(window.contentView), field = try field("Search settings")
    let center = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
    #expect(root.hitTest(root.superview!.convert(center, from: nil)) === field, "A click gets to the field")
    window.makeFirstResponder(field)
    func pixels() -> Data {
      let image = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
      root.cacheDisplay(in: root.bounds, to: image)
      return image.representation(using: .png, properties: [:])!
    }
    field.insertText("reminder", replacementRange: field.selectedRange())
    try await settle(0.3)
    let found = pixels()
    if let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] { try found.write(to: URL(filePath: folder).appending(path: "settings-search.png")) }
    field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    try await settle(0.3)
    #expect(field.string.isEmpty && app.overlay == .settings && pixels() != found, "Escape first clears the search")
    field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(app.overlay == nil)

    let list = SettingsList(app: app), all = SettingsPage.allCases.flatMap { list.settings($0) }
    #expect(Set(all.map(\.id)).count == all.count, "Results of a search have to differ")
  }

  /// Stands in for macOS.
  private final class FakeNotifier: Notifier {
    var onOpen: ((String) -> Void)?
    var onSnooze: () -> Void = {}
    var current = ReminderCenter.Status.notAsked
    var held: [PendingReminder] = []
    var added = 0
    func status() async -> ReminderCenter.Status { current }
    var refusal: Error?
    func ask() async throws {
      if let refusal { throw refusal }
      current = .allowed
    }
    func pending() async -> [PendingReminder] { held }
    func add(_ reminder: PendingReminder) async throws {
      held.removeAll { $0.id == reminder.id }
      held.append(reminder)
      added += 1
    }
    func remove(_ ids: [String]) { held.removeAll { ids.contains($0.id) } }
  }
  @Test func remindsOfTasks() async throws {
    let notifier = FakeNotifier(), app = AppModel(library: Library(), notifier: notifier)
    let window = try await Self.window(app)
    let now = Date(), soon = now.addingTimeInterval(7200), past = now.addingTimeInterval(-7200)
    func task(_ id: String, _ date: Date) -> TaskItem {
      var task = TaskItem(id: id, title: id)
      let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
      task.schedule = Schedule(Day(date), Clock(hour: parts.hour!, minute: parts.minute!))
      return task
    }
    app.library.add(task("soon", soon))
    app.library.add(task("past", past))
    app.startReminders()
    try await settle(0.2)
    #expect(app.reminders.status == .notAsked && notifier.held.isEmpty, "Nothing is asked or scheduled by itself")
    #expect(app.reminders.recent.map(\.reminder.taskID) == ["past"])
    notifier.refusal = CocoaError(.featureUnsupported)
    await app.reminders.turnOn()
    #expect(app.reminders.problem != nil && app.reminders.status == .notAsked, "A refusal to even ask is shown")
    notifier.refusal = nil
    await app.reminders.turnOn()
    #expect(notifier.held.map(\.taskID) == ["soon"] && app.reminders.problem == nil)

    app.library.updateTask("soon") { $0.reminders = [0, 30] }
    try await settle(0.8)
    #expect(notifier.held.count == 2 && notifier.added == 2, "Changes are taken on after a moment, and only what is new is added")
    await app.reminders.snooze(app.reminders.recent[0].reminder, minutes: 10)
    #expect(app.reminders.snoozed.map(\.taskID) == ["past"] && notifier.held.count == 3)
    app.preferences.reminders.timed = nil
    app.toggle(app.library.task("soon")!)
    try await settle(0.8)
    #expect(notifier.held.isEmpty && app.reminders.recent.isEmpty && app.reminders.snoozed.isEmpty)

    app.present(.quickAdd)
    notifier.onOpen?("past")
    #expect(app.overlay == nil && app.area == .tasks && app.selectedTaskID == "past", "Clicking a notification shows its task")
    window.close()
  }

  // MARK: Speed

  /// Prints how long the main thread is busy with a big library. Set `STASH_SPEED` to run it.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SPEED"] != nil))
  func handlesThousandsOfNotes() async throws {
    let samples = app.library.notes
    for index in 0..<3000 {
      var note = Note(
        title: "Note \(index)", notebookIDs: samples[index % samples.count].notebookIDs,
        content: samples[index % samples.count].content!, updated: Date().addingTimeInterval(-Double(index) * 600))
      note.isPinned = index % 50 == 0
      app.library.add(note)
    }
    try await settle(0.5)
    func time(_ name: String, _ action: () -> Void) async throws {
      let start = ContinuousClock.now
      action()
      window.contentView!.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      print("Speed: \(name) \(ContinuousClock.now - start)")
      try await settle(0.3)
    }
    try await time("notes") { app.show(.notes) }
    try await time("list layout") { app.showsCovers = false }
    try await time("filter") { app.noteFilter.isPinned = true }
    try await time("home") { app.show(.home) }
    for index in 0..<3000 {
      var task = TaskItem(title: "Task \(index)")
      task.due = app.today.adding(days: index % 300 - 150)
      task.time = index % 3 == 0 ? nil : Clock(minutes: index * 45 % 1440)
      task.projectID = app.library.projects[index % 5].id
      app.library.add(task)
    }
    try await settle(0.3)
    try await time("projects") { app.show(.projects) }
    try await time("project with 600 tasks") { app.openProject("shop") }
    try await time("calendar") { app.show(.calendar) }
    try await time("next week") { app.calendar.move(by: 1) }
    try await time("month") { app.calendar.view = .month }
    try await time("back to the week") { app.calendar.view = .week }
    let dragged = app.library.tasks.last!, area = app.calendar.drag.hoursArea
    try await time("drag starts") { app.calendar.drag.move(dragged, .task, to: CGPoint(x: area.midX, y: area.minY + 700)) }
    try await time("drag moves") { app.calendar.drag.move(dragged, .task, to: CGPoint(x: area.midX, y: area.minY + 760)) }
    _ = app.calendar.drag.finish()
    for index in 0..<40 {
      let habit = Habit(name: "Habit \(index)", tint: .teal, start: app.today.adding(days: -1500)!)
      app.library.add(habit)
      for ago in stride(from: 0, to: 1500, by: 2) { app.library.setCheckIn(habit.id, app.today.adding(days: -ago)!) { $0.isDone = true } }
    }
    try await time("40 habits over 4 years") { app.show(.habits) }
    try await time("check a habit") { app.toggle(app.library.habits[0], on: app.today) }
    try await time("activity") { app.showsActivity = true }
    try await time("open note") { app.open("garden") }
    try await time("switch note") { app.open("week") }
    try await time("search panel") { app.present(.search) }
    try await time("search") { _ = app.library.search("squash roast") }
    app.dismissOverlay()
    try await settle(0.3)
    window.makeFirstResponder(app.note!.view)
    try await time("type") { window.firstResponder!.insertText("a") }
    try await time("settle after typing") { app.note!.settle() }
  }

  // MARK: Filters

  @Test func filterMenuKeepsMultipleChoicesAndClearsThem() async throws {
    app.show(.tasks)
    app.newFilter()
    window.alphaValue = 0
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    try await settle(0.3)
    try await type("Important")
    let name = try #require(window.firstResponder as? LineView)
    let rect = window.contentView!.convert(name.bounds, from: name)
    try await click(window, CGPoint(x: rect.midX, y: rect.midY + 88))
    let menu = try #require(window.childWindows?.first(where: { $0.isVisible }))
    menu.alphaValue = 0
    defer { menu.orderOut(nil) }
    let list = try #require(menu.contentView)
    let top: CGFloat = list.isFlipped ? 1 : -1
    func choose(_ row: Int) async throws {
      let offset = CGFloat(21 + row * 32 + (row > 0 ? 9 : 0))
      try await click(menu, CGPoint(x: list.bounds.midX, y: top > 0 ? offset : list.bounds.height - offset))
      #expect(menu.isVisible && app.overlay == .filter)
    }
    try await choose(1)
    try await choose(2)
    try await choose(0)
    try await choose(1)
    try await choose(3)
    menu.performClose(nil)
    try await settle()
    window.makeFirstResponder(name)
    try await returnKey()
    try await settle()
    let saved = try #require(app.filter(app.filterID))
    #expect(saved.priorities == [.high, .low])
  }

  @Test func makesAndUsesAFilter() async throws {
    app.show(.tasks)
    app.newFilter()
    try await settle(0.3)
    #expect(window.firstResponder === (try field("Name, like")), "The name can be typed at once")
    try await returnKey()
    #expect(app.overlay == .filter, "It needs a name")
    try await type("Soon")
    try await returnKey()
    try await settle()
    let made = try #require(app.filter(app.filterID))
    #expect(app.overlay == nil && made.name == "Soon" && app.preferences.filters.map(\.name) == ["Work", "Errands", "Soon"])

    app.editFilter(made.id)
    var changed = try #require(app.editedFilter)
    (changed.projects, changed.tags, changed.priorities, changed.dates) = (["shop"], ["travel"], [.high], [.tomorrow])
    app.save(changed)
    try await settle(0.3)
    #expect(app.filterID == made.id && app.filter(made.id) == changed)
    // What is added there also lands there.
    let line = try field("Add a task to")
    window.makeFirstResponder(line)
    try await type("Book seats")
    try await returnKey()
    let task = try #require(app.library.tasks.first { $0.title == "Book seats" })
    #expect(changed.matches(task, today: app.today) && task.projectID == "shop" && task.tags == ["travel"] && task.priority == .high)
    #expect(app.library.count(changed, today: app.today) == 1)

    app.deleteFilter(made.id)
    #expect(app.filterID == nil && app.taskList == .today && app.preferences.filters.count == 2)
    app.undoToast()
    #expect(app.filterID == made.id && app.preferences.filters.last == changed)
    app.taskList = app.taskList
    #expect(app.filterID == nil, "Any list leaves the filter")
    app.duplicateFilter("work")
    #expect(app.filter(app.filterID)?.name == "Work copy" && app.filter(app.filterID)?.projects == ["shop"])
    app.reveal(task)
    #expect(app.filterID == nil && app.selectedTaskID == task.id)
  }

  @Test func showsAllOfANewFilter() async throws {
    func row(_ view: NSView) -> NSScrollView? {
      if let scroll = view as? NSScrollView, (30...40).contains(scroll.frame.height), scroll.frame.width > 400 { return scroll }
      return view.subviews.lazy.compactMap(row).first
    }
    app.show(.tasks)
    try await settle(0.3)
    let scroll = try #require(row(window.contentView!))
    for _ in 0..<3 {
      app.newFilter()
      try await settle(0.3)
      try await type("A longer name")
      try await returnKey()
      try await settle(0.8)
      // The add button stays outside the scroll view. The new filter must be visible.
      let hidden = scroll.documentView!.frame.width - scroll.contentView.bounds.maxX
      if let folder = ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] {
        let content = try #require(window.contentView)
        let image = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: "filter-scroll.png"))
      }
      #expect(hidden < 2, "\(hidden) hidden")
    }
  }

  /// Set `STASH_SNAPSHOTS` to a folder.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsFilters() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let work = { (app: AppModel) in app.openFilter("work") }
    let form = { (app: AppModel) in app.openFilter("work"); app.editFilter("work") }
    let many = { (app: AppModel) in
      for index in 0..<40 { app.library.add(Project(name: "Project number \(index)", tint: .blue)) }
      app.show(.tasks)
      app.newFilter()
    }
    let long = { (app: AppModel) in
      app.library.updateProject("shop") { $0.name = String(repeating: "Summer campaign ", count: 6) }
      var filter = app.filter("work")!
      filter.projects = ["shop"]
      filter.tags = [String(repeating: "international", count: 5)]
      app.save(filter)
      app.editFilter(filter.id)
    }
    for (name, dark, width, prepare) in [
      ("filter-long", false, 720.0, long), ("filter-long-dark", true, 900, long),
      ("filter", false, 1240.0, work), ("filter-dark", true, 1240, work), ("filter-form", false, 1240, form), ("filter-form-dark", true, 1240, form),
      ("filter-many", false, 1240, many), ("filter-small", true, 720, many), ("narrow-filter", false, 720, { $0.openFilter("work"); $0.selectedTaskID = "task-1" }),
    ] as [(String, Bool, Double, (AppModel) -> Void)] {
      let app = AppModel.sample()
      prepare(app)
      let window = try await Self.window(app, NSSize(width: width, height: 760), dark: dark)
      try await settle(0.5)
      let view = window.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }
  }

  // MARK: Pictures

  /// Draws every screen to PNG files for a visual check. Set `STASH_SNAPSHOTS` to a folder.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsEveryScreen() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    func draw(_ name: String, _ width: Double = 1240, _ height: Double = 860, dark: Bool = false, then: (AppModel, NSWindow) async throws -> Void = { _, _ in }, _ prepare: (AppModel) -> Void) async throws {
      let app = AppModel.sample()
      prepare(app)
      let window = try await Self.window(app, NSSize(width: width, height: height), dark: dark)
      try await settle(0.4)
      try await then(app, window)
      try await settle(0.05)
      let view = window.contentView!
      let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }
    let quick: (AppModel) -> Void = {
      $0.show(.tasks)
      $0.quickComposer.text = "Submit travel form by next Wed p1 #work"
      $0.present(.quickAdd)
    }
    for (suffix, dark) in [("", false), ("-dark", true)] {
      try await draw("home\(suffix)", dark: dark) { _ in }
      try await draw("notes\(suffix)", dark: dark) { $0.show(.notes) }
      try await draw("note\(suffix)", dark: dark) {
        $0.open("garden")
        $0.open("harbour", inNewTab: true)
      }
      try await draw("note-info\(suffix)", dark: dark, then: { app, _ in
        app.findInNote(replacing: true)
        app.note?.finder?.query = "the"
        try await settle(0.3)
      }) {
        $0.open("garden")
        $0.notePane = .info
      }
      try await draw("note-beside\(suffix)", dark: dark, then: { app, window in
        guard let note = app.note else { return }
        note.view.focus()
        note.view.editor.select(note.view.editor.state.doc.firstChild!.nodeSize - 1)
        note.view.insertText(" [[a", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await settle(0.3)
      }) {
        $0.open("harbour")
        $0.openBeside("garden")
      }
      try await draw("note-focus\(suffix)", dark: dark) {
        $0.open("garden")
        $0.isFocusMode = true
      }
      try await draw("notebook-form\(suffix)", dark: dark) {
        $0.show(.notes)
        $0.scope = .notebook("work")
        $0.editNotebook("work")
      }
      try await draw("tasks\(suffix)", dark: dark) {
        $0.show(.tasks)
        $0.selectedTaskID = "task-1"
      }
      try await draw("quick\(suffix)", dark: dark, quick)
      try await draw("search\(suffix)", dark: dark) { $0.present(.search) }
      try await draw("projects\(suffix)", dark: dark) { $0.show(.projects) }
      try await draw("project\(suffix)", dark: dark) {
        $0.openProject("shop")
        $0.showsBoard = true
      }
      try await draw("calendar\(suffix)", dark: dark) { $0.show(.calendar) }
      try await draw("habits\(suffix)", dark: dark) {
        $0.show(.habits)
        $0.showsArchivedHabits = true
        $0.library.add(Habit(name: "Water the ferns", tint: .blue, start: $0.today))
      }
      try await draw("habit\(suffix)", dark: dark) { $0.openHabit("draw") }
      try await draw("habit-form\(suffix)", dark: dark) {
        $0.show(.habits)
        $0.newHabit()
      }
      try await draw("activity\(suffix)", dark: dark) {
        $0.show(.habits)
        $0.showsActivity = true
      }
      try await draw("calendar-day\(suffix)", dark: dark) {
        $0.calendar.view = .day
        $0.show(.calendar)
      }
      try await draw("project-form\(suffix)", dark: dark) { $0.editProject("shelf") }
      try await draw("month\(suffix)", dark: dark) {
        $0.calendar.view = .month
        $0.show(.calendar)
      }
    }
    for (suffix, dark) in [("", false), ("-dark", true)] {
      try await draw("tasks-edit\(suffix)", dark: dark) {
        $0.show(.tasks)
        $0.taskList = .next7
        $0.editTask("task-3")
      }
    }
    for (suffix, dark) in [("", false), ("-dark", true)] {
      let lift: (AppModel, NSWindow) async throws -> Void = { app, _ in
        let drag = try #require(Self.drag), task = app.library.sections(.next7)[1].tasks[0], row = try #require(drag.frames[task.id])
        let start = CGPoint(x: drag.list.minX - 20, y: drag.list.minY + row.midY)
        drag.hold(task, at: start)
        drag.move(to: CGPoint(x: start.x + 14, y: start.y + 122))
      }
      try await draw("tasks-drag\(suffix)", dark: dark, then: lift) {
        $0.show(.tasks)
        $0.taskList = .next7
      }
    }
    for (suffix, dark) in [("", false), ("-dark", true)] {
      func add(_ text: String, details: Bool = false) -> (AppModel, NSWindow) async throws -> Void {
        { _, window in
          let line = try #require(self.fields(window.contentView).first { $0.owner.placeholder.hasPrefix("Add a task") })
          window.makeFirstResponder(line)
          line.insertText(text, replacementRange: line.selectedRange())
          if details { line.doCommand(by: #selector(NSResponder.moveDown(_:))) }
          try await settle(0.3)
        }
      }
      try await draw("tasks-add\(suffix)", dark: dark, then: add("")) { $0.show(.tasks) }
      try await draw("tasks-add-full\(suffix)", dark: dark, then: add("Submit travel form tomorrow 3pm p1 #work", details: true)) { $0.show(.tasks) }
      let schedule = Schedule(Day.today.adding(days: -2), Clock("15:30"), to: Clock("16:15"), repeats: .init(.week, on: [1, 3]))
      let pages = [("calendar", SchedulePicker.Page.calendar), ("time", .time), ("repeat", .repeats)]
        .map { name, page in (name, AnyView(SchedulePicker(schedule, page: page) { _ in })) }
      for (name, page) in pages + [("options", AnyView(CalendarOptions(calendar: CalendarModel())))] {
        let view = NSHostingView(rootView: page)
        view.frame.size = view.fittingSize
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        try await settle(0.3)
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "picker-\(name)\(suffix).png"))
      }
    }
    try await draw("narrow-high", 720, 700) {
      $0.show(.tasks)
      $0.taskList = .high
      $0.selectedTaskID = "task-1"
    }
    try await draw("narrow-edit", 720, 700) {
      $0.show(.tasks)
      $0.selectedTaskID = "task-1"
      $0.editTask("task-1")
    }
    try await draw("home-edit") { $0.editTask("task-1") }
    try await draw("project-list") {
      $0.openProject("beds")
      $0.selectedTaskID = "task-2"
    }
    for layout in [ProjectLayout.table, .timeline] {
      try await draw("projects-\(layout)") {
        $0.projectLayout = layout
        $0.show(.projects)
      }
      try await draw("narrow-projects-\(layout)", 720, 700) {
        $0.projectLayout = layout
        $0.show(.projects)
      }
    }
    try await draw("narrow-habits", 720, 700) { $0.show(.habits) }
    try await draw("narrow-habit", 720, 1100) { $0.openHabit("walk") }
    try await draw("narrow-activity", 720, 700) {
      $0.show(.habits)
      $0.showsActivity = true
    }
    try await draw("narrow-board", 720, 700) {
      $0.openProject("shop")
      $0.showsBoard = true
    }
    try await draw("calendar-task") {
      $0.show(.calendar)
      $0.selectedTaskID = "task-9"
    }
    try await draw("narrow-projects", 720, 700) { $0.show(.projects) }
    try await draw("narrow-project", 720, 700) { $0.openProject("shop") }
    try await draw("narrow-calendar", 720, 700) { $0.show(.calendar) }
    try await draw("list") {
      $0.show(.notes)
      $0.showsCovers = false
      $0.scope = .notebook("personal")
    }
    try await draw("next") {
      $0.show(.tasks)
      $0.taskList = .next7
    }
    try await draw("narrow-home", 720, 700) { _ in }
    try await draw("narrow-notes", 720, 700) { $0.show(.notes) }
    try await draw("narrow-note", 720, 700) { $0.open("garden") }
    try await draw("narrow-tasks", 720, 700) { $0.show(.tasks) }
  }

  /// Draws what a new library looks like, and the message shown when saving fails.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsAnEmptyLibrary() async throws {
    let output = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!), folder = Self.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = AppModel(library: Library())
    try await app.open(folder)
    let window = try await Self.window(app, NSSize(width: 1240, height: 860))
    func draw(_ name: String) async throws {
      try await settle(0.4)
      let view = window.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: output.appending(path: "empty-\(name).png"))
    }
    for area in Area.allCases {
      app.show(area)
      try await draw(area.rawValue)
    }
    app.showsActivity = true
    try await draw("activity")
    app.present(.search)
    try await draw("search")
    app.dismissOverlay()
    app.show(.tasks)
    app.library.add(TaskItem(title: String(repeating: "Too long ", count: 60)))
    #expect(await !app.save())
    try await draw("problem")
  }
}
