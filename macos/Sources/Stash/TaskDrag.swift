import AppKit
import StashModel
import SwiftUI

/// A task being moved up or down its list. Only the line, the floating copy and the task itself read it.
///
/// It follows the mouse on its own once started, because the row it started from can scroll out of the list.
@MainActor @Observable
final class TaskDrag {
  nonisolated static let rows = "task-rows"
  struct Target: Equatable {
    let section: TaskSection
    /// The place among the section's other tasks.
    let index: Int
    /// Where the line goes, from the top of the rows.
    let y: CGFloat
  }

  private(set) var task: TaskItem?
  private(set) weak var app: AppModel?
  private var calendar: CalendarDrag? { app?.splitCalendar.drag }
  private(set) var incoming: TaskItem?
  private(set) var overUnschedule = false
  @ObservationIgnored var unscheduleArea = CGRect.null
  @ObservationIgnored var board = BoardLayout()
  @ObservationIgnored private weak var boardScroll: NSScrollView?
  private(set) var boardDrop: BoardLayout.Drop?
  private(set) var overCalendar = false

  func connect(_ app: AppModel?) {
    if calendar?.list === self { calendar?.list = nil }
    cancel()
    clearPreview()
    self.app = app
    calendar?.list = self
  }

  func attach(_ scroll: NSScrollView?, board: Bool) {
    boardScroll = board ? scroll : nil
    scrollView = board ? scroll?.superview?.enclosingScrollView : scroll
  }

  var canUnschedule: Bool {
    guard let calendar, let task = calendar.task, !calendar.isResizing, !calendar.fromList else { return false }
    return task.calendarWork != nil
  }
  private(set) var target: Target?
  private(set) var pointer = CGPoint.zero
  @ObservationIgnored private(set) var grab = CGPoint.zero

  /// The one on screen, for tests.
  private(set) static weak var latest: TaskDrag?

  @ObservationIgnored var sections: [TaskSection] = [] { didSet { Self.latest = self } }
  // Where things are, set by the views. The rows are measured from the top of the first one.
  @ObservationIgnored var frames: [String: CGRect] = [:]
  var list = CGRect.zero { didSet { if list != oldValue, task != nil { update() } } }
  @ObservationIgnored var viewport = CGRect.zero
  @ObservationIgnored private(set) weak var scrollView: NSScrollView?

  @ObservationIgnored private var held: (task: TaskItem, start: CGPoint, card: CGRect?)?
  var card: CGRect? { held?.card }
  @ObservationIgnored private var mouse: Any?
  @ObservationIgnored private var escape: EscapeKey?
  @ObservationIgnored private var scrolling: Task<Void, Never>?

