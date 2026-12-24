import Foundation

/// Work that cannot be represented by the task's single date and time.
/// All-day dates are inclusive here. The database uses an exclusive end.
public struct CalendarWork: Codable, Equatable, Sendable {
  public enum Period: Codable, Equatable, Sendable {
    case allDay(Day, Day)
    case timed(Date, Date?, zone: String)
  }
  public let period: Period
  public let linked: Bool
  public init(_ period: Period, linked: Bool) {
    self.period = period
    self.linked = linked
  }
  public var start: Date? {
    if case .timed(let start, _, _) = period { return start }
    return nil
  }
  /// Repeat rules and moves by whole days follow the original wall clock.
  var sourceClock: CalendarClock {
    guard case .timed(_, _, let zone) = period else { return .local }
    return CalendarClock(TimeZone(identifier: zone) ?? .current)
  }
  public var first: Day {
    switch period {
    case .allDay(let day, _): day
    case .timed(let date, _, _): Day(date)
    }
  }
  public var last: Day {
    switch period {
    case .allDay(_, let last): last
    case .timed(let start, let end, _): Day(end?.addingTimeInterval(-0.001) ?? start)
    }
  }
  public func covers(_ day: Day) -> Bool { first <= day && day <= last }
  public func label(_ today: Day) -> String { CalendarClock.local.span(self).label(today) }
  public func shifted(days: Int) -> CalendarWork {
    switch period {
    case .allDay(let first, let last):
      guard let first = first.adding(days: days), let last = last.adding(days: days),
            last.adding(days: 1) != nil else { return self }
      return CalendarWork(.allDay(first, last), linked: linked)
    case .timed(let start, let end, let zone):
      let calendar = sourceClock.calendar
      func move(_ date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
      return CalendarWork(.timed(move(start), end.map(move), zone: zone), linked: linked)
    }
  }

  /// The ordinary task fields can hold a linked time lasting less than one day.
  /// Longer spans and independent deadlines use the library's separate work record.
  public var compactSchedule: Schedule? {
    // Keep the original zone and the second occurrence of a repeated hour.
    guard case .timed(_, _, let zone) = period, zone == TimeZone.current.identifier else { return nil }
    return schedule(in: .local)
  }

  /// Used by the calendar draft in the chosen zone, even on another local date.
  public func schedule(in clock: CalendarClock) -> Schedule? {
    guard linked, case .timed(let start, let end, _) = period else { return nil }
    let day = clock.day(start), from = clock.time(start)
    guard clock.instant(day, minute: from.minutes) == start else { return nil }
    guard let end else { return Schedule(day, from) }
    // A local day can be only 23 hours. The two clock values alone must still
    // reconstruct which day the work ends on, or the span needs its own record.
    let until = clock.time(end)
    guard end > start, end.timeIntervalSince(start) < 86_400, until != from,
          clock.day(end) == (until < from ? day.adding(days: 1) : day),
          clock.instant(clock.day(end), minute: until.minutes) == end else { return nil }
    return Schedule(day, from, to: until)
  }

  /// A drag covers both endpoint cells, even when dragging up or to the left.
  public static func selection(from day: Day, minute: Int?, through other: Day, minute otherMinute: Int?, in clock: CalendarClock = .local) -> CalendarWork? {
    if minute == nil && otherMinute == nil {
      guard max(day, other).adding(days: 1) != nil else { return nil }
      return CalendarWork(.allDay(min(day, other), max(day, other)), linked: true)
    }
    guard let minute, let otherMinute else { return nil }
    let forward = (day, minute) <= (other, otherMinute)
    let (first, last) = forward ? ((day, minute), (other, otherMinute)) : ((other, otherMinute), (day, minute))
    guard let start = clock.instant(first.0, minute: first.1),
          let end = clock.instant(last.0, minute: last.1 + CalendarLayout.snap), end > start else { return nil }
    return CalendarWork(.timed(start, end, zone: clock.zone.identifier), linked: true)
  }

  public enum Edge { case start, end }

  /// Keep the opposite edge fixed. A point has only a bottom grip.
  public func resized(_ edge: Edge, to day: Day, minute: Int? = nil, in clock: CalendarClock = .local) -> CalendarWork? {
    let next: Period
    switch period {
    case .allDay(let first, let last):
      if edge == .end, day.adding(days: 1) == nil { return nil }
      next = edge == .start ? .allDay(min(day, last), last) : .allDay(first, max(first, day))
    case .timed(let start, let end, let zone):
      guard let minute, let boundary = clock.instant(day, minute: minute) else { return nil }
      let gap = TimeInterval(CalendarLayout.snap * 60)
      if edge == .start {
        guard let end else { return nil }
        next = .timed(min(boundary, end.addingTimeInterval(-gap)), end, zone: zone)
      } else {
        next = .timed(start, max(boundary, start.addingTimeInterval(gap)), zone: zone)
      }
    }
    return CalendarWork(next, linked: linked)
  }
}

extension TaskItem {
  public var workStart: Date? { work?.start }

  /// Include a time stored directly on the task, but never treat a deadline alone as work.
  public var calendarWork: CalendarWork? {
    if let work { return work }
    guard let day = due, let time, let start = Date(day, time) else { return nil }
    var end: Date?
    if let endTime {
      guard let last = endTime <= time ? day.adding(days: 1) : day, let until = Date(last, endTime) else { return nil }
      end = until
    }
    return CalendarWork(.timed(start, end, zone: TimeZone.current.identifier), linked: true)
  }

