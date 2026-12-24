import Foundation

/// The calendar's clock is local to the view. Changing it never changes the
/// device calendar, reminders, or any of the timestamps stored in the library.
public struct CalendarClock: Equatable, Sendable {
  public let calendar: Calendar
  public var zone: TimeZone { calendar.timeZone }
  public var isLocal: Bool { zone.identifier == TimeZone.current.identifier }
  public static var local: Self { Self(.current) }

  public init(_ zone: TimeZone) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    self.calendar = calendar
  }

  public static let identifiers = Set(TimeZone.knownTimeZoneIdentifiers + ["UTC"]).sorted()
  public static func named(_ name: String?) -> TimeZone? {
    guard let name, identifiers.contains(name) else { return nil }
    return TimeZone(identifier: name)
  }

  public func day(_ instant: Date) -> Day { Day(instant, calendar: calendar) }
  public func time(_ instant: Date) -> Clock {
    let parts = calendar.dateComponents([.hour, .minute], from: instant)
    return Clock(hour: parts.hour!, minute: parts.minute!)!
  }

  /// A grid ends at 24:00 in its own time zone. Reject missing local times
  /// instead of silently advancing a draft through a daylight saving gap.
  public func instant(_ date: Day, minute: Int) -> Date? {
    guard (0...1440).contains(minute), let date = date.adding(days: minute / 1440) else { return nil }
    let minute = minute % 1440
    let parts = DateComponents(year: date.year, month: date.month, day: date.day, hour: minute / 60, minute: minute % 60)
    guard let result = calendar.date(from: parts), day(result) == date, time(result).minutes == minute else { return nil }
    return result
  }

  public func work(_ schedule: Schedule, linked: Bool = true) -> CalendarWork? {
    guard let date = schedule.day, let from = schedule.time, let start = instant(date, minute: from.minutes) else { return nil }
    var end: Date?
    if let until = schedule.endTime {
      guard let last = until <= from ? date.adding(days: 1) : date,
        let finish = instant(last, minute: until.minutes), finish > start else { return nil }
      end = finish
    }
    return CalendarWork(.timed(start, end, zone: zone.identifier), linked: linked)
  }

  /// All-day dates and independent deadlines have no UTC offset.
  public func span(_ work: CalendarWork) -> CalendarSpan {
    switch work.period {
    case .allDay(let first, let last): return CalendarSpan(first: first, last: last)
    case .timed(let start, let end, _):
      return CalendarSpan(first: day(start), last: day(end?.addingTimeInterval(-0.001) ?? start),
                          from: time(start), until: end.map(time), endDay: end.map(day))
    }
  }

  public func span(of task: TaskItem) -> CalendarSpan? {
    if let work = task.work { return span(work) }
    guard let day = task.due, let from = task.time else { return nil }
    // Older records with a deadline time but no schedule have a floating clock.
    if !isLocal, task.floatingTime != true, let work = task.calendarWork { return span(work) }
    let endDay = task.endTime.flatMap { $0 <= from ? day.adding(days: 1) : day }
    return CalendarSpan(first: day, last: task.endTime?.minutes == 0 ? day : endDay ?? day,
                        from: from, until: task.endTime, endDay: endDay)
  }

  public func label(_ task: TaskItem, on day: Day, today: Day) -> String {
    if let span = span(of: task), span.covers(day) { return span.label(today) }
    return task.when(today)
  }

  /// Linked work is due on the last occupied day, even when that day is
  /// different from the date shown for the start in the date picker.
  public func due(of task: TaskItem) -> Day? {
    if let work = task.work { return work.linked ? span(work).last : task.due }
    guard let time = task.time else { return task.due }
    if isLocal || task.floatingTime == true {
      if task.floatingTime != true, let end = task.endTime, end < time, end.minutes != 0 {
        return task.due?.adding(days: 1)
      }
      return task.due
    }
    return span(of: task)?.last ?? task.due
  }

  /// A date picker edits local wall time. Keep a separate deadline separate
  /// and retain a full work row for periods the picker cannot represent.
  public func schedule(of task: TaskItem) -> Schedule {
    if task.work == nil && (task.time == nil || isLocal || task.floatingTime == true) { return task.schedule }
    guard let work = task.calendarWork, work.linked else { return task.schedule }
    var shown = work.schedule(in: self) ?? Schedule(span(work).last)
    shown.setRepeat(task.repeats)
    return shown
  }

  /// Changing a repeat rule or the task title alone must keep the original
  /// timestamps and zone. Nil means a clock time does not exist on that day.
  public func setting(_ schedule: Schedule, on task: TaskItem) -> TaskItem? {
    var next = task
    let old = self.schedule(of: task)
    next.repeats = schedule.repeats
    if (old.day, old.time, old.endTime) == (schedule.day, schedule.time, schedule.endTime) { return next }
    if schedule.time != nil {
      guard let replacement = work(schedule) else { return nil }
      next.setCalendarWork(replacement)
    } else if let existing = task.work, !existing.linked {
      next.schedule = schedule
    } else if old.time == nil, let existing = task.work, let day = schedule.day {
      let last = span(existing).last
      next.place(.day(day), from: last, in: self)
      guard span(of: next)?.last == day else { return nil }
    } else {
      next.schedule = schedule
      next.work = nil
      next.floatingTime = nil
    }
    return next
  }
}

