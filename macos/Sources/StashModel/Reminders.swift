import Foundation

/// Reminders are minutes before a task's moment. The rules are those of the current app: documents/TASK_REMINDERS.md.
public enum Reminders {
  /// For one task.
  public static let most = 5
  /// Tasks without a time remind at this one.
  public static let morning = Clock(hour: 9, minute: 0)!
  /// macOS keeps no more notifications waiting than this.
  public static let mostPending = 64
  /// How far back the list of reminders goes.
  static let recentDays = 7

  /// What can be chosen, along with what a task has already.
  public static func choices(isTimed: Bool, with chosen: [Int] = []) -> [Int] {
    Set((isTimed ? [0, 5, 10, 15, 30, 60, 120, 1440, 2880, 10_080] : [0, 1440, 2880, 10_080]) + chosen).sorted()
  }
  /// "When it starts", "10 min before" or "1 day before".
  public static func label(_ minutes: Int, isTimed: Bool) -> String {
    minutes == 0 ? (isTimed ? "When it starts" : "On the day, 9:00") : "\(length(minutes)) before"
  }
  /// "2 reminders" for several, "Off" for none.
  public static func summary(_ reminders: [Int], isTimed: Bool) -> String {
    switch reminders.count {
    case 0: "Off"
    case 1: label(reminders[0], isTimed: isTimed)
    default: "\(reminders.count) reminders"
    }
  }
  static func message(_ minutes: Int, isTimed: Bool) -> String {
    if minutes == 0 { return isTimed ? "Starts now" : "Due today" }
    return "\(isTimed ? "Starts" : "Due") in \(length(minutes))"
  }
  static func length(_ minutes: Int) -> String {
    for (size, unit) in [(10_080, "week"), (1440, "day"), (60, "hour")] where minutes % size == 0 {
      return "\(minutes / size) \(unit)\(minutes == size ? "" : "s")"
    }
    return "\(minutes) min"
  }
}

extension TaskItem {
  /// Whether its reminders count back from a time, not from the morning of its day.
  public var isTimed: Bool { workStart != nil || time != nil }
  /// What its reminders count back from. Nil without a date.
  public var moment: Date? {
    if let workStart { return workStart }
    return due.flatMap { day in
      let time = time ?? Reminders.morning
      // A time that the clocks skip becomes the next one there is.
      return Foundation.Calendar.current.date(
        from: DateComponents(year: day.year, month: day.month, day: day.day, hour: time.minutes / 60, minute: time.minutes % 60))
    }
  }
  /// Its own reminders or else the usual ones, the latest first.
  public func reminderMinutes(_ defaults: ReminderDefaults) -> [Int] {
    reminders?.sorted() ?? (isTimed ? defaults.timed : defaults.allDay).map { [$0] } ?? []
  }
}

/// A notification that waits for its time.
public struct PendingReminder: Identifiable, Equatable, Sendable {
  public let id: String, taskID: String, title: String, message: String, date: Date
  /// The task's moment in milliseconds. The id changes with it, so a moved task can't remind at its old time.
  let moment: Int64
  let isSnooze: Bool
  /// Whether it comes some time before the task.
  public var isAhead: Bool { !isSnooze && Int64((date.timeIntervalSince1970 * 1000).rounded()) < moment }
  private static let task = "stash.task.", snooze = "stash.snooze."

  init(_ task: TaskItem, _ minutes: Int, _ moment: Date) {
    let milliseconds = Int64((moment.timeIntervalSince1970 * 1000).rounded())
    id = "\(Self.task)\(task.id).\(minutes).\(milliseconds)"
    (taskID, title, message) = (task.id, task.title, Reminders.message(minutes, isTimed: task.isTimed))
    (self.moment, isSnooze) = (milliseconds, false)
    // Exactly as it is read back from the id.
    date = Date(timeIntervalSince1970: Double(milliseconds - Int64(minutes) * 60_000) / 1000)
  }
  /// Reads one that the system holds. Nil for anything else.
  public init?(id: String, title: String, message: String) {
    let isSnooze = id.hasPrefix(Self.snooze)
    guard isSnooze || id.hasPrefix(Self.task) else { return nil }
    let parts = id.dropFirst(isSnooze ? Self.snooze.count : Self.task.count).split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, !parts[0].isEmpty, let first = Int64(parts[1]), let last = Int64(parts[2]) else { return nil }
    (self.id, taskID, self.title, self.message, self.isSnooze) = (id, String(parts[0]), title, message, isSnooze)
    moment = isSnooze ? first : last
    date = Date(timeIntervalSince1970: Double(isSnooze ? last : last - first * 60_000) / 1000)
  }
  /// The same reminder once more, some minutes from now.
  public func snoozed(minutes: Int, now: Date = Date()) -> PendingReminder {
    let until = Int64((now.timeIntervalSince1970 * 1000).rounded()) + Int64(minutes) * 60_000
    return PendingReminder(id: "\(Self.snooze)\(taskID).\(moment).\(until)", title: title, message: message)!
  }
}

/// A reminder whose time has passed, for a task that is still open.
public struct PastReminder: Identifiable, Equatable, Sendable {
  public let reminder: PendingReminder
  public var id: String { reminder.id }
  public var date: Date { reminder.date }
}

/// Works out from the tasks what should remind and when. The system keeps what waits, so nothing is stored.
public struct ReminderPlan {
  private let open: [String: TaskItem]
  private let all: [PendingReminder]
  private let defaults: ReminderDefaults
  private let now: Date

  public init(_ tasks: [TaskItem], _ defaults: ReminderDefaults, now: Date = Date()) {
    let open = tasks.filter { !$0.isDone && ($0.due != nil || $0.workStart != nil) }
    self.open = Dictionary(open.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    all = open.flatMap { task in
      task.moment.map { moment in task.reminderMinutes(defaults).map { PendingReminder(task, $0, moment) } } ?? []
    }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    (self.defaults, self.now) = (defaults, now)
  }
  /// The soonest first.
  public var upcoming: [PendingReminder] { all.filter { $0.date > now } }
  /// The last first. It shows what was due, whether or not a notification appeared.
  public var recent: [PastReminder] {
    let since = now.addingTimeInterval(Double(-Reminders.recentDays * 86_400))
    return all.filter { $0.date <= now && $0.date > since }.reversed().map(PastReminder.init)
  }
  /// A snooze ends when its task is finished or moved, or its reminders are turned off.
  func isCurrent(_ snooze: PendingReminder) -> Bool {
    guard let task = open[snooze.taskID], let moment = task.moment, !task.reminderMinutes(defaults).isEmpty else { return false }
    return Int64((moment.timeIntervalSince1970 * 1000).rounded()) == snooze.moment
  }
  /// What has to change so that the system holds the right notifications.
  public func changes(to pending: [PendingReminder]) -> (add: [PendingReminder], remove: [String], snoozes: [PendingReminder]) {
    let snoozes = pending.filter { $0.isSnooze && isCurrent($0) }
    let wanted = upcoming.prefix(max(0, Reminders.mostPending - snoozes.count))
    // One that is just being delivered stays.
    let kept = Set(wanted.map(\.id)).union(snoozes.map(\.id)).union(all.filter { $0.date <= now }.map(\.id))
    let held = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return (wanted.filter { held[$0.id] != $0 }, pending.map(\.id).filter { !kept.contains($0) }, snoozes.sorted { $0.date < $1.date })
  }
}
