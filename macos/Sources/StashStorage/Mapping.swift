import Foundation
import StashModel

// Between stored records and what the app shows. Saving starts from the stored record and only
// changes what was changed here, so everything this app doesn't show yet stays as it is.

/// A new value, unless the stored one already reads as it.
private func keep<Stored, Shown: Equatable>(_ stored: Stored?, reads: (Stored) -> Shown, as shown: Shown, or new: Stored) -> Stored {
  if let stored, reads(stored) == shown { return stored }
  return new
}

extension Notebook {
  init(_ record: NotebookRecord) {
    self.init(id: record.id, name: record.name, tint: Tint(hex: record.color), parentID: record.parentId)
  }
}
extension NotebookRecord {
  init(_ notebook: Notebook, over stored: NotebookRecord?) {
    self = stored ?? NotebookRecord(id: notebook.id, name: notebook.name, color: notebook.tint.hex, parentId: notebook.parentID)
    name = notebook.name
    color = keep(stored?.color, reads: Tint.init(hex:), as: notebook.tint, or: notebook.tint.hex)
  }
}

extension Note {
  init(_ record: NoteRecord, progress: Progress?) {
    self.init(
      id: record.id, title: record.title, notebookIDs: record.notebookIds, text: Note.oneLine(record.text), progress: progress,
      updated: Date(milliseconds: record.updated))
    (tags, status) = (record.tags, record.status.flatMap(NoteStatus.init))
    (isPinned, isQuickAccess, isTrashed) = (record.pinned, record.quickAccess, record.trashed)
  }
  /// Turns every run of spaces and line breaks into one space. By bytes, since a library has megabytes of text.
  static func oneLine(_ text: String) -> String {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(text.utf8.count)
    for byte in text.utf8 {
      if byte > 0x20 { bytes.append(byte) } else if let last = bytes.last, last != 0x20 { bytes.append(0x20) }
    }
    if bytes.last == 0x20 { bytes.removeLast() }
    return String(decoding: bytes, as: UTF8.self)
  }
}

extension Project {
  init(_ record: ProjectRecord) {
    self.init(id: record.id, name: record.name, tint: Tint(hex: record.color))
    (details, status, notebookID) = (record.description, ProjectStatus(rawValue: record.status) ?? .active, record.notebookId)
    (start, end) = (record.startDate.flatMap(Day.init), record.endDate.flatMap(Day.init))
  }
}
extension ProjectRecord {
  init(_ project: Project, over stored: ProjectRecord?, sort: Double) {
    self.init(
      id: project.id, name: project.name, description: project.details, status: project.status.rawValue, startDate: project.start?.text,
      endDate: project.end?.text, notebookId: project.notebookID,
      color: keep(stored?.color, reads: Tint.init(hex:), as: project.tint, or: project.tint.hex), sort: stored?.sort ?? sort,
      deletedAt: nil, revision: stored?.revision ?? 0)
  }
}

extension TaskItem {
  /// Nil for tasks that won't be done, which this app has no place for yet.
  init?(_ record: TaskRecord) {
    guard record.status != "cancelled" else { return nil }
    self.init(id: record.id, title: record.title, created: Date(milliseconds: record.created))
    (details, projectID, notebookID) = (record.description, record.projectId, record.notebookId)
    (priority, sort) = (Priority(rawValue: record.priority) ?? .none, record.sort)
    (tags, steps) = (record.tags ?? [], (record.checklist ?? []).map { Step(id: $0.id, title: $0.title, isDone: $0.done) })
    isStarted = record.status == "doing"
    completed = record.status == "done" ? Date(milliseconds: record.completedAt ?? record.created) : nil
    schedule = record.shown.schedule
    (reminders, workStart) = (record.reminders, record.workStart)
  }
}
extension TaskRecord {
  init(_ task: TaskItem, over stored: TaskRecord?) {
    self = stored ?? TaskRecord(
      id: task.id, title: "", description: "", status: "", projectId: nil, priority: 0, dueLinked: false, sort: 0,
      created: task.created.milliseconds, revision: 0)
    notebookId = task.projectID == nil ? task.notebookID : nil
    (title, description, projectId, priority) = (task.title, task.details, task.projectID, task.priority.rawValue)
    if task.tags != stored?.tags ?? [] { tags = task.tags }
    let steps = task.steps.map { Step(id: $0.id, title: $0.title, done: $0.isDone) }
    if steps != stored?.checklist ?? [] { checklist = steps }
    status = task.isDone ? "done" : task.isStarted ? "doing" : "todo"
    sort = task.sort ?? sort
    reminders = task.reminders
    deletedAt = nil
    // A date without room for its rule keeps the rule until one of them is changed.
    if stored?.shown.schedule != task.schedule { set(task.schedule) }
  }