extension Schedule {
  public func label(_ today: Day) -> String? { TaskItem.when(day, time, endTime, today: today) }
}

/// Project a list once for grouping, sorting and filter counts. The rows still
/// receive the original tasks, so dragging or undoing cannot save display dates.
public struct TaskDates: Sendable {
  private var shifted: [String: (day: Day, time: Clock?)] = [:]
  public init() {}
  public init(_ tasks: [TaskItem], in clock: CalendarClock) {
    let local = clock.isLocal
    for task in tasks {
      if let work = task.work {
        guard work.linked else { continue }
      } else {
        guard let time = task.time, task.floatingTime != true else { continue }
        if local && (task.endTime == nil || task.endTime! >= time) { continue }
      }
      guard let span = clock.span(of: task) else { continue }
      shifted[task.id] = (span.last, span.from)
    }
  }
  public func due(_ task: TaskItem) -> Day? { shifted[task.id]?.day ?? task.due }
  public func time(_ task: TaskItem) -> Clock? { shifted[task.id]?.time ?? task.time }
  public func isOverdue(_ task: TaskItem, today: Day) -> Bool { task.isOpen && (due(task) ?? today) < today }

  func byTime(_ a: TaskItem, _ b: TaskItem) -> Bool {
    let first = due(a), second = due(b)
    if first != second { return second == nil || first.map { $0 < second! } ?? false }
    let start = time(a), other = time(b)
    if start != other { return start == nil || other.map { start! < $0 } ?? false }
    return a.created > b.created
  }
}

/// A work period as seen in one calendar. The end instant can be midnight
/// on the day *after* the last occupied day.
public struct CalendarSpan: Equatable, Sendable {
  public let first: Day, last: Day
  public fileprivate(set) var from: Clock?, until: Clock?, endDay: Day?
  public func covers(_ day: Day) -> Bool { first <= day && day <= last }
  public func time(on day: Day) -> Clock? {
    guard let from, covers(day) else { return nil }
    return first == day ? from : Clock(minutes: 0)
  }
  public func label(_ today: Day) -> String {
    let name = first.name(today: today)
    guard let from else { return first == last ? name : "\(name) to \(last.name(today: today))" }
    let start = "\(name), \(from.label)"
    guard let until, let endDay else { return start }
    let date = endDay == first ? "" : "\(endDay.name(today: today)), "
    return "\(start) to \(date)\(until.label)"
  }
}

/// Bounds are hours (end exclusive) in the saved setting and wall-clock minutes on the grid.
public struct CalendarHours: Equatable, Sendable {
  public let first: Int, last: Int
  public static let full = CalendarHours()
  public init(first: Int = 0, last: Int = 24) {
    self.first = (0...12).contains(first) ? first : 0
    self.last = (13...24).contains(last) ? last : 24
  }
  public var start: Int { first * 60 }
  public var end: Int { last * 60 }
  public var count: Int { last - first }
  public func contains(_ minute: Int) -> Bool { (start..<end).contains(minute) }
  public func cell(_ minute: Int, step: Int = CalendarLayout.snap) -> Int {
    max(start, min(end - step, minute / step * step))
  }
  public func isVisible(_ block: TimeBlock) -> Bool {
    block.start < end && (block.until.map { max(block.start + 1, $0) } ?? block.start + 1) > start
  }
  /// Give a clipped block a readable title and pointer target without altering
  /// its actual start and finish. Use the same bounds to lay out adjacent lanes.
  public func bounds(_ block: TimeBlock, minimumMinutes: Int) -> Range<Int> {
    guard isVisible(block) else { return start..<start }
    let minimum = min(end - start, max(1, minimumMinutes))
    let first = max(start, min(block.start, end - minimum))
    return first..<min(end, max(block.end, first + minimum))
  }
}
