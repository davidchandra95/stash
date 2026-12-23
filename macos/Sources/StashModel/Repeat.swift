/// How a task comes back once it is completed.
public struct TaskRepeat: Equatable, Codable, Sendable {
  public enum Unit: String, Codable, CaseIterable, Sendable { case day, week, month, year }
  public var unit: Unit
  public var interval: Int
  /// Monday is 1 and Sunday 7. Only for weeks that don't count from completion.
  public var weekdays: Set<Int>
  /// The day a shorter month cut off, so a task on the 31st returns to the 31st after February.
  public var monthDay: Int?
  /// Counts from the day it was done instead of the day it was due.
  public var afterCompletion: Bool
  public static let intervals = 1...99

  public init(_ unit: Unit, every interval: Int = 1, on weekdays: Set<Int> = [], monthDay: Int? = nil, afterCompletion: Bool = false) {
    (self.unit, self.interval, self.weekdays) = (unit, interval, weekdays)
    (self.monthDay, self.afterCompletion) = (monthDay, afterCompletion)
  }

  /// The day a task due on `day` returns to, and the rule from then on. It skips days that have passed.
  /// Nil past the year 9999.
  public func next(after day: Day, today: Day) -> (day: Day, rule: TaskRepeat)? {
    var rule = self
    if afterCompletion {
      rule.monthDay = nil
      return step(today, 1).map { ($0, rule) }
    }
    let floor = max(day, today)
    if unit == .week, !weekdays.isEmpty {
      let week = day.startOfWeek(1)
      var next = day.adding(days: 1)
      while let found = next {
        if (week.days(until: found) / 7) % interval == 0, weekdays.contains(found.isoWeekday), found > floor { return (found, rule) }
        next = found.adding(days: 1)
      }
      return nil
    }
    // The remembered day counts only while the date is still its cut-off form. A date moved by hand sets a new one.
    let isCutOff = monthDay.map { min($0, Day.length(day.year, day.month)) == day.day } ?? false
    let wanted = isCutOff ? monthDay! : day.day
    if unit == .month || unit == .year { rule.monthDay = wanted > 28 ? wanted : nil }
    var count = 1
    while var found = step(day, count) {
      if unit == .month || unit == .year { found = Day(found.year, found.month, min(wanted, Day.length(found.year, found.month)))! }
      if found > floor { return (found, rule) }
      count += 1
    }
    return nil
  }
  private func step(_ day: Day, _ count: Int) -> Day? {
    switch unit {
    case .day: day.adding(days: interval * count)
    case .week: day.adding(days: 7 * interval * count)
    case .month: day.adding(months: interval * count)
    case .year: day.adding(months: 12 * interval * count)
    }
  }

  /// "Every 2 weeks on Mon, Fri" or "1 month after completion".
  public var label: String {
    let unit = unit.rawValue + (interval == 1 ? "" : "s")
    if afterCompletion { return "\(interval) \(unit) after completion" }
    let every = interval == 1 ? "Every \(unit)" : "Every \(interval) \(unit)"
    return weekdays.isEmpty ? every : every + " on " + weekdays.sorted().map { Self.weekdayNames[$0 - 1] }.joined(separator: ", ")
  }
  public static let weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
}

/// When a task is due, and how it comes back.
public struct Schedule: Equatable, Sendable {
  public private(set) var day: Day?
  /// Only with a day.
  public private(set) var time: Clock?
  /// Only with a time.
  public private(set) var endTime: Clock?
  /// Only with a day.
  public private(set) var repeats: TaskRepeat?

  public init(_ day: Day? = nil, _ time: Clock? = nil, to endTime: Clock? = nil, repeats: TaskRepeat? = nil) {
    self.day = day
    self.time = day == nil ? nil : time
    self.endTime = self.time == nil || endTime == time ? nil : endTime
    self.repeats = day == nil ? nil : repeats
  }
  /// A task that repeats weekly on its own day moves to the new weekday.
  public mutating func setDay(_ day: Day) {
    var repeats = repeats
    if let old = self.day, repeats?.weekdays == [old.isoWeekday] { repeats?.weekdays = [day.isoWeekday] }
    self = Schedule(day, time, to: endTime, repeats: repeats)
  }
  /// The end moves along with the start.
  public mutating func setTime(_ time: Clock?, today: Day = .today) {
    var end: Clock?
    if let old = self.time, let endTime, let time { end = Clock(minutes: (time.minutes + endTime.minutes - old.minutes + 1440) % 1440) }
    self = Schedule(day ?? today, time, to: end, repeats: repeats)
  }
  public mutating func setEnd(_ endTime: Clock?) { self = Schedule(day, time, to: endTime, repeats: repeats) }
  public mutating func setRepeat(_ repeats: TaskRepeat?, today: Day = .today) {
    self = Schedule(repeats == nil ? day : day ?? today, time, to: endTime, repeats: repeats)
  }
}

extension Day {
  /// Monday is 1 and Sunday 7.
  public var isoWeekday: Int { weekday == 0 ? 7 : weekday }
}
