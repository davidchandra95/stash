import AppKit
import StashModel
import SwiftUI

/// What the calendar shows, and the task being dragged on it.
@MainActor @Observable
final class CalendarModel {
  /// The cell that anchors the composer. For a drag, anchor at the pointer on release.
  struct Slot: Equatable {
    let day: Day
    /// Nil in the all-day row and in months.
    let minute: Int?
    /// A keyboard draft also works in Year and Agenda, where there are no drop cells.
    var fromHeader = false
    var range: CalendarWork?
  }
  let isSplit: Bool
  init(isSplit: Bool = false) { self.isSplit = isSplit }

  var view: CalendarView {
    get { isSplit ? options.split.view : options.view }
    set { if isSplit { options.split.view = newValue } else { options.view = newValue } }
  }
  var dayCount: Int {
    get { isSplit ? options.split.dayCount : options.dayCount }
    set { if isSplit { options.split.dayCount = newValue } else { options.dayCount = newValue } }
  }
  var weekCount: Int {
    get { isSplit ? options.split.weekCount : options.weekCount }
    set { if isSplit { options.split.weekCount = newValue } else { options.weekCount = newValue } }
  }
  private(set) var clock = CalendarClock.local
  private(set) var today = Day.today
  func refreshClock(now: Date = Date()) {
    let next = options.clock
    let day = next.day(now)
    if date == today, day != today { reveal(day) }
    if next != clock {
      clock = next
      drag.clock = next
    }
    if today != day { today = day }
  }
  var date = Day.today
  /// A second press on Today should still bring a scrolled-off date or hour into view.
  private(set) var revealRequest = 0
  func reveal(_ day: Day) {
    date = day
    revealRequest += 1
  }
  var options = Preferences.Calendar() {
    didSet {
      guard options != oldValue else { return }
      if options.displayZone != oldValue.displayZone { refreshClock() }
      if options.hours != oldValue.hours { drag.hours = options.hours }
      onOptions(options)
    }
  }
  /// Keeps the options, wherever they were changed.
  @ObservationIgnored var onOptions: (Preferences.Calendar) -> Void = { _ in }
  var slot: Slot?
  var hasKeyboardFocus = false
  let drag = CalendarDrag()

  var days: [Day] { view.days(around: date, firstWeekday: firstWeekday, dayCount: dayCount, weekCount: weekCount) }
  private var firstWeekday: Int { options.firstWeekday }
  func move(by amount: Int) { date = view.shifted(date, by: amount, firstWeekday: firstWeekday, dayCount: dayCount, weekCount: weekCount) }
  func openDay(_ day: Day) { (date, view) = (day, .day) }
  var title: String {
    let days = days, first = days[0], last = days.last!
    switch view {
    case .day: return Day.format(date, date.year == today.year ? "EEEE d MMMM" : "EEEE d MMMM yyyy")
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
    case resize(CalendarWork.Edge)
    /// Anything without a place on the hours.
    case task, tray, list, chip(Day)
  }

  private(set) var task: TaskItem?
  private(set) var selection: CalendarModel.Slot?
  @ObservationIgnored private var anchor: CalendarModel.Slot?
  @ObservationIgnored private var originalWork: CalendarWork?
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
  @ObservationIgnored var hours = CalendarHours.full
  @ObservationIgnored var clock = CalendarClock.local
  @ObservationIgnored var frame = CGRect.null
  @ObservationIgnored weak var list: TaskDrag?
  @ObservationIgnored var defaultLength: Int?
  /// The day columns of the all-day row, and of the hours: all of them, and the part in sight.
  @ObservationIgnored var allDayArea = CGRect.null
  @ObservationIgnored var hoursArea = CGRect.null { didSet { if hoursArea != oldValue, isActive { update() } } }
  @ObservationIgnored var hoursInSight = CGRect.null
  @ObservationIgnored var monthArea = CGRect.null { didSet { if monthArea != oldValue, isActive { update() } } }
  @ObservationIgnored var monthInSight = CGRect.null
  @ObservationIgnored var weekHeights: [CGFloat] = []
  @ObservationIgnored var scrollTo: (CGFloat) -> Void = { _ in }
  @ObservationIgnored var columnsInSight = CGRect.null
  @ObservationIgnored var pinnedWidth: CGFloat = 0
  @ObservationIgnored var scrollAcross: (CGFloat) -> Void = { _ in }

  /// A new grid can lay out before the old one disappears. Only clear the
  /// measurements that the next view will not use.
  func keepGeometry(for view: CalendarView?) {
    let timed = view == .day || view == .days || view == .week
    let month = view == .month || view == .weeks
    if !timed { (allDayArea, hoursArea, hoursInSight) = (.null, .null, .null) }
    if !month { (monthArea, monthInSight, weekHeights) = (.null, .null, []) }
    if !timed && !month {
      scrollTo = { _ in }
      scrollAcross = { _ in }
      columnsInSight = .null
      pinnedWidth = 0
    }
    if view == nil { frame = .null }
  }

  func scrollBy(_ step: CGFloat) {
    let (area, viewport) = monthArea.isNull ? (hoursArea, hoursInSight) : (monthArea, monthInSight)
    guard !area.isNull, !viewport.isNull else { return }
    let top = viewport.minY - area.minY
    scrollTo(max(0, min(area.height - viewport.height, top + step)))
  }

  var isActive: Bool { task != nil || anchor != nil }
  var fromList: Bool { if case .list = grip { true } else { false } }
  var windowPoint: CGPoint { CGPoint(x: frame.minX + pointer.x, y: frame.minY + pointer.y) }

  /// A list or board owns the mouse and Escape until it releases the task.
  @discardableResult func previewFromList(_ task: TaskItem, at point: CGPoint) -> Bool {
    guard !task.isCancelled, frame.contains(point), !hoursArea.isNull || !monthArea.isNull else {
      if fromList { _ = finish() }
      return false
    }
    move(task, .list, to: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY))
    return true
  }
  func commit(in app: AppModel) {
    if let task, !isResizing, !fromList, let list, list.viewport.contains(windowPoint) {
      list.receive(task, at: windowPoint)
      _ = finish()
    } else if let moved = finish() {
      app.reschedule(moved.before, moved.after)
    }
  }
  var isResizing: Bool { if case .resize = grip { true } else { false } }
  /// A deadline can move while the work on the same task stays put.
  /// Only draw a landing preview for the part being moved.
  var landingWork: CalendarWork? {
    guard let work = preview?.work, work != task?.work else { return nil }
    return work
  }
  var landingTime: TaskItem? {
    if case .time = drop { return preview }
    return isResizing && originalWork?.start != nil ? preview : nil
  }

