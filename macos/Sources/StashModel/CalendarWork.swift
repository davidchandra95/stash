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
  public func label(_ today: Day) -> String {
    let from = first.name(today: today)
    switch period {
    case .allDay: return first == last ? from : "\(from) to \(last.name(today: today))"
    case .timed(let start, let end, _):
      let begin = "\(from), \(Clock(start)!.label)"
      guard let end else { return begin }
      let until = Day(end) == first ? "" : "\(Day(end).name(today: today)), "
      return "\(begin) to \(until)\(Clock(end)!.label)"
    }
  }
  public func shifted(days: Int) -> CalendarWork {
    switch period {
    case .allDay(let first, let last):
      guard let first = first.adding(days: days), let last = last.adding(days: days),
            last.adding(days: 1) != nil else { return self }
      return CalendarWork(.allDay(first, last), linked: linked)
    case .timed(let start, let end, let zone):
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(identifier: zone) ?? .current
      func move(_ date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
      return CalendarWork(.timed(move(start), end.map(move), zone: zone), linked: linked)
    }
  }

  /// The ordinary task fields can hold a linked time lasting less than one day.
  /// Longer spans and independent deadlines use the library's separate work record.
  public var compactSchedule: Schedule? {
    guard linked, case .timed(let start, let end, _) = period else { return nil }
    let day = Day(start)
    guard let from = Clock(start) else { return nil }
    guard let end else { return Schedule(day, from) }
    // A local day can be only 23 hours. The two clock values alone must still
    // reconstruct which day the work ends on, or the span needs its own record.
    guard end > start, end.timeIntervalSince(start) < 86_400,
          let until = Clock(end), until != from,
          Day(end) == (until < from ? day.adding(days: 1) : day) else { return nil }
    return Schedule(day, from, to: until)
  }

  /// A drag covers both endpoint cells, even when dragging up or to the left.
  public static func selection(from day: Day, minute: Int?, through other: Day, minute otherMinute: Int?) -> CalendarWork? {
    if minute == nil && otherMinute == nil {
      guard max(day, other).adding(days: 1) != nil else { return nil }
      return CalendarWork(.allDay(min(day, other), max(day, other)), linked: true)
    }
    guard let minute, let otherMinute else { return nil }
    let forward = (day, minute) <= (other, otherMinute)
    let (first, last) = forward ? ((day, minute), (other, otherMinute)) : ((other, otherMinute), (day, minute))
    guard let start = Date(first.0, minute: first.1),
          let end = Date(last.0, minute: last.1 + CalendarLayout.snap), end > start else { return nil }
    return CalendarWork(.timed(start, end, zone: TimeZone.current.identifier), linked: true)
  }

  public enum Edge { case start, end }

  /// Keep the opposite edge fixed. A point has only a bottom grip.
  public func resized(_ edge: Edge, to day: Day, minute: Int? = nil) -> CalendarWork? {
    let next: Period
    switch period {
    case .allDay(let first, let last):
      if edge == .end, day.adding(days: 1) == nil { return nil }
      next = edge == .start ? .allDay(min(day, last), last) : .allDay(first, max(first, day))
    case .timed(let start, let end, let zone):
      guard let minute, let boundary = Date(day, minute: minute) else { return nil }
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
    guard let work, old.work == work, old.time != time || old.due != due else { return }
    if time != nil { self.work = nil }
    else if work.linked {
      if let due { self.work = work.shifted(days: work.last.days(until: due)) }
      else { self.work = nil }
    }
  }

  /// A tray drag sets aside work time. Dragging a separate deadline moves just that deadline.
  public mutating func place(_ drop: CalendarDrop, from source: Day? = nil, fromTray: Bool = false) {
    // The backend needs the day after an all-day period for the exclusive end.
    if case .allDay(let day) = drop, day.adding(days: 1) == nil { return }
    if case .day(let day) = drop, fromTray, day.adding(days: 1) == nil { return }
    if work == nil, fromTray || (source != nil && time == nil) {
      switch drop {
      case .day(let day), .allDay(let day):
        if fromTray {
          work = CalendarWork(.allDay(day, day), linked: due == nil)
          if due == nil { due = day }
        } else { due = day }
      case .time(let day, let minute):
        if due == nil { apply(drop) }
        else if let clock = Clock(minutes: minute), let start = Date(day, clock) {
          work = CalendarWork(.timed(start, nil, zone: TimeZone.current.identifier), linked: false)
        }
      case .length: break
      }
      return
    }
    guard let work else {
      if case .allDay(let day) = drop, time != nil {
        self.work = CalendarWork(.allDay(day, day), linked: true)
      }
      apply(drop)
      return
    }
    if let source, !work.covers(source) {
      switch drop {
      case .day(let day), .allDay(let day), .time(let day, _): due = day
      case .length: break
      }
      return
    }
    let next: CalendarWork.Period
    switch drop {
    case .day(let day): next = work.shifted(days: (source ?? work.first).days(until: day)).period
    case .allDay(let day):
      let moved = work.shifted(days: (source ?? work.first).days(until: day))
      next = .allDay(moved.first, moved.last)
    case .time(let day, let minute):
      guard let clock = Clock(minutes: minute), let start = Date(day, clock) else { return }
      switch work.period {
      case .timed(let old, let end, let zone):
        next = .timed(start, end.map { start.addingTimeInterval($0.timeIntervalSince(old)) }, zone: zone)
      case .allDay(let first, let last):
        if first != last { next = work.shifted(days: (source ?? first).days(until: day)).period }
        else if work.linked {
          self.work = nil
          apply(drop)
          return
        } else { next = .timed(start, nil, zone: TimeZone.current.identifier) }
      }
    case .length(let minutes):
      guard case .timed(let start, _, let zone) = work.period else { return }
      next = .timed(start, start.addingTimeInterval(Double(minutes) * 60), zone: zone)
    }
    setCalendarWork(CalendarWork(next, linked: work.linked))
  }
}

extension Clock {
  public init?(_ date: Date) {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    self.init(hour: parts.hour!, minute: parts.minute!)
  }
}
extension Date {
  /// The bottom of a day is midnight on the next date, even on a clock-change day.
  fileprivate init?(_ day: Day, minute: Int) {
    guard (0...1440).contains(minute), let date = day.adding(days: minute / 1440),
          let clock = Clock(minutes: minute % 1440) else { return nil }
    self.init(date, clock)
  }

  /// Nil for a time that the clocks skip on that day.
  public init?(_ day: Day, _ time: Clock) {
    let parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: time.minutes / 60, minute: time.minutes % 60)
    guard let date = Calendar.current.date(from: parts), Day(date) == day, Clock(date) == time else { return nil }
    self = date
  }
}
