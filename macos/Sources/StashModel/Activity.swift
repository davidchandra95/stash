import Foundation

public enum ActivitySource: String, CaseIterable, Identifiable, Sendable {
  case all, notes, tasks, habits
  public var id: Self { self }
  public var label: String { rawValue.capitalized }
}

/// What was done on each day: notes edited, tasks completed and habits checked off.
public struct Activity: Equatable, Sendable {
  public struct Counts: Equatable, Sendable {
    public var notes = 0, tasks = 0, habits = 0
    public init(notes: Int = 0, tasks: Int = 0, habits: Int = 0) { (self.notes, self.tasks, self.habits) = (notes, tasks, habits) }
    public func count(_ source: ActivitySource) -> Int {
      switch source {
      case .all: notes + tasks + habits
      case .notes: notes
      case .tasks: tasks
      case .habits: habits
      }
    }
  }
  public var days: [Day: Counts] = [:]
  public init() {}
  public func count(_ day: Day, _ source: ActivitySource) -> Int { days[day]?.count(source) ?? 0 }

  /// "3 notes edited, 2 tasks completed".
  public func describe(_ day: Day, _ source: ActivitySource) -> String {
    let counts = days[day] ?? Counts()
    func part(_ kind: ActivitySource, _ thing: String, _ verb: String) -> String? {
      let count = counts.count(kind)
      return count > 0 && (source == .all || source == kind) ? "\(count) \(thing)\(count == 1 ? "" : "s") \(verb)" : nil
    }
    let parts = [part(.notes, "note", "edited"), part(.tasks, "task", "completed"), part(.habits, "habit", "checked off")]
    return parts.contains { $0 != nil } ? parts.compactMap { $0 }.joined(separator: ", ") : "Nothing yet"
  }
}

/// The last weeks as a grid, each a column that starts on Monday.
public struct ActivityGrid: Equatable, Sendable {
  public let first: Day
  /// One for every day up to today: 0 for nothing, then 1 to 4 from light to dark.
  public let levels: [Int]
  /// Where each month starts.
  public let months: [(week: Int, name: String)]
  public static func == (a: Self, b: Self) -> Bool { a.first == b.first && a.levels == b.levels }

  public init(_ activity: Activity, _ source: ActivitySource, weeks: Int, today: Day = .today) {
    let monday = today.startOfWeek(1)
    let first = monday.adding(days: -7 * (max(1, weeks) - 1)) ?? monday
    let counts = first.following(first.days(until: today) + 1).map { activity.count($0, source) }
    // Quarters of the busy days, so one heavy day doesn't wash out the rest. The busiest is always the darkest.
    let sorted = counts.filter { $0 > 0 }.sorted(), top = sorted.last ?? 0
    let cuts = sorted.isEmpty ? [] : [0.25, 0.5, 0.75].map { sorted[max(0, Int((Double(sorted.count) * $0).rounded(.up)) - 1)] }
    self.first = first
    levels = counts.map { count in count == 0 ? 0 : count == top ? 4 : 1 + cuts.count { count > $0 } }

    var months: [(week: Int, name: String)] = [], last = 0
    for week in 0..<max(1, weeks) {
      guard let day = first.adding(days: week * 7), day.month != last else { continue }
      last = day.month
      months.append((week, Day.format(day, "MMM")))
    }
    // The first month may have no room for its name.
    if months.count > 1, months[1].week < 3 { months.removeFirst() }
    self.months = months
  }
  public func day(week: Int, weekday: Int) -> Day? {
    let index = week * 7 + weekday
    return (0..<7).contains(weekday) && levels.indices.contains(index) ? first.adding(days: index) : nil
  }
}

public struct ActivityStats: Equatable, Sendable {
  /// Active days in a row, up to today or yesterday.
  public var current = 0
  public var longest = 0
  /// In the last year.
  public var activeDays = 0
  public var busiest: (day: Day, count: Int)?
  public static func == (a: Self, b: Self) -> Bool {
    (a.current, a.longest, a.activeDays) == (b.current, b.longest, b.activeDays) && a.busiest?.day == b.busiest?.day && a.busiest?.count == b.busiest?.count
  }

  public init(_ activity: Activity, _ source: ActivitySource, today: Day = .today) {
    let year = today.adding(days: -364) ?? today
    var run = 0, previous: Day?
    for day in activity.days.keys.filter({ $0 <= today && activity.count($0, source) > 0 }).sorted() {
      run = previous?.adding(days: 1) == day ? run + 1 : 1
      longest = max(longest, run)
      previous = day
      guard day >= year else { continue }
      activeDays += 1
      let count = activity.count(day, source)
      if count > busiest?.count ?? 0 { busiest = (day, count) }
    }
    if let previous, previous.days(until: today) <= 1 { current = run }
  }
}
