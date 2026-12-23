import AppKit
import StashModel
import SwiftUI

/// What the calendar shows, and the task being dragged on it.
@MainActor @Observable
final class CalendarModel {
  /// An empty place that was clicked.
  struct Slot: Equatable {
    let day: Day
    /// Nil in the all-day row and in months.
    let minute: Int?
  }
  var view: CalendarView {
    get { options.view }
    set { options.view = newValue }
  }
  var date = Day.today
  var options = Preferences.Calendar() { didSet { if options != oldValue { onOptions(options) } } }
  /// Keeps the options, wherever they were changed.
  @ObservationIgnored var onOptions: (Preferences.Calendar) -> Void = { _ in }
  var slot: Slot?
  let drag = CalendarDrag()

  var days: [Day] { view.days(around: date, firstWeekday: firstWeekday, dayCount: options.dayCount, weekCount: options.weekCount) }
  private var firstWeekday: Int { options.firstWeekday }
  func move(by amount: Int) { date = view.shifted(date, by: amount, firstWeekday: firstWeekday, dayCount: options.dayCount, weekCount: options.weekCount) }
  func openDay(_ day: Day) { (date, view) = (day, .day) }
  var title: String {
    let days = days, first = days[0], last = days.last!
    switch view {
    case .day: return Day.format(date, date.year == Day.today.year ? "EEEE d MMMM" : "EEEE d MMMM yyyy")
    case .year: return String(date.year)
    case .agenda, .days, .weeks:
      return Day.format(first, first.year == last.year ? "d MMM" : "d MMM yyyy") + " to " + Day.format(last, "d MMM yyyy")
    case .week where first.month != last.month:
      return "\(Day.format(first, first.year == last.year ? "MMM" : "MMM yyyy")) to \(Day.format(last, "MMM yyyy"))"
    default: return Day.format(view == .month ? date : first, "MMMM yyyy")
    }
  }
}

/// Catches Escape for as long as it is kept, wherever the cursor is.
@MainActor
final class EscapeKey {
  nonisolated(unsafe) private var monitor: Any?
  init(_ action: @escaping @MainActor () -> Void) {
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard event.keyCode == 53 else { return event }
      MainActor.assumeIsolated(action)
      return nil
    }
  }
  deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

/// Follows the pointer and works out where a task would land. Only the views that show that read it,
/// so the rest of the calendar stays still while dragging.
@MainActor @Observable
final class CalendarDrag {
  nonisolated static let space = "calendar"
  enum Grip {
    /// A block, held this many minutes below its top.
    case block(TimeBlock, grab: Double)
    case end(TimeBlock)
    /// Anything without a place on the hours.
    case task, tray, chip(Day)
  }

  private(set) var task: TaskItem?
  private(set) var pointer = CGPoint.zero
  private(set) var drop: CalendarDrop?
  /// The task as it would be after letting go.
  private(set) var preview: TaskItem?
  @ObservationIgnored private(set) var grip = Grip.task
  /// Escape stops the drag, but the button is still down.
  @ObservationIgnored private var isCancelled = false
  @ObservationIgnored private var escape: EscapeKey?
  @ObservationIgnored private var scrolling: Task<Void, Never>?

  // Where things are, set by the views.
  @ObservationIgnored var days: [Day] = []
  @ObservationIgnored var hourHeight: CGFloat = 54
  /// The day columns of the all-day row, and of the hours: all of them, and the part in sight.
  @ObservationIgnored var allDayArea = CGRect.null
  @ObservationIgnored var hoursArea = CGRect.null { didSet { if hoursArea != oldValue, task != nil { update() } } }
  @ObservationIgnored var hoursInSight = CGRect.null
  @ObservationIgnored var monthArea = CGRect.null
  @ObservationIgnored var scrollHours: (CGFloat) -> Void = { _ in }

  var isResizing: Bool { if case .end = grip { true } else { false } }

  func minute(at y: CGFloat) -> Double { Double((y - hoursArea.minY) / hourHeight * 60) }