  /// How the app shows the dates. `fits` is false when the stored schedule has more to it, such as several days.
  var shown: (schedule: StashModel.Schedule, fits: Bool) {
    let rule = self.repeat.map {
      TaskRepeat(
        $0.unit, every: $0.interval, on: Set($0.weekdays ?? []), monthDay: $0.monthDay, afterCompletion: $0.from == "completion")
    }
    // A deadline of its own comes first. The time set aside to work on it is not shown yet.
    if dueDate != nil || !hasLinkedSchedule {
      let shown = StashModel.Schedule(dueDate.flatMap(Day.init), dueTime.flatMap(Clock.init), repeats: rule)
      return (shown, schedule == nil)
    }
    switch schedule! {
    case .allDay(let start, let end):
      let last = Day(end)?.adding(days: -1)
      return (StashModel.Schedule(last, repeats: rule), Day(start) == last)
    case .point(let start, _):
      let start = Date(milliseconds: start)
      return (StashModel.Schedule(Day(start), Clock(start), repeats: rule), true)
    case .range(let start, let end, _):
      let isShort = end - start < 86_400_000
      let first = Date(milliseconds: start), last = Date(milliseconds: end)
      if isShort { return (StashModel.Schedule(Day(first), Clock(first), to: Clock(last), repeats: rule), true) }
      return (StashModel.Schedule(Day(Date(milliseconds: end - 1)), repeats: rule), false)
    }
  }
  /// When work on it starts, where `shown` leaves that out.
  var workStart: Date? {
    guard !shown.fits else { return nil }
    switch schedule {
    case .point(let start, _), .range(let start, _, _): return Date(milliseconds: start)
    default: return nil
    }
  }
  private var hasLinkedSchedule: Bool { schedule != nil && (dueLinked || dueDate == nil) }

  /// Stores new dates the way the current app does: a time makes a schedule, a day alone is a due date.
  private mutating func set(_ new: StashModel.Schedule) {
    let (old, fits) = shown
    self.repeat = new.repeats.map {
      Repeat(
        unit: $0.unit, interval: $0.interval, weekdays: $0.weekdays.isEmpty ? nil : $0.weekdays.sorted(), monthDay: $0.monthDay,
        from: $0.afterCompletion ? "completion" : "schedule")
    }
    if (old.day, old.time, old.endTime) == (new.day, new.time, new.endTime) { return }
    if !fits, let from = old.day, let to = new.day, new.time == nil {
      // Only the day was changed. What isn't shown moves along or stays.
      if hasLinkedSchedule { schedule = schedule!.moved(days: from.days(until: to)) } else { (dueDate, dueTime) = (to.text, nil) }
      return
    }
    (schedule, dueLinked, dueDate, dueTime) = (nil, false, new.day?.text, new.time?.text)
    guard let day = new.day, let time = new.time, let start = Date(day, time) else { return }
    let zone = TimeZone.current.identifier
    if let endTime = new.endTime {
      guard let endDay = endTime <= time ? day.adding(days: 1) : day, let end = Date(endDay, endTime) else { return }
      schedule = .range(start: start.milliseconds, end: end.milliseconds, timeZone: zone)
    } else {
      schedule = .point(start: start.milliseconds, timeZone: zone)
    }
    (dueLinked, dueDate, dueTime) = (true, nil, nil)
  }
}
extension TaskRecord.Schedule {
  fileprivate func moved(days: Int) -> Self {
    func moved(_ moment: Int64, _ zone: String) -> Int64 {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = TimeZone(identifier: zone) ?? .current
      return calendar.date(byAdding: .day, value: days, to: Date(milliseconds: moment))!.milliseconds
    }
    func moved(_ day: String) -> String { Day(day)?.adding(days: days)?.text ?? day }
    switch self {
    case .allDay(let start, let end): return .allDay(start: moved(start), end: moved(end))
    case .point(let start, let zone): return .point(start: moved(start, zone), timeZone: zone)
    case .range(let start, let end, let zone): return .range(start: moved(start, zone), end: moved(end, zone), timeZone: zone)
    }
  }
}
extension Clock {
  init?(_ date: Date) {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    self.init(hour: parts.hour!, minute: parts.minute!)
  }
}
extension Date {
  /// Nil for a time that the clocks skip on that day.
  init?(_ day: Day, _ time: Clock) {
    let parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: time.minutes / 60, minute: time.minutes % 60)
    guard let date = Calendar.current.date(from: parts), Day(date) == day, Clock(date) == time else { return nil }
    self = date
  }
}

extension Habit {
  init?(_ record: HabitRecord) {
    guard let start = Day(record.startDate) else { return nil }
    self.init(id: record.id, name: record.name, tint: Tint(hex: record.color), start: start)
    isArchived = record.archivedAt != nil
    switch record.frequency.kind {
    case "weekdays": frequency = .weekdays(Set(record.frequency.days ?? []))
    case "weekly": frequency = .weekly(record.frequency.times ?? 1)
    default: frequency = .daily
    }
  }
}
extension HabitRecord {
  init(_ habit: Habit, over stored: HabitRecord?, sort: Double) {
    let frequency =
      switch habit.frequency {
      case .daily: Frequency(kind: "daily")
      case .weekdays(let days): Frequency(kind: "weekdays", days: days.sorted())
      case .weekly(let times): Frequency(kind: "weekly", times: times)
      }
    self.init(
      id: habit.id, name: habit.name, color: keep(stored?.color, reads: Tint.init(hex:), as: habit.tint, or: habit.tint.hex),
      frequency: frequency, startDate: habit.start.text, archivedAt: habit.isArchived ? stored?.archivedAt ?? Date().milliseconds : nil,
      sort: stored?.sort ?? sort, deletedAt: nil, revision: stored?.revision ?? 0)
  }
}