  /// The button went down on a task's handle.
  func press(_ task: TaskItem, _ handle: NSView, _ event: NSEvent, drop: @escaping (TaskItem, Target) -> Void) {
    cancel()
    scrollView = handle.enclosingScrollView
    guard let view = event.window?.contentView else { return }
    func point(_ event: NSEvent) -> CGPoint {
      let point = view.convert(event.locationInWindow, from: nil)
      return view.isFlipped ? point : CGPoint(x: point.x, y: view.bounds.height - point.y)
    }
    hold(task, at: point(event))
    mouse = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
      MainActor.assumeIsolated {
        guard let self else { return }
        if event.type == .leftMouseDragged { return self.move(to: point(event)) }
        if self.task != nil { self.move(to: point(event)) }
        if let app = self.app, self.overCalendar {
          self.calendar?.commit(in: app)
          self.cancel()
        } else if let (task, target) = self.finish() { drop(task, target) }
      }
      return event
    }
  }
  func hold(_ task: TaskItem, at point: CGPoint, card: CGRect? = nil) { held = (task, point, card) }

  func showBoard(_ tasks: [TaskItem]) {
    Self.latest = self
    board.order = Dictionary(grouping: tasks, by: { $0.stage.column }).mapValues { $0.map(\.id) }
  }
  func finishCard(in app: AppModel) {
    defer { cancel() }
    guard let task, card != nil else { return }
    if overCalendar {
      calendar?.commit(in: app)
    } else if let boardDrop {
      app.placeCard(task, in: boardDrop.column, at: boardDrop.index)
    }
  }

  func move(to point: CGPoint) {
    guard let held else { return }
    if task == nil {
      guard hypot(point.x - held.start.x, point.y - held.start.y) > 3 else { return }
      if let card {
        grab = CGPoint(x: held.start.x - card.minX, y: held.start.y - card.minY)
      } else {
        guard let row = frames[held.task.id] else { return }
        grab = CGPoint(x: held.start.x - list.minX, y: held.start.y - list.minY - row.minY)
      }
      NSCursor.closedHand.push()
      task = held.task
      escape = EscapeKey { [weak self] in self?.cancel() }
      scrolling = Task { [weak self] in
        while !Task.isCancelled {
          self?.scrollNearEdge()
          try? await Task.sleep(for: .milliseconds(16))
        }
      }
    }
    pointer = point
    update()
  }
  private func update() {
    guard let task else { return }
    let over = calendar?.previewFromList(task, at: pointer) == true
    if overCalendar != over { overCalendar = over }
    if card != nil {
      let drop = !over && viewport.contains(pointer) ? board.drop(at: pointer, excluding: task.id) : nil
      if boardDrop != drop { boardDrop = drop }
      return
    }
    let inside = calendar == nil || viewport.contains(pointer)
    let canReorder = sections.contains { $0.order != .fixed && $0.tasks.contains { $0.id == task.id } }
    let target = inside && canReorder ? nearest(to: pointer, task: task) : nil
    if target != self.target { self.target = target }
  }
  /// The gap between two tasks that is closest to the pointer.
  private func nearest(to point: CGPoint, task: TaskItem, external: Bool = false) -> Target? {
    let y = point.y - list.minY
    var best: (target: Target, distance: CGFloat)?
    for section in sections {
      let isOwn = section.tasks.contains { $0.id == task.id }
      // Nothing becomes overdue by dragging it there.
      guard section.order != .fixed, (!external && isOwn) || section.order != .onDay(nil) else { continue }
      var index = 0
      func check(_ gap: CGFloat) {
        let distance = abs(gap - y)
        if distance < best?.distance ?? .infinity { best = (Target(section: section, index: index, y: gap), distance) }
      }
      for other in section.tasks {
        // Tasks out of sight have no frame, but they do count.
        if let frame = frames[other.id] { check(frame.minY) }
        if other.id != task.id { index += 1 }
        if let frame = frames[other.id] { check(frame.maxY) }
      }
    }
    return best?.target
  }
  private func scrollNearEdge() {
    guard !overCalendar else { return }
    if card != nil && !viewport.contains(pointer) { return }
    scroll(at: pointer)
    if card != nil {
      scrollBoard(at: pointer)
      update()
    }
  }
  private func scroll(at pointer: CGPoint) {
    let edge: CGFloat = 44
    let above = viewport.minY + edge - pointer.y, below = pointer.y - viewport.maxY + edge
    let step = above > 0 ? -above : below > 0 ? below : 0
    guard step != 0, let scrollView else { return }
    let clip = scrollView.contentView
    var bounds = clip.bounds
    bounds.origin.y += max(-14, min(14, step / 3))
    clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
    scrollView.reflectScrolledClipView(clip)
  }

  /// Unlike a local reorder, the source row can live in any project or date.
  func preview(_ task: TaskItem, at point: CGPoint) {
    guard let app, viewport.contains(point) else { clearPreview(); return }
    if incoming != task { incoming = task }
    let over = canUnschedule && unscheduleArea.contains(point)
    if overUnschedule != over { overUnschedule = over }
    let isBoard = app.area == .projects && app.showsBoard
    let drop = isBoard && !overUnschedule ? board.drop(at: point, excluding: task.id) : nil
    if drop != boardDrop { boardDrop = drop }
    let gap = !isBoard && !overUnschedule && (app.area == .projects || app.filterID == nil && app.taskList != .high) ? nearest(to: point, task: task, external: true) : nil
    if target != gap { target = gap }
  }
  func clearPreview() {
    guard incoming != nil else { return }
    (incoming, target, overUnschedule, boardDrop) = (nil, nil, false, nil)
  }
  func scrollDuringCalendarDrag(at point: CGPoint) {
    guard let incoming, !overUnschedule else { return }
    scroll(at: point)
    scrollBoard(at: point)
    preview(incoming, at: point)
  }
  private func scrollBoard(at point: CGPoint) {
    if let boardScroll, board.viewport.contains(point) {
      let left = board.viewport.minX + 32 - point.x, right = point.x - board.viewport.maxX + 32
      if left > 0 || right > 0 {
        let clip = boardScroll.contentView
        let delta = max(-12, min(12, left > 0 ? -left / 2 : right / 2))
        let bounds = clip.bounds.offsetBy(dx: delta, dy: 0)
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        boardScroll.reflectScrolledClipView(clip)
      }
    }
  }
  func receive(_ task: TaskItem, at point: CGPoint) {
    guard let app, viewport.contains(point) else { return }
    preview(task, at: point)
    if overUnschedule {
      var next = task
      next.unschedule(in: app.splitCalendar.clock)
      app.reschedule(task, next)
    } else if app.area == .projects && app.showsBoard {
      if let boardDrop { app.placeCard(task, in: boardDrop.column, at: boardDrop.index) }
    } else {
      app.dropOnList(task, at: target)
    }
    clearPreview()
  }

  /// Ends the drag. Returns where the task goes if that is somewhere else.
  func finish() -> (task: TaskItem, target: Target)? {
    defer { cancel() }
    guard let task, let target else { return nil }
    if target.section.tasks.firstIndex(where: { $0.id == task.id }) == target.index { return nil }
    return (task, target)
  }
  func cancel() {
    if calendar?.fromList == true { _ = calendar?.finish() }
    overCalendar = false
    if let mouse { NSEvent.removeMonitor(mouse) }
    scrolling?.cancel()
    (mouse, scrolling, escape, held) = (nil, nil, nil, nil)
    if task != nil {
      NSCursor.pop()
      (task, target, boardDrop) = (nil, nil, nil)
    }
  }
}