  /// Call for every move of a drag. The first one picks the task up.
  func move(_ task: TaskItem, _ grip: @autoclosure () -> Grip, to point: CGPoint) {
    guard !isCancelled else { return }
    if self.task == nil {
      self.grip = grip()
      self.task = task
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
    let drop = target()
    guard drop != self.drop else { return }
    self.drop = drop
    preview = drop.map { drop in
      var task = task
      switch grip {
      case .tray: task.place(drop, fromTray: true)
      case .chip(let day): task.place(drop, from: day)
      default: task.place(drop)
      }
      return task
    }
  }
  private func day(in area: CGRect) -> Day? {
    guard area.width > 0, area.contains(pointer) else { return nil }
    let index = Int((pointer.x - area.minX) / area.width * CGFloat(days.count))
    return days.indices.contains(index) ? days[index] : nil
  }
  private func target() -> CalendarDrop? {
    if case .end(let block) = grip {
      let end = min(1440, CalendarLayout.snapped(minute(at: pointer.y)))
      if let start = block.task.workStart, let midnight = Date(block.day, Clock(minutes: 0)!) {
        let until = Calendar.current.date(byAdding: .minute, value: end, to: midnight) ?? midnight
        return .length(max(CalendarLayout.snap, Int(until.timeIntervalSince(start) / 60)))
      }
      let start = block.task.time!.minutes - (block.isContinued ? 1440 : 0)
      return .length(max(CalendarLayout.snap, end - start))
    }
    if monthArea.contains(pointer) {
      let rows = CGFloat(days.count / 7)
      let row = Int((pointer.y - monthArea.minY) / monthArea.height * rows)
      let index = row * 7 + Int((pointer.x - monthArea.minX) / monthArea.width * 7)
      return days.indices.contains(index) ? .day(days[index]) : nil
    }
    if let day = day(in: allDayArea) { return .allDay(day) }
    guard hoursInSight.contains(pointer), let day = day(in: hoursArea) else { return nil }
    if case .chip(let source) = grip, let work = task?.work,
      !work.covers(source) || (work.start == nil && work.first != work.last) {
      return .allDay(day)
    }
    let minute = minute(at: pointer.y)
    if case .block(let block, let grab) = grip {
      let top = CalendarLayout.snappedTop(of: block, grab: grab, pointer: minute)
      let start = CalendarLayout.start(of: block, movedTo: day, top: top)
      return .time(start.day, minute: start.minute)
    }
    return .time(day, minute: max(0, min(1440 - CalendarLayout.snap, CalendarLayout.snapped(minute))))
  }
  private func scrollNearEdge() {
    let edge: CGFloat = 36, area = hoursInSight
    guard !area.isNull, pointer.x >= area.minX, pointer.x <= area.maxX else { return }
    let above = area.minY + edge - pointer.y, below = pointer.y - area.maxY + edge
    // Over the all-day row a task is on its way there, not up the hours.
    let step = above > 0 && (above <= edge || isResizing) ? -above : below > 0 ? below : 0
    if step != 0 { scrollHours(max(-14, min(14, step / 3))) }
  }

  /// Ends the drag. Returns the task before and after when it moved.
  func finish() -> (before: TaskItem, after: TaskItem)? {
    defer { stop(); isCancelled = false }
    guard let task, let preview, preview != task else { return nil }
    return (task, preview)
  }
  func cancel() {
    guard task != nil else { return }
    stop()
    isCancelled = true
  }
  private func stop() {
    (task, drop, preview) = (nil, nil, nil)
    scrolling?.cancel()
    (scrolling, escape) = (nil, nil)
  }
}

extension AppModel {
  /// Puts a task somewhere else on the calendar.
  func schedule(_ task: TaskItem, _ drop: CalendarDrop) {
    var after = task
    after.place(drop)
    reschedule(task, after)
  }
  func reschedule(_ before: TaskItem, _ after: TaskItem) {
    func set(_ task: TaskItem) {
      library.updateTask(task.id) { ($0.due, $0.time, $0.endTime, $0.work) = (task.due, task.time, task.endTime, task.work) }
    }
    guard before != after else { return }
    set(after)
    let label = before.work != after.work ? after.work?.label(today) : nil
    say("“\(before.title)”: \(label ?? after.when(today))") { set(before) }
  }
}

/// Lets a task on the calendar be dragged.
struct CalendarDraggable: ViewModifier {
  let app: AppModel
  let task: TaskItem
  let grip: (DragGesture.Value) -> CalendarDrag.Grip
  @GestureState private var isDragging = false

  func body(content: Content) -> some View {
    content.gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named(CalendarDrag.space))
        .updating($isDragging) { _, isDragging, _ in isDragging = true }
        .onChanged { value in app.calendar.drag.move(task, grip(value), to: value.location) }
        .onEnded { _ in if let moved = app.calendar.drag.finish() { app.reschedule(moved.before, moved.after) } }
    )
    // Also when the system ends the drag without letting go.
    .onChange(of: isDragging) { if !isDragging { _ = app.calendar.drag.finish() } }
  }
}
