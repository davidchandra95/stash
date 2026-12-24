import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor
@testable import StashModel

/// Icons, and the details of a task.
@MainActor
struct LookTests {
  @Test func interfaceFontIsIndependentOfWritingFonts() {
    let weights: [NSFont.Weight] = [.regular, .medium, .semibold, .bold, .heavy]
    let faces = weights.map { NSFont.interface(size: 15, weight: $0) }
    #expect(faces.allSatisfy { $0.familyName == "Inter" && $0.pointSize == 15 })
    #expect(Set(faces.map(\.fontName)).count == weights.count)
    #expect(Theme.font(size: 15, weight: .regular).familyName != "Inter")
    #expect(Theme.font(size: 15, weight: .regular, code: true).isFixedPitch)
  }

  @Test func menuEmphasisKeepsRowsAligned() {
    #expect(DropdownList.rowFont(selected: false) == .interface(size: 14, weight: .medium))
    #expect(DropdownList.rowFont(selected: true) == .interface(size: 14, weight: .bold))
    #expect(InterfaceType.supporting == .interface(size: 13))
    for selected in [false, true] {
      let row = NSHostingView(rootView: MenuRowLabel {
        Text("Garden")
        Spacer(minLength: 0)
        Text("Personal").font(InterfaceType.supporting)
        if selected { MenuCheckmark() }
      }.font(DropdownList.rowFont(selected: selected)))
      #expect(row.fittingSize.height == DropdownList.rowHeight)
    }
    for value in [nil, "Garden"] {
      let field = NSHostingView(rootView: CreationValue(value))
      #expect(field.fittingSize.height == 38)
    }
  }

  @Test func menuAndFilterSpacing() {
    let row = NSHostingView(rootView: MenuRowLabel {
      Icon("clock", size: IconSize.compact)
      Color.clear.frame(width: 60, height: 16)
      MenuCheckmark()
    })
    // Two 9 pt margins, two 16 pt icons and two 8 pt gaps around a 60 pt label.
    #expect(row.fittingSize == NSSize(width: 126, height: 32))
    let check = NSHostingView(rootView: MenuCheckmark())
    #expect(check.fittingSize == NSSize(width: 16, height: 16))
    let pill = NSHostingView(rootView: PillLabel("Pinned", "pin"))
    let title = NSHostingView(rootView: Text("Pinned"))
    #expect(pill.fittingSize.width - title.fittingSize.width == 21)
  }

  @Test func compactPickersAndNoteLinksUseConsistentSizes() throws {
    let search = NSHostingView(rootView: PickerSearchField(text: .constant("a"), placeholder: "Find") { _, _ in false })
    #expect(search.fittingSize.height == 34)
    let tags = NSHostingView(rootView: TagPicker(library: Library(), tags: ["garden", "work"]) { _, _ in })
    let zones = NSHostingView(rootView: CalendarZoneList(selected: nil) { _ in })
    // Both lists have 5 pt above, between and below the field and choices.
    #expect(tags.fittingSize.height == 113)
    #expect(zones.fittingSize.height == 305)
    let app = AppModel.sample()
    let note = try #require(app.library.note("garden"))
    let link = NSHostingView(rootView: LinkedNoteRow(app: app, note: note) {}.frame(width: 225))
    #expect(link.fittingSize.height == 36)
  }

  @Test func drawsEveryIcon() throws {
    #expect(Icons.shapes.count > 90)
    for name in Icons.shapes.keys {
      let image = try #require(Icons.image(name), "\(name)")
      let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
      image.draw(in: NSRect(x: 0, y: 0, width: 36, height: 36))
      NSGraphicsContext.restoreGraphicsState()
      let isDrawn = (0..<36 * 36).contains { (bitmap.colorAt(x: $0 % 36, y: $0 / 36)?.alphaComponent ?? 0) > 0.5 }
      #expect(isDrawn, "\(name) is empty")
    }
  }