  func minute(at y: CGFloat) -> Double { Double(hours.start) + Double((y - hoursArea.minY) / hourHeight * 60) }

  /// Call for every move of a drag. The first one picks the task up.
  func move(_ task: TaskItem, _ grip: @autoclosure () -> Grip, to point: CGPoint) {
    guard !isCancelled, anchor == nil else { return }
    if self.task == nil {
      self.grip = grip()
      self.task = task
      if isResizing { originalWork = task.calendarWork }
      begin()
    }
    pointer = point
    update()
  }

  func select(on day: Day, timed: Bool, from start: CGPoint, to point: CGPoint) {
    guard !isCancelled, task == nil, !timed || !hoursArea.isNull else { return }
    if anchor == nil {
      anchor = .init(day: day, minute: timed ? cell(at: start.y) : nil)
      begin()
    }
    pointer = point
    update()
  }

  private func begin() {
    // A drag from the task list already owns the cursor and Escape.
    if !fromList {
      if task != nil && !isResizing { NSCursor.closedHand.push() }
      escape = EscapeKey { [weak self] in self?.cancel() }
    }
    scrolling = Task { [weak self] in
      while !Task.isCancelled {
        self?.scrollNearEdge()
        try? await Task.sleep(for: .milliseconds(16))
      }
    }
  }

  private func cell(at y: CGFloat) -> Int {
    hours.cell(Int(minute(at: y)))
  }