  public mutating func setCalendarWork(_ next: CalendarWork) {
    floatingTime = nil
    if let compact = next.compactSchedule {
      work = nil
      (due, time, endTime) = (compact.day, compact.time, compact.endTime)
    } else {
      work = next
      if next.linked { (due, time, endTime) = (next.last, nil, nil) }
    }
  }

  public func calendarTime(on day: Day) -> Clock? {
    guard let work else { return day == due ? time : Clock(minutes: 0) }
    guard work.covers(day), let start = work.start else { return nil }
    return day == work.first ? Clock(start) : Clock(minutes: 0)
  }

  /// A change through the date picker or a repeating task, outside the calendar.
  mutating func reconcileWork(from old: TaskItem) {
    if old.time != time || old.due != due, old.floatingTime == true { floatingTime = nil }
    guard let work, old.work == work, old.time != time || old.due != due else { return }
    if time != nil { self.work = nil }
    else if work.linked {
      if let due { self.work = work.shifted(days: work.last.days(until: due)) }
      else { self.work = nil }
    }
  }

  /// A tray or list drag plans work. A separate deadline remains independent.
  public mutating func place(_ drop: CalendarDrop, from source: Day? = nil, fromTray: Bool = false,
                             in clock: CalendarClock = .local, defaultLength: Int? = nil) {
    let current = calendarWork
    let span = clock.span(of: self)
    let linked = current?.linked ?? (due == nil)
    let marker = source.map { span?.covers($0) != true } ?? false
    if marker && (current != nil || !drop.isTimed) {
      if let day = drop.day { due = day }
      return
    }

    func moved(to day: Day, minute: Int, duration: TimeInterval?) -> CalendarWork? {
      guard let start = clock.instant(day, minute: minute) else { return nil }
      let end = duration.map { start.addingTimeInterval($0) }
      return CalendarWork(.timed(start, end, zone: clock.zone.identifier), linked: linked)
    }
    func allDay(_ day: Day, length: Int) -> CalendarWork? {
      guard let last = day.adding(days: length), last.adding(days: 1) != nil else { return nil }
      return CalendarWork(.allDay(day, last), linked: linked)
    }

    let next: CalendarWork?
    switch drop {
    case .day(let day):
      // Keep the time on the day the user grabbed, including continuations.
      if let span, let from = span.from, case .timed(let start, let end, _) = current?.period {
        guard let first = day.adding(days: (source ?? span.first).days(until: span.first)) else { return }
        if span.first == first { return }
        next = moved(to: first, minute: from.minutes, duration: end?.timeIntervalSince(start))
      } else if let current {
        next = current.shifted(days: (source ?? current.first).days(until: day))
      } else if fromTray {
        next = allDay(day, length: 0)
      } else { due = day; return }
    case .allDay(let day):
      if let current, current.start == nil {
        next = current.shifted(days: (source ?? current.first).days(until: day))
      } else {
        next = allDay(day, length: 0)
      }
    case .time(let day, let minute):
      if let current, current.start == nil, current.first != current.last {
        next = current.shifted(days: (source ?? current.first).days(until: day))
      } else {
        var duration = defaultLength.map { TimeInterval(max(CalendarLayout.snap, $0) * 60) }
        if case .timed(let start, let end, _) = current?.period {
          if span?.first == day && span?.from?.minutes == minute { return }
          duration = end?.timeIntervalSince(start) ?? duration
        }
        next = moved(to: day, minute: minute, duration: duration)
      }
    case .length(let minutes):
      guard let current, case .timed(let start, _, let zone) = current.period else { return }
      next = CalendarWork(.timed(start, start.addingTimeInterval(Double(max(15, minutes)) * 60), zone: zone), linked: linked)
    }
    if let next { setCalendarWork(next) }
  }

  /// The task stays in its list. As in the desktop app, a linked date becomes a deadline.
  public mutating func unschedule(in clock: CalendarClock) {
    guard let current = calendarWork else { return }
    if current.linked { (due, time, endTime) = (clock.span(current).last, nil, nil) }
    work = nil
    floatingTime = nil
  }

  /// Moving a task between day lists anchors the last occupied day. Work
  /// with its own deadline stays put when only the deadline changes.
  public mutating func moveDue(to day: Day, in clock: CalendarClock) {
    guard clock.due(of: self) != day else { return }
    if floatingTime != true, let existing = calendarWork, existing.linked {
      setCalendarWork(existing.shifted(days: clock.span(existing).last.days(until: day)))
    } else {
      due = day
    }
  }
}

private extension CalendarDrop {
  var isTimed: Bool { if case .time = self { return true }; return false }
  var day: Day? {
    switch self {
    case .day(let day), .allDay(let day), .time(let day, _): return day
    case .length: return nil
    }
  }
}

extension Clock {
  public init?(_ date: Date) {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    self.init(hour: parts.hour!, minute: parts.minute!)
  }
}
extension Date {
  /// Nil for a time that the clocks skip on that day.
  public init?(_ day: Day, _ time: Clock) {
    guard let date = CalendarClock.local.instant(day, minute: time.minutes) else { return nil }
    self = date
  }
}