extension AppModel {
  /// Puts a task at a place among the section's other tasks.
  func place(_ task: TaskItem, in section: TaskSection, at index: Int, fromCalendar: Bool = false) {
    var ids = section.tasks.map(\.id).filter { $0 != task.id }
    let index = max(0, min(ids.count, index))
    switch section.order {
    case .fixed: return
    case .byHand: library.place(task.id, after: index > 0 ? ids[index - 1] : nil, before: index < ids.count ? ids[index] : nil)
    case .onDay(let day):
      ids.insert(task.id, at: index)
      library.arrange(ids, on: day, in: calendar.clock)
      if let day, fromCalendar || day != calendar.clock.due(of: task) {
        say("“\(task.title)”: \(day.name(today: calendar.today))") { [library] in
          library.restoreSchedule(task, previousRows: section.tasks)
        }
      }
    }
  }
  /// The same without the mouse.
  func place(_ task: TaskItem, by step: Int, in sections: [TaskSection]) {
    for section in sections {
      if let index = section.tasks.firstIndex(where: { $0.id == task.id }) { place(task, in: section, at: index + step) }
    }
  }
}

/// The handle left of a task.
struct TaskGrip: NSViewRepresentable {
  let press: (NSView, NSEvent) -> Void
  final class Handle: NSView {
    var press: (NSView, NSEvent) -> Void = { _, _ in }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { press(self, event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  }
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ view: Handle, context: Context) { view.press = press }
}

extension View {
  /// Around the scroll view of a list of tasks.
  func dragsTasks(_ drag: TaskDrag) -> some View {
    onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.viewport = $0 }
      .overlay(alignment: .topLeading) { DropLine(drag: drag) }
      .overlay(alignment: .topLeading) { FloatingTask(drag: drag) }
      .overlay(alignment: .top) { UnscheduleTarget(drag: drag) }
      .onDisappear { drag.cancel() }
  }
  /// Around the tasks themselves.
  func taskRows(_ drag: TaskDrag, _ sections: [TaskSection]) -> some View {
    coordinateSpace(.named(TaskDrag.rows))
      .background(TaskListAnchor(drag: drag, board: false))
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.list = $0 }
      .onChange(of: sections, initial: true) { drag.sections = sections }
  }
}