  private func update() {
    if let anchor {
      let timed = anchor.minute != nil
      guard let day = rangeDay(timed: timed) else { selection = nil; return }
      let minute = timed ? cell(at: pointer.y) : nil
      guard day != selection?.day || minute != selection?.minute else { return }
      let range = CalendarWork.selection(from: anchor.day, minute: anchor.minute, through: day, minute: minute, in: clock)
      selection = range.map { .init(day: day, minute: minute, range: $0) }
      return
    }
    guard let task else { return }
    if case .resize(let edge) = grip, let work = originalWork {
      let timed = work.start != nil
      guard let day = rangeDay(timed: timed) else { preview = nil; return }
      let minute = timed ? max(hours.start, min(hours.end, CalendarLayout.snapped(minute(at: pointer.y)))) : nil
      let resized = work.resized(edge, to: day, minute: minute, in: clock)
      let next = resized.map { period in
        var task = task
        task.setCalendarWork(period)
        return task
      }
      if preview != next { preview = next }
      return
    }
    if !fromList { list?.preview(task, at: windowPoint) }
    let drop = frame.isNull || frame.contains(windowPoint) ? target() : nil
    guard drop != self.drop else { return }
    self.drop = drop
    preview = drop.map { drop in
      var task = task
      switch grip {
      case .tray, .list: task.place(drop, fromTray: true, in: clock, defaultLength: defaultLength)
      case .chip(let day): task.place(drop, from: day, in: clock)
      default: task.place(drop, in: clock)
      }
      return task
    }
  }
  private func day(in area: CGRect, horizontalOnly: Bool = false) -> Day? {
    if !columnsInSight.isNull && (pointer.x < columnsInSight.minX + pinnedWidth || pointer.x >= columnsInSight.maxX) { return nil }
    guard !area.isNull, area.width > 0, pointer.x >= area.minX, pointer.x < area.maxX,
          horizontalOnly || area.contains(pointer) else { return nil }
    return column(at: pointer.x, in: area)
  }
  /// Moving a multi-day bar keeps the day under the pointer where it was grabbed.
  func column(at x: CGFloat, in area: CGRect) -> Day? {
    guard !area.isNull, area.width > 0, x >= area.minX, x < area.maxX else { return nil }
    let index = Int((x - area.minX) / area.width * CGFloat(days.count))
    return days.indices.contains(index) ? days[index] : nil
  }

  private func monthDay() -> Day? {
    if !columnsInSight.isNull && !columnsInSight.contains(pointer) { return nil }
    guard monthArea.contains(pointer), monthInSight.contains(pointer) else { return nil }
    var bottom = monthArea.minY
    for (row, height) in weekHeights.enumerated() {
      bottom += height
      if pointer.y < bottom {
        let index = row * 7 + Int((pointer.x - monthArea.minX) / monthArea.width * 7)
        return days.indices.contains(index) ? days[index] : nil
      }
    }
    return nil
  }

  private func rangeDay(timed: Bool) -> Day? {
    if !monthArea.isNull { return monthDay() }
    return day(in: timed ? hoursArea : allDayArea, horizontalOnly: true)
  }

  private func target() -> CalendarDrop? {
    if let day = monthDay() { return .day(day) }
    if let day = day(in: allDayArea) { return .allDay(day) }
    guard hoursInSight.contains(pointer), let day = day(in: hoursArea) else { return nil }
    if case .chip(let source) = grip, let work = task?.work,
      !clock.span(work).covers(source) || (work.start == nil && work.first != work.last) {
      return .allDay(day)
    }
    let minute = minute(at: pointer.y)
    if case .block(let block, let grab) = grip {
      let top = CalendarLayout.snappedTop(of: block, grab: grab, pointer: minute)
      // Moving a clipped block horizontally still keeps its off-screen start.
      let visibleTop = top == block.start ? top : max(hours.start, min(hours.end - CalendarLayout.snap, top))
      let start = CalendarLayout.start(of: block, movedTo: day, top: visibleTop)
      return .time(start.day, minute: start.minute)
    }
    return .time(day, minute: max(hours.start, min(hours.end - CalendarLayout.snap, CalendarLayout.snapped(minute))))
  }
  private func scrollNearEdge() {
    if !fromList, !isResizing, let list, list.viewport.contains(windowPoint) {
      list.scrollDuringCalendarDrag(at: windowPoint)
      return
    }
    if columnsInSight.contains(pointer) {
      let leading = columnsInSight.minX + pinnedWidth + 28 - pointer.x
      let trailing = pointer.x - columnsInSight.maxX + 28
      if leading > 0 || trailing > 0 { scrollAcross(min(12, max(-12, leading > 0 ? -leading / 3 : trailing / 3))) }
    }
    let month = !monthArea.isNull
    if !month {
      if let anchor, anchor.minute == nil { return }
      if isResizing, originalWork?.start == nil { return }
    }
    let edge: CGFloat = 36, area = month ? monthInSight : hoursInSight
    guard !area.isNull, pointer.x >= area.minX, pointer.x <= area.maxX else { return }
    let above = area.minY + edge - pointer.y, below = pointer.y - area.maxY + edge
    // Over the all-day row a task is on its way there, not up the hours.
    let step = above > 0 && (above <= edge || isResizing || anchor != nil) ? -above : below > 0 ? below : 0
    if step != 0 { scrollBy(max(-14, min(14, step / 3))) }
  }

