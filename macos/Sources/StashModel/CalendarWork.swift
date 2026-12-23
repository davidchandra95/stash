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
  func shifted(days: Int) -> CalendarWork {
    switch period {
    case .allDay(let first, let last):
      guard let first = first.adding(days: days), let last = last.adding(days: days) else { return self }
      return CalendarWork(.allDay(first, last), linked: linked)
    case .timed(let start, let end, let zone):
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(identifier: zone) ?? .current
      func move(_ date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
      return CalendarWork(.timed(move(start), end.map(move), zone: zone), linked: linked)
    }
  }
}

extension TaskItem {
  public var workStart: Date? { work?.start }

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
    // Keep the same representation the library will load after a restart.
    if work.linked, case .timed(let start, let end?, _) = next, end.timeIntervalSince(start) < 86400 {
      self.work = nil
      (due, time, endTime) = (Day(start), Clock(start), Clock(end))
    } else {
      self.work = CalendarWork(next, linked: work.linked)
      if work.linked { due = self.work?.last }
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
    let parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: time.minutes / 60, minute: time.minutes % 60)
    guard let date = Calendar.current.date(from: parts), Day(date) == day, Clock(date) == time else { return nil }
    self = date
  }
}
