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
    (rootID, relativePath) = (record.rootId, record.relativePath)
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
    (isLinked, linkedPath, fileUnavailable) = (record.source != nil, record.source?.relativePath, record.source?.unavailable)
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
  /// Leave unknown statuses untouched if a newer client adds one.
  init?(_ record: TaskRecord) {
    guard let status = TaskStage(rawValue: record.status) else { return nil }
    self.init(id: record.id, title: record.title, created: Date(milliseconds: record.created))
    (details, projectID, notebookID) = (record.description, record.projectId, record.notebookId)
    (priority, sort) = (Priority(rawValue: record.priority) ?? .none, record.sort)
    (tags, steps) = (record.tags ?? [], (record.checklist ?? []).map { Step(id: $0.id, title: $0.title, isDone: $0.done) })
    if status == .done { completed = Date(milliseconds: record.completedAt ?? record.created) }
    else { stage = status }
    schedule = record.shown.schedule
    (reminders, work) = (record.reminders, record.work)
    if record.schedule == nil, time != nil { floatingTime = true }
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
    status = task.stage.rawValue
    sort = task.sort ?? sort
    reminders = task.reminders
    deletedAt = nil
    // A date without room for its rule keeps the rule until one of them is changed.
    if stored?.shown.schedule != task.schedule { set(task.schedule) }
    if let work = task.work {
      guard stored?.work != work || stored?.shown.schedule != task.schedule else { return }
      switch work.period {
      case .allDay(let first, let last):
        schedule = .allDay(start: first.text, end: last.adding(days: 1)!.text)
      case .timed(let start, let end, let zone):
        if let end { schedule = .range(start: start.milliseconds, end: end.milliseconds, timeZone: zone) }
        else { schedule = .point(start: start.milliseconds, timeZone: zone) }
      }
      dueLinked = work.linked
      dueDate = work.linked ? nil : task.due?.text
      dueTime = work.linked ? nil : task.time?.text
    } else if stored?.work != nil && task.time == nil {
      (schedule, dueLinked, dueDate, dueTime) = (nil, false, task.due?.text, nil)
    }
  }

  /// How the app shows the dates. `fits` is false when the stored schedule has more to it, such as several days.
  var shown: (schedule: StashModel.Schedule, fits: Bool) {
    let rule = self.repeat.map {
      TaskRepeat(
        $0.unit, every: $0.interval, on: Set($0.weekdays ?? []), monthDay: $0.monthDay, afterCompletion: $0.from == "completion")
    }
    // A separate deadline stays in the date picker. Work is shown alongside it.
    if !dueLinked || schedule == nil {
      let shown = StashModel.Schedule(dueDate.flatMap(Day.init), dueTime.flatMap(Clock.init), repeats: rule)
      return (shown, schedule == nil)
    }
    switch schedule! {
    case .allDay(let start, let end):
      let last = Day(end)?.adding(days: -1)
      return (StashModel.Schedule(last, repeats: rule), Day(start) == last)
    case .point(let start, let zone):
      let point = CalendarWork(.timed(Date(milliseconds: start), nil, zone: zone), linked: true)
      if var compact = point.compactSchedule {
        compact.setRepeat(rule)
        return (compact, true)
      }
      return (StashModel.Schedule(point.last, repeats: rule), false)
    case .range(let start, let end, let zone):
      let range = CalendarWork(.timed(Date(milliseconds: start), Date(milliseconds: end), zone: zone), linked: true)
      if var compact = range.compactSchedule {
        compact.setRepeat(rule)
        return (compact, true)
      }
      return (StashModel.Schedule(range.last, repeats: rule), false)
    }
  }
  var work: CalendarWork? {
    switch schedule {
    case .allDay(let start, let end):
      guard let first = Day(start), let last = Day(end)?.adding(days: -1), first <= last else { return nil }
      return CalendarWork(.allDay(first, last), linked: dueLinked)
    case .point(let start, let zone) where !shown.fits:
      return CalendarWork(.timed(Date(milliseconds: start), nil, zone: zone), linked: dueLinked)
    case .range(let start, let end, let zone) where !shown.fits:
      return CalendarWork(.timed(Date(milliseconds: start), Date(milliseconds: end), zone: zone), linked: dueLinked)
    default: return nil
    }
  }

  /// Stores new dates the way the current app does: a time makes a schedule, a day alone is a due date.
  private mutating func set(_ new: StashModel.Schedule) {
    let old = shown.schedule
    self.repeat = new.repeats.map {
      Repeat(
        unit: $0.unit, interval: $0.interval, weekdays: $0.weekdays.isEmpty ? nil : $0.weekdays.sorted(), monthDay: $0.monthDay,
        from: $0.afterCompletion ? "completion" : "schedule")
    }
    if (old.day, old.time, old.endTime) == (new.day, new.time, new.endTime) { return }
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