  /// Ends the drag. Returns the task before and after when it moved.
  func finish() -> (before: TaskItem, after: TaskItem)? {
    defer { stop(); isCancelled = false }
    guard let task, let preview, preview != task else { return nil }
    return (task, preview)
  }
  func finishSelection() -> CalendarModel.Slot? {
    defer { stop(); isCancelled = false }
    return selection
  }
  func cancel() {
    guard isActive else { return }
    stop()
    isCancelled = true
  }
  private func stop() {
    if !fromList {
      if task != nil && !isResizing { NSCursor.pop() }
      list?.clearPreview()
    }
    (task, drop, preview) = (nil, nil, nil)
    (anchor, selection, originalWork) = (nil, nil, nil)
    grip = .task
    scrolling?.cancel()
    (scrolling, escape) = (nil, nil)
  }
}

/// Start a new draft only when the pointer is released. The user can cancel
/// before that with Escape, or the system can cancel the gesture itself.
struct CalendarSelectionGesture: ViewModifier {
  let calendar: CalendarModel
  let day: Day
  var timed = false
  @GestureState private var selecting = false

  func body(content: Content) -> some View {
    content.pointerStyle(.rectSelection).gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named(CalendarDrag.space))
        .updating($selecting) { _, active, _ in active = true }
        .onChanged { value in
          calendar.drag.select(on: day, timed: timed, from: value.startLocation, to: value.location)
        }
        .onEnded { _ in
          if let slot = calendar.drag.finishSelection() { calendar.slot = slot }
        }
    )
    .onChange(of: selecting) { if !selecting { _ = calendar.drag.finishSelection() } }
  }
}

extension AppModel {
  /// Unmodified keys belong to the main calendar only. Text views, popovers,
  /// sheets, the task inspector and other windows keep their own input.
  func useCalendarKey(_ event: NSEvent) -> Bool {
    let calendar = area == .calendar ? self.calendar : splitCalendar
    let inSplit = calendar.isSplit && calendar.options.split.isOpen && calendar.hasKeyboardFocus
    guard (area == .calendar || inSplit), noteID == nil, pdfs.reader == nil, overlay == nil, selectedTaskID == nil, calendar.slot == nil,
          !calendar.drag.isActive, notebookBeingNamed == nil,
          let window, event.window === window, window.attachedSheet == nil,
          !(window.firstResponder is NSText), !(window.firstResponder is NSControl),
          event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return false }
    switch event.charactersIgnoringModifiers {
    case "t": calendar.reveal(calendar.today)
    case "d", "1": calendar.view = .day
    case "w", "2": calendar.view = .week
    case "m", "3": calendar.view = .month
    case "y", "4": calendar.view = .year
    case "a", "5": calendar.view = .agenda
    case "n": calendar.slot = .init(day: calendar.date, minute: nil, fromHeader: true)
    case "\u{f702}": calendar.move(by: -1)
    case "\u{f703}": calendar.move(by: 1)
    default: return false
    }
    return true
  }

  /// Puts a task somewhere else on the calendar.
  func schedule(_ task: TaskItem, _ drop: CalendarDrop) {
    var after = task
    after.place(drop, in: area == .calendar ? calendar.clock : splitCalendar.clock)
    reschedule(task, after)
  }
  func reschedule(_ before: TaskItem, _ after: TaskItem) {
    guard before != after else { return }
    library.updateTask(after.id) {
      ($0.due, $0.time, $0.endTime) = (after.due, after.time, after.endTime)
      ($0.work, $0.floatingTime) = (after.work, after.floatingTime)
    }
    let model = area == .calendar ? calendar : splitCalendar
    let label = after.calendarWork == nil && before.calendarWork != nil ? "Unscheduled"
      : before.calendarWork != after.calendarWork ? model.clock.span(of: after)?.label(model.today) : nil
    say("“\(before.title)”: \(label ?? after.when(model.today))") { [library] in library.restoreSchedule(before) }
  }
}

/// Lets a task on the calendar be dragged.
struct CalendarDraggable: ViewModifier {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let task: TaskItem
  var pointer: PointerStyle = .grabIdle
  let grip: (DragGesture.Value) -> CalendarDrag.Grip
  @GestureState private var isDragging = false

  func body(content: Content) -> some View {
    content.pointerStyle(pointer).gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named(CalendarDrag.space))
        .updating($isDragging) { _, isDragging, _ in isDragging = true }
        .onChanged { value in calendar.drag.move(task, grip(value), to: value.location) }
        .onEnded { _ in calendar.drag.commit(in: app) }
    )
    // Also when the system ends the drag without letting go.
    .onChange(of: isDragging) { if !isDragging { _ = calendar.drag.finish() } }
  }
}
