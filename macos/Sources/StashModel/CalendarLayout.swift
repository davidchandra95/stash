import Foundation

public enum CalendarView: String, CaseIterable, Identifiable, Sendable {
  case day, week, month
  public var id: Self { self }
  public var label: String { rawValue.capitalized }

  /// Every day shown. Months keep whole weeks, so they can start and end in other months.
  public func days(around date: Day, firstWeekday: Int) -> [Day] {
    switch self {
    case .day: return [date]
    case .week: return date.startOfWeek(firstWeekday).following(7)
    case .month:
      let first = date.firstOfMonth.startOfWeek(firstWeekday)
      let last = Day(date.year, date.month, Day.length(date.year, date.month))!.startOfWeek(firstWeekday)
      return first.following(first.days(until: last) + 7)
    }
  }
  public func shifted(_ date: Day, by amount: Int, firstWeekday: Int) -> Day {
    switch self {
    case .day: date.adding(days: amount) ?? date
    case .week: date.startOfWeek(firstWeekday).adding(days: amount * 7) ?? date
    case .month: date.firstOfMonth.adding(months: amount) ?? date
    }
  }
}

extension Day {
  public var firstOfMonth: Day { Day(year, month, 1)! }
  /// 0 for weeks that start on Sunday, 1 for Monday.
  public func startOfWeek(_ firstWeekday: Int) -> Day { adding(days: -((weekday - firstWeekday + 7) % 7)) ?? self }
  public func following(_ count: Int) -> [Day] { (0..<count).compactMap { adding(days: $0) } }
}

/// The part of a task with a time that falls on one day.
public struct TimeBlock: Identifiable, Equatable, Sendable {
  public let task: TaskItem
  public let day: Day
  /// Minutes from midnight. Short tasks get enough room to read.
  public let start: Int, end: Int
  /// Tasks at the same time stand next to each other in lanes.
  public fileprivate(set) var lane = 0, lanes = 1
  public var id: String { "\(task.id) \(day.text)" }
  /// Whether the task began the day before.
  public var isContinued: Bool { day != task.due }
  public func isPast(_ today: Day, minute: Int) -> Bool { day < today || day == today && end <= minute }
}

public enum CalendarLayout {
  public static let snap = 15

  public static func blocks(_ tasks: [TaskItem], on day: Day, minimumMinutes: Int = 15) -> [TimeBlock] {
    let yesterday = day.adding(days: -1)
    var blocks = tasks.compactMap { task -> TimeBlock? in
      guard let due = task.due, let time = task.time, due == day || due == yesterday else { return nil }
      let start = due == day ? time.minutes : 0
      let end = time.minutes + (task.length ?? 1) - (due == day ? 0 : 1440)
      guard end > 0 else { return nil }
      // Without an end a task fills half an hour.
      let shown = task.length == nil && due == day ? start + 30 : end
      return TimeBlock(task: task, day: day, start: start, end: min(1440, max(start + minimumMinutes, shown)))
    }
    blocks.sort { a, b in
      a.start != b.start ? a.start < b.start : a.end != b.end ? a.end > b.end : a.task.id < b.task.id
    }
    // Tasks that touch each other, directly or through others, share the width.
    var first = 0, ends: [Int] = []
    func finish(_ last: Int) { for index in first..<last { blocks[index].lanes = ends.count } }
    for index in blocks.indices {
      if blocks[index].start >= ends.max() ?? -1 {
        finish(index)
        (first, ends) = (index, [])
      }
      let lane = ends.firstIndex { $0 <= blocks[index].start } ?? ends.count
      if lane == ends.count { ends.append(0) }
      ends[lane] = blocks[index].end
      blocks[index].lane = lane
    }
    finish(blocks.count)
    return blocks
  }

  /// Where a dragged block's top lands. A move of less than half a step keeps the exact time, so changing
  /// only the day never changes the time.
  public static func snappedTop(of block: TimeBlock, grab: Double, pointer: Double) -> Int {
    let next = pointer - grab
    if abs(next - Double(block.start)) < Double(snap) / 2 { return block.start }
    return max(0, min(1440 - snap, snapped(next)))
  }
  public static func snapped(_ minute: Double) -> Int { Int((minute / Double(snap)).rounded()) * snap }

  /// The start of a task whose block moves to another place, also when it is held by its part after midnight.
  public static func start(of block: TimeBlock, movedTo day: Day, top: Int) -> (day: Day, minute: Int) {
    let minute = block.task.time!.minutes + top - block.start
    let from = block.isContinued ? minute - 1440 : minute
    let shift = Int((Double(from) / 1440).rounded(.down))
    return (day.adding(days: shift) ?? day, from - shift * 1440)
  }
}

/// Where a task lands on the calendar.
public enum CalendarDrop: Equatable, Sendable {
  /// Another day, at the same time.
  case day(Day)
  case allDay(Day)
  case time(Day, minute: Int)
  /// Ends this many minutes after it starts.
  case length(Int)
}
extension TaskItem {
  /// Minutes until the end, which can be past midnight. Nil without an end.
  public var length: Int? {
    guard let time, let endTime else { return nil }
    let minutes = endTime.minutes - time.minutes
    return minutes > 0 ? minutes : minutes + 1440
  }
  public mutating func apply(_ drop: CalendarDrop) {
    let length = length
    func end(_ minutes: Int?) -> Clock? {
      guard let minutes, let time else { return nil }
      return Clock(minutes: (time.minutes + min(1440, max(CalendarLayout.snap, minutes))) % 1440)
    }
    switch drop {
    case .day(let day): due = day
    case .allDay(let day): (due, time, endTime) = (day, nil, nil)
    case .time(let day, let minute):
      (due, time) = (day, Clock(minutes: minute))
      endTime = end(length)
    case .length(let minutes): endTime = end(minutes)
    }
  }
}
