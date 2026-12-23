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

  @ObservationIgnored private var held: (task: TaskItem, start: CGPoint)?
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
        if let (task, target) = self.finish() { drop(task, target) }
      }
      return event
    }
  }
  func hold(_ task: TaskItem, at point: CGPoint) { held = (task, point) }

  func move(to point: CGPoint) {
    guard let held else { return }
    if task == nil {
      guard hypot(point.x - held.start.x, point.y - held.start.y) > 3, let row = frames[held.task.id] else { return }
      grab = CGPoint(x: held.start.x - list.minX, y: held.start.y - list.minY - row.minY)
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
    let target = nearest()
    if target != self.target { self.target = target }
  }
  /// The gap between two tasks that is closest to the pointer.
  private func nearest() -> Target? {
    guard let task else { return nil }
    let y = pointer.y - list.minY
    var best: (target: Target, distance: CGFloat)?
    for section in sections {
      let isOwn = section.tasks.contains { $0.id == task.id }
      // Nothing becomes overdue by dragging it there.
      guard section.order != .fixed, isOwn || section.order != .onDay(nil) else { continue }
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

  /// Ends the drag. Returns where the task goes if that is somewhere else.
  func finish() -> (task: TaskItem, target: Target)? {
    defer { cancel() }
    guard let task, let target else { return nil }
    if target.section.tasks.firstIndex(where: { $0.id == task.id }) == target.index { return nil }
    return (task, target)
  }
  func cancel() {
    if let mouse { NSEvent.removeMonitor(mouse) }
    scrolling?.cancel()
    (mouse, scrolling, escape, held) = (nil, nil, nil, nil)
    if task != nil { (task, target) = (nil, nil) }
  }
}

extension AppModel {
  /// Puts a task at a place among the section's other tasks.
  func place(_ task: TaskItem, in section: TaskSection, at index: Int) {
    var ids = section.tasks.map(\.id).filter { $0 != task.id }
    let index = max(0, min(ids.count, index))
    switch section.order {
    case .fixed: return
    case .byHand: library.place(task.id, after: index > 0 ? ids[index - 1] : nil, before: index < ids.count ? ids[index] : nil)
    case .onDay(let day):
      ids.insert(task.id, at: index)
      library.arrange(ids, on: day)
      if let day, day != task.due { say("“\(task.title)”: \(day.name(today: today))") { [library] in library.restore(task) } }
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
      .onDisappear { drag.cancel() }
  }
  /// Around the tasks themselves.
  func taskRows(_ drag: TaskDrag, _ sections: [TaskSection]) -> some View {
    coordinateSpace(.named(TaskDrag.rows))
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.list = $0 }
      .onChange(of: sections, initial: true) { drag.sections = sections }
  }
}

private struct DropLine: View {
  let drag: TaskDrag
  var body: some View {
    if let target = drag.target {
      HStack(spacing: 0) {
        Circle().strokeBorder(Color.accent, lineWidth: 2).frame(width: 8, height: 8)
        Rectangle().fill(Color.accent).frame(height: 2)
      }
      .frame(width: drag.list.width + 8)
      .offset(x: drag.list.minX - drag.viewport.minX - 8, y: drag.list.minY - drag.viewport.minY + target.y - 4)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }
}

/// The task under the pointer while it is dragged.
private struct FloatingTask: View {
  let drag: TaskDrag
  var body: some View {
    if let task = drag.task {
      HStack(spacing: 4) {
        Checkbox(isDone: false, priority: task.priority)
        Text(task.title).font(.system(size: 15, weight: .medium)).lineLimit(1)
        Spacer(minLength: 8)
      }
      // Short enough to leave the line in sight.
      .frame(width: min(400, drag.list.width * 0.8), height: 46)
      .background(Color.card, in: .rect(cornerRadius: 12))
      .shadow(color: .black.opacity(0.2), radius: 12, y: 5)
      .offset(
        x: drag.pointer.x - drag.grab.x - drag.viewport.minX - 8,
        y: drag.pointer.y - drag.grab.y - drag.viewport.minY + 1
      )
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }
}