  /// The sample with a task that two notes link to.
  static func mentioned() throws -> AppModel {
    let app = AppModel.sample()
    let paragraph = { (id: String) in
      try Node(json: JSONValue(data: Data("""
        {"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Three things matter this week. "},\
        {"type":"taskReference","attrs":{"taskId":"\(id)","fallbackTitle":"Send the project outline"}}]}]}
        """.utf8)))
    }
    for id in ["week", "snip"] {
      let content = try paragraph("task-1")
      app.library.updateNote(id) { $0.content = content }
    }
    let other = try paragraph("task-2")
    app.library.updateNote("soup") { $0.content = other }
    app.trashNote("snip")
    return app
  }
  @Test func findsNotesWithATask() async throws {
    let app = try Self.mentioned()
    #expect(try await app.notesMentioning(app.library.task("task-1")!) == ["week"], "Not in the Trash, and not one that only has the name")
    #expect(try await app.notesMentioning(app.library.task("task-3")!).isEmpty)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsTheTaskPanel() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    for (suffix, dark) in [("", false), ("-dark", true)] {
      for (name, id) in [("panel-full", "task-1"), ("panel-empty", "task-3"), ("panel-done", "task-1")] {
        let app = try Self.mentioned()
        app.show(.tasks)
        if name == "panel-done" { app.library.updateTask(id) { $0.stage = .done } }
        let view = NSHostingView(rootView: TaskPanel(app: app, task: app.library.task(id)!).foregroundStyle(Color.ink).background(Color.paper).environment(app.reminders))
        view.frame.size = NSSize(width: name == "panel-done" ? 320 : TaskPanel.width, height: 860)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        try await Task.sleep(for: .seconds(0.4))
        let image = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        image.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name)\(suffix).png"))
      }
    }
  }

  @Test func distinguishesDirectFocusFromTabAndBacktab() async throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 100), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    var focus = [FieldFocus.none, .none]
    let lines = (0...1).map { index in
      let line = LineView(size: 15, weight: .regular)
      line.owner = InputField(text: .constant(""), placeholder: "Name", onFocus: { focus[index] = $0 })
      let scroll = LineScroll(line)
      scroll.frame = NSRect(x: 0, y: index * 40, width: 300, height: 36)
      window.contentView?.addSubview(scroll)
      return line
    }
    lines[0].nextKeyView = lines[1]
    window.makeFirstResponder(lines[0])
    try await Task.sleep(for: .milliseconds(30))
    #expect(focus == [.direct, .none])
    lines[0].doCommand(by: #selector(NSResponder.insertTab(_:)))
    try await Task.sleep(for: .milliseconds(30))
    #expect(focus == [.none, .keyboard])
    lines[1].doCommand(by: #selector(NSResponder.insertBacktab(_:)))
    try await Task.sleep(for: .milliseconds(30))
    #expect(focus == [.keyboard, .none])
  }

  /// The outlines of the fields being typed in, for screens of either density.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsFocusedFields() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    func fields(_ view: NSView) -> [LineView] { (view as? LineView).map { [$0] } ?? view.subviews.flatMap(fields) }
    for (suffix, dark) in [("", false), ("-dark", true)] {
      for (name, area, placeholder) in [("focus-ask", Area.home, "Write a note"), ("focus-today", .home, "Add something"), ("focus-tasks", .tasks, "Add a task")] {
        let app = AppModel.sample()
        app.show(area)
        let view = NSHostingView(rootView: MainWindow(app: app))
        view.sizingOptions = []
        view.frame.size = NSSize(width: 1240, height: 480)
        let window = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        try await Task.sleep(for: .seconds(0.4))
        window.makeFirstResponder(try #require(fields(view).first { $0.owner.placeholder.hasPrefix(placeholder) }))
        try await Task.sleep(for: .seconds(0.4))
        for scale in [1, 2] {
          let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * scale, pixelsHigh: Int(view.bounds.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
          image.size = view.bounds.size
          view.cacheDisplay(in: view.bounds, to: image)
          try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name)\(suffix)-\(scale)x.png"))
        }
      }
    }
  }
}
