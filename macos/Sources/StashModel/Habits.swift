import Foundation

/// How often a habit is meant to happen.
public enum HabitFrequency: Equatable, Sendable {
  case daily
  /// Monday is 1 and Sunday 7. Never empty.
  case weekdays(Set<Int>)
  /// On any days, 1 to 7 of them.
  case weekly(Int)

  public var label: String {
    switch self {
    case .daily: "Every day"
    case .weekdays([1, 2, 3, 4, 5]): "Weekdays"
    case .weekdays([6, 7]): "Weekends"
    case .weekdays(let days): days.sorted().map { TaskRepeat.weekdayNames[$0 - 1] }.joined(separator: ", ")
    case .weekly(1): "Once a week"
    case .weekly(let times): "\(times) times a week"
    }
  }
}

public struct Habit: Identifiable, Equatable, Sendable {
  public static let maxName = 200, maxNote = 2000
  public let id: String
  public var name: String
  public var tint: Tint
  public var frequency = HabitFrequency.daily
  /// Days before it can't be checked off and don't count.
  public var start: Day
  public var isArchived = false

  /// The backend counts Unicode scalars. Stop before splitting an emoji or accented letter.
  public static func limited(_ text: String, to limit: Int) -> String {
    var remaining = limit
    return String(text.prefix { character in
      remaining -= character.unicodeScalars.count
      return remaining >= 0
    })
  }

  public init(id: String = newID(), name: String, tint: Tint, start: Day = .today) {
    (self.id, self.name, self.tint, self.start) = (id, name, tint, start)
  }
  /// Whether a day expects it. One for a number of times a week can be done on any day.
  public func isDue(_ day: Day) -> Bool {
    guard day >= start else { return false }
    if case .weekdays(let days) = frequency { return days.contains(day.isoWeekday) }
    return true
  }
}

/// What happened with a habit on one day.
public struct CheckIn: Equatable, Sendable {
  public var isDone = false
  public var note = ""
  public init(isDone: Bool = false, note: String = "") { (self.isDone, self.note) = (isDone, note) }
  public var hasNote: Bool { !note.allSatisfy(\.isWhitespace) }
}

/// Streaks count the due days in a row, or the weeks that had enough. Today, or this week, adds to a streak
/// once it is done and doesn't break it before it is over.
public struct HabitStats: Equatable, Sendable {
  public enum Unit: String, Sendable { case day, week }
  public var unit = Unit.day
  public var current = 0
  public var best = 0
  /// Every check-in so far.
  public var total = 0
  public var thisWeek = 0

  public init(_ habit: Habit, _ checkIns: [Day: CheckIn], today: Day = .today) {
    let done = Set(checkIns.lazy.filter { $0.value.isDone && $0.key >= habit.start && $0.key <= today }.map(\.key))
    total = done.count
    let monday = today.startOfWeek(1)
    thisWeek = done.count { $0 >= monday }
    guard habit.start <= today else { return }

    var run = 0
    if case .weekly(let times) = habit.frequency {
      unit = .week
      var weeks: [Day: Int] = [:]
      for day in done { weeks[day.startOfWeek(1), default: 0] += 1 }
      for week in sequence(first: habit.start.startOfWeek(1), next: { $0.adding(days: 7) }).prefix(while: { $0 <= monday }) {
        count(weeks[week, default: 0] >= times, isOpen: week == monday)
      }
    } else {
      for day in sequence(first: habit.start, next: { $0.adding(days: 1) }).prefix(while: { $0 <= today }) where habit.isDue(day) {
        count(done.contains(day), isOpen: day == today)
      }
    }
    current = run

    func count(_ isDone: Bool, isOpen: Bool) {
      if isDone { run += 1 } else if !isOpen { run = 0 }
      best = max(best, run)
    }
  }
  public static func label(_ count: Int, _ unit: Unit) -> String { "\(count) \(unit.rawValue)\(count == 1 ? "" : "s")" }
}