struct TaskInsertionLine: View {
  var body: some View {
    HStack(spacing: 0) {
      Circle().strokeBorder(Color.accent, lineWidth: 2).frame(width: 8, height: 8)
      Rectangle().fill(Color.accent).frame(height: 2)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private struct DropLine: View {
  let drag: TaskDrag
  var body: some View {
    if let target = drag.target {
      TaskInsertionLine()
        .frame(width: drag.list.width + 8)
        .offset(x: drag.list.minX - drag.viewport.minX - 8, y: drag.list.minY - drag.viewport.minY + target.y - 4)
    }
  }
}

/// The task under the pointer while it is dragged.
private struct FloatingTask: View {
  let drag: TaskDrag
  /// Leave the insertion line visible even over the top half of a tall card.
  private var top: CGFloat {
    guard drag.card != nil else { return drag.pointer.y - drag.grab.y + 1 }
    if let drop = drag.boardDrop, let column = drag.board.columns[drop.column] {
      return min(drag.pointer.y, column.minY + drop.y) - 56
    }
    return drag.pointer.y - 56
  }
  var body: some View {
    if let task = drag.task, !drag.overCalendar {
      HStack(spacing: 4) {
        TaskCheck(task: task)
        Text(task.title).font(.interface(size: 15, weight: .medium)).lineLimit(1)
        Spacer(minLength: 8)
      }
      // Short enough to leave the line in sight.
      .frame(width: drag.card?.width ?? min(400, drag.list.width * 0.8), height: 46)
      .background(Color.card, in: .rect(cornerRadius: 12))
      .shadow(color: .black.opacity(0.2), radius: 12, y: 5)
      .offset(
        x: drag.pointer.x - drag.grab.x - drag.viewport.minX - (drag.card == nil ? 8 : 0),
        y: top - drag.viewport.minY
      )
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }
}

/// The handle may never have been pressed when a calendar block first reaches the list.
struct TaskListAnchor: NSViewRepresentable {
  let drag: TaskDrag
  let board: Bool
  final class Anchor: NSView {
    weak var drag: TaskDrag?
    var board = false
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil { drag?.attach(enclosingScrollView, board: board) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  func makeNSView(context: Context) -> Anchor {
    let view = Anchor()
    view.drag = drag
    view.board = board
    return view
  }
  func updateNSView(_ view: Anchor, context: Context) {}
}

private struct UnscheduleTarget: View {
  let drag: TaskDrag
  var body: some View {
    if drag.canUnschedule {
      let active = drag.overUnschedule
      Label("Drop here to unschedule", icon: "calendar-days")
        .font(.interface(size: 14, weight: .semibold))
        .foregroundStyle(active ? Color.accent : .secondaryInk)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Color.raised, in: .rect(cornerRadius: 10))
        .overlay {
          RoundedRectangle(cornerRadius: 10)
            .fill(Color.accent.opacity(active ? 0.10 : 0))
            .strokeBorder(active ? Color.accent : .secondaryInk, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .shadow(color: .black.opacity(0.10), radius: 7, y: 2)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.unscheduleArea = $0 }
        .onDisappear { drag.unscheduleArea = .null }
        .padding(12).allowsHitTesting(false)
    }
  }
}

extension AppModel {
  func placeCard(_ item: TaskItem, in column: TaskStage, at index: Int) {
    guard area == .projects, showsBoard, let projectID, let task = library.task(item.id),
      let undo = library.moveCard(item.id, to: column, in: projectID, at: index) else { return }
    if column == .done, task.isOpen, let next = library.task(item.id), next.isOpen,
      let day = calendar.clock.due(of: next) {
      say("“\(task.title)” done. Next: \(day.name(today: calendar.today))", undo: undo)
    } else {
      let action = task.projectID == projectID && task.stage.column == column ? "Reordered" : column.label
      say("“\(task.title)”: \(action)", undo: undo)
    }
  }

  /// Accept a task from the calendar, preserving its schedule on project moves.
  func dropOnList(_ item: TaskItem, at target: TaskDrag.Target?) {
    guard showsCalendarSplit, let task = library.task(item.id), !task.isCancelled else { return }
    if area == .projects || (taskList == .inbox && filterID == nil) {
      let destination = area == .projects ? projectID : nil
      let name = library.project(destination)?.name ?? "Inbox"
      if area == .projects && showsBoard { return }
      library.updateTask(task.id) { $0.projectID = destination; $0.notebookID = nil }
      if let target, target.section.order == .byHand, !task.isDone {
        place(task, in: target.section, at: target.index)
      }
      guard library.task(task.id) != task else { return }
      let label = task.projectID == destination ? "Moved" : name
      say("“\(task.title)”: \(label)") { [library] in
        library.restore(task)
      }
      return
    }
    guard !task.isDone, filterID == nil else { return }
    if taskList == .high {
      change(task.id, { _ in "“\(task.title)”: High priority" }) { $0.priority = .high }
      return
    }
    guard taskList == .today || taskList == .next7 else { return }
    if let target, case .onDay(.some) = target.section.order {
      place(task, in: target.section, at: target.index, fromCalendar: true)
      return
    }
    let day = calendar.today
    library.updateTask(task.id) { $0.moveDue(to: day, in: calendar.clock) }
    if library.task(task.id) != task {
      say("“\(task.title)”: \(day.name(today: calendar.today))") { [library] in library.restoreSchedule(task) }
    }
  }
}
