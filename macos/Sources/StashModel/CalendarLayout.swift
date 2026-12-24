import Foundation

public enum CalendarView: String, CaseIterable, Identifiable, Sendable {
  case day, week, month, year, agenda, days, weeks
  public var id: Self { self }
  public var label: String { rawValue.capitalized }

  /// Every day shown. Months keep whole weeks, so they can start and end in other months.
  public func days(around date: Day, firstWeekday: Int, dayCount: Int = 5, weekCount: Int = 2) -> [Day] {
    switch self {
    case .day: return [date]
    case .days: return date.following(dayCount)
    case .week: return date.startOfWeek(firstWeekday).following(7)
    case .weeks: return date.startOfWeek(firstWeekday).following(7 * weekCount)
    case .agenda: return date.following(30)
    case .year:
      let first = Day(date.year, 1, 1)!
      return first.following(first.days(until: Day(date.year, 12, 31)!) + 1)
    case .month:
      let first = date.firstOfMonth.startOfWeek(firstWeekday)
      let last = Day(date.year, date.month, Day.length(date.year, date.month))!.startOfWeek(firstWeekday)
      return first.following(first.days(until: last) + 7)
    }
  }
  public func shifted(_ date: Day, by amount: Int, firstWeekday: Int, dayCount: Int = 5, weekCount: Int = 2) -> Day {
    switch self {
    case .day: date.adding(days: amount) ?? date
    case .week: date.startOfWeek(firstWeekday).adding(days: amount * 7) ?? date
    case .days: date.adding(days: amount * dayCount) ?? date
    case .weeks: date.startOfWeek(firstWeekday).adding(days: amount * 7 * weekCount) ?? date
    case .agenda: date.adding(days: amount * 30) ?? date
    case .year: Day(date.year + amount, 1, 1) ?? date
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
  /// The exact end of the segment, before adding room for text. Nil for a point.
  public let until: Int?
  public var startsHere: Bool { !isContinued && until != nil }
  public var endsHere: Bool {
    task.work.map { $0.last == day } ?? (isContinued || start + (task.length ?? 0) <= 1440)
  }
  public var timeLabel: String {
    let from = Clock(minutes: start)!.label
    guard let until else { return from }
    return from + " to " + (until == 1440 ? "24:00" : Clock(minutes: until)!.label)
  }
  /// Tasks at the same time stand next to each other in lanes.
  public fileprivate(set) var lane = 0, lanes = 1
  public var id: String { "\(task.id) \(day.text)" }
  /// Whether the task began the day before.
  public var isContinued: Bool { day != (task.work?.first ?? task.due) }
  public func isPast(_ today: Day, minute: Int) -> Bool { day < today || day == today && (until ?? end) <= minute }
}

public enum CalendarLayout {
  public static let snap = 15

  /// One visible stretch of all-day work, or a single deadline. Dates outside
  /// this view are clipped without changing the task or creating extra handles.
  public struct AllDayBar: Identifiable, Equatable, Sendable {
    public let task: TaskItem
    public let column: Int, span: Int, row: Int
    public var id: String { "\(task.id) \(column)" }
  }

  public static func allDayBars(_ entries: [Day: [TaskItem]], days: [Day]) -> [AllDayBar] {
    var bars: [AllDayBar] = []
    // The first column available in each row. Once a bar occupies a row,
    // none of the following tasks starting in this column can use it.
    var free: [Int] = []
    for (column, day) in days.enumerated() {
      var row = 0
      for task in entries[day] ?? [] where task.calendarTime(on: day) == nil {
        var span = 1
        if let work = task.work, work.covers(day) {
          guard column == 0 || work.first == day else { continue }
          span = min(days.count - column, day.days(until: work.last) + 1)
        }
        while row < free.count, free[row] > column { row += 1 }
        if row == free.count { free.append(0) }
        free[row] = column + span
        bars.append(AllDayBar(task: task, column: column, span: span, row: row))
        row += 1
      }
    }
    return bars
  }

  /// Index only the visible slice of each period, including overnight continuations.
  public static func entries(_ tasks: [TaskItem], days: [Day], showsDone: Bool) -> [Day: [TaskItem]] {
    guard let first = days.first, let last = days.last else { return [:] }
    var result: [Day: [TaskItem]] = [:]
    for task in tasks where showsDone || !task.isDone {
      if let work = task.work {
        let from = max(first, work.first), to = min(last, work.last)
        if from <= to {
          for day in from.following(from.days(until: to) + 1) { result[day, default: []].append(task) }
        }
        if work.linked || task.due.map(work.covers) == true { continue }
      }
      guard let due = task.due else { continue }
      if (first...last).contains(due) { result[due, default: []].append(task) }
      if task.work == nil, let time = task.time, time.minutes + (task.length ?? 0) > 1440,
        let next = due.adding(days: 1), (first...last).contains(next) {
        result[next, default: []].append(task)
      }
    }
    return result
  }

  public static func blocks(_ tasks: [TaskItem], on day: Day, minimumMinutes: Int = 15) -> [TimeBlock] {
    let yesterday = day.adding(days: -1)
    var blocks = tasks.compactMap { task -> TimeBlock? in
      if let work = task.work {
        guard work.covers(day), case .timed(let from, let to, _) = work.period else { return nil }
        let start = day == work.first ? Clock(from)!.minutes : 0
        let end = to.map { Day($0) == day ? Clock($0)!.minutes : 1440 } ?? (start + 30)
        return TimeBlock(task: task, day: day, start: start, end: min(1440, max(start + minimumMinutes, end)), until: to == nil ? nil : end)
      }
      guard let due = task.due, let time = task.time, due == day || due == yesterday else { return nil }
      let start = due == day ? time.minutes : 0
      let end = time.minutes + (task.length ?? 1) - (due == day ? 0 : 1440)
      guard end > 0 else { return nil }
      // Without an end a task fills half an hour.
      let shown = task.length == nil && due == day ? start + 30 : end
      return TimeBlock(task: task, day: day, start: start, end: min(1440, max(start + minimumMinutes, shown)),
                       until: task.length == nil ? nil : min(1440, end))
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
    let start = block.task.workStart.flatMap(Clock.init) ?? block.task.time!
    let first = block.task.work?.first ?? block.task.due!
    let from = start.minutes + top - block.start + block.day.days(until: first) * 1440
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
