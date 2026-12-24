import Foundation
import StashDocument
import StashModel

/// Most settings are kept under the names and values of the current app, so a library means the same to both.
/// The rest is this app's own.
extension Preferences {
  private static let own = "native"

  init(_ json: JSONValue) {
    self.init()
    shortcuts = json["shortcuts"]?.object?.compactMapValues { value in
      value == .null ? "" : value.string
    } ?? [:]
    mode = json["colorMode"]?.string.flatMap(Mode.init(rawValue:)) ?? mode
    accent = json["accent"]?.string.flatMap(Self.accent) ?? accent
    isCompact = json["density"]?.string == "compact"
    showsCounts = json["sidebarCounts"]?.bool ?? showsCounts
    hasMotion = json["animationsEnabled"]?.bool ?? hasMotion
    showsMenuBarIcon = json["showMenuBarIcon"]?.bool ?? showsMenuBarIcon

    switch json["noteFont"]?.string {
    case "georgia", "palatino": noteFont = .serif
    case "sf-mono", "menlo", "monaco", "courier": noteFont = .mono
    default: break
    }
    if let size = json["size"]?.int { textSize = size < 16 ? .small : size > 17 ? .large : .medium }
    if let width = json["width"]?.int { writingWidth = width < 75 ? .narrow : width > 90 ? .wide : .normal }
    if let spacing = json["lineSpacing"]?.double { lineSpacing = spacing < 1.55 ? .tight : spacing > 1.75 ? .airy : .normal }
    checksSpelling = json["spellcheck"]?.bool ?? checksSpelling
    alwaysShowsToolbar = json["showFormattingToolbar"]?.bool ?? alwaysShowsToolbar
    isTypewriter = json["typewriterScroll"]?.bool ?? isTypewriter

    noteNotebookID = json["defaultNotebookId"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    noteStatus = json["defaultNoteStatus"]?.string.flatMap(NoteStatus.init)
    newTasks.priority = json["defaultTaskPriority"]?.int.flatMap(Priority.init) ?? .none
    if json["defaultTaskDateMode"]?.string == "range" { newTasks.length = json["defaultTaskDuration"]?.int ?? 60 }
    // Null is no reminder, and nothing at all is the default.
    if let timed = json["defaultTaskTimedReminder"] { reminders.timed = timed.int }
    if let allDay = json["defaultTaskAllDayReminder"] { reminders.allDay = allDay.int }

    for filter in (json["taskFilters"]?.array ?? []).compactMap(TaskFilter.init) where filters.count < TaskFilter.limit {
      if !filters.contains(where: { $0.id == filter.id }) { filters.append(filter) }
    }

    let own = json[Self.own]
    paperAccent = own?["paperAccent"]?.string.flatMap(Accent.init(rawValue:)) ?? paperAccent
    paperNoteFont = own?["paperNoteFont"]?.string.flatMap(NoteFont.init(rawValue:)) ?? paperNoteFont
    startsWithLastNote = own?["startsWithLastNote"]?.bool ?? startsWithLastNote
    lastNoteID = own?["lastNoteId"]?.string
    usesMarkdownShortcuts = own?["markdownShortcuts"]?.bool ?? usesMarkdownShortcuts
    remindersSeen = own?["remindersSeen"]?.int.map { Date(milliseconds: Int64($0)) }
    if let day = own?["firstWeekday"]?.int, day == 0 || day == 1 { calendar.firstWeekday = day }
    if let height = own?["hourHeight"]?.int, (30...120).contains(height) { calendar.hourHeight = height }
    calendar.view = own?["calendarView"]?.string.flatMap(CalendarView.init(rawValue:)) ?? .week
    if let days = own?["calendarDays"]?.int, (2...14).contains(days) { calendar.dayCount = days }
    if let weeks = own?["calendarWeeks"]?.int, (2...8).contains(weeks) { calendar.weekCount = weeks }
    calendar.showsDone = own?["showsDoneInCalendar"]?.bool ?? calendar.showsDone
    if let name = own?["calendarZone"]?.string, CalendarClock.named(name) != nil { calendar.displayZone = name }
    calendar.hours = CalendarHours(first: own?["firstHour"]?.int ?? 0, last: own?["lastHour"]?.int ?? 24)
    calendar.split.isOpen = own?["calendarSplit"]?.bool ?? false
    if let width = own?["calendarSplitWidth"]?.int, (320...840).contains(width) { calendar.split.width = width }
    calendar.split.view = own?["calendarSplitView"]?.string.flatMap(CalendarView.init(rawValue:)) ?? .day
    if let days = own?["calendarSplitDays"]?.int, (2...14).contains(days) { calendar.split.dayCount = days }
    if let weeks = own?["calendarSplitWeeks"]?.int, (2...8).contains(weeks) { calendar.split.weekCount = weeks }
  }
  private static func accent(_ name: String) -> Accent? {
    switch name {
    case "blue": .blue
    case "purple", "indigo": .violet
    case "teal", "green": .teal
    case "orange", "red": .coral
    case "pink": .pink
    default: nil
    }
  }

  /// Changes only what is different from what is there, so a value this app can't show stays as it is.
  func written(over json: JSONValue) -> JSONValue {
    let old = Preferences(json)
    var all = json.object ?? [:], own = all[Self.own]?.object ?? [:]
    func set<Value: Equatable>(_ key: String, _ value: KeyPath<Preferences, Value>, in object: inout [String: JSONValue], _ json: (Value) -> JSONValue) {
      if self[keyPath: value] != old[keyPath: value] { object[key] = json(self[keyPath: value]) }
    }
    if shortcuts != old.shortcuts {
      var bindings = all["shortcuts"]?.object ?? [:]
      for id in Set(shortcuts.keys).union(old.shortcuts.keys) where shortcuts[id] != old.shortcuts[id] {
        bindings[id] = shortcuts[id].map { $0.isEmpty ? .null : .string($0) }
      }
      all["shortcuts"] = .object(bindings)
    }
    set("colorMode", \.mode, in: &all) { .string($0.rawValue) }
    set("accent", \.accent, in: &all) { .string([.blue: "blue", .violet: "purple", .teal: "teal", .coral: "orange", .pink: "pink"][$0]!) }
    set("density", \.isCompact, in: &all) { .string($0 ? "compact" : "default") }
    set("sidebarCounts", \.showsCounts, in: &all) { .bool($0) }
    set("animationsEnabled", \.hasMotion, in: &all) { .bool($0) }
    set("showMenuBarIcon", \.showsMenuBarIcon, in: &all) { .bool($0) }
    set("noteFont", \.noteFont, in: &all) { .string([.sans: "system", .serif: "georgia", .mono: "sf-mono"][$0]!) }
    set("size", \.textSize, in: &all) { .int([.small: 15, .medium: 17, .large: 19][$0]!) }
    set("width", \.writingWidth, in: &all) { .int([.narrow: 70, .normal: 80, .wide: 100][$0]!) }
    set("lineSpacing", \.lineSpacing, in: &all) { [.tight: .double(1.5), .normal: .double(1.6), .airy: .double(1.9)][$0]! }
    set("spellcheck", \.checksSpelling, in: &all) { .bool($0) }
    set("showFormattingToolbar", \.alwaysShowsToolbar, in: &all) { .bool($0) }
    set("typewriterScroll", \.isTypewriter, in: &all) { .bool($0) }
    set("defaultNotebookId", \.noteNotebookID, in: &all) { .string($0 ?? "") }
    set("defaultNoteStatus", \.noteStatus, in: &all) { .string($0?.rawValue ?? "") }
    set("defaultTaskPriority", \.newTasks.priority, in: &all) { .int($0.rawValue) }
    if newTasks.length != old.newTasks.length {
      all["defaultTaskDateMode"] = .string(newTasks.length == nil ? "date" : "range")
      if let length = newTasks.length { all["defaultTaskDuration"] = .int(length) }
    }
    set("defaultTaskTimedReminder", \.reminders.timed, in: &all) { $0.map { .int($0) } ?? .null }
    set("defaultTaskAllDayReminder", \.reminders.allDay, in: &all) { $0.map { .int($0) } ?? .null }
    set("taskFilters", \.filters, in: &all) { .array($0.map(\.json)) }

    set("paperAccent", \.paperAccent, in: &own) { .string($0.rawValue) }
    set("paperNoteFont", \.paperNoteFont, in: &own) { .string($0.rawValue) }
    set("startsWithLastNote", \.startsWithLastNote, in: &own) { .bool($0) }
    set("lastNoteId", \.lastNoteID, in: &own) { $0.map { .string($0) } ?? .null }
    set("markdownShortcuts", \.usesMarkdownShortcuts, in: &own) { .bool($0) }
    set("remindersSeen", \.remindersSeen, in: &own) { $0.map { .int(Int($0.milliseconds)) } ?? .null }
    set("firstWeekday", \.calendar.firstWeekday, in: &own) { .int($0) }
    set("hourHeight", \.calendar.hourHeight, in: &own) { .int($0) }
    set("calendarView", \.calendar.view, in: &own) { .string($0.rawValue) }
    set("calendarDays", \.calendar.dayCount, in: &own) { .int($0) }
    set("calendarWeeks", \.calendar.weekCount, in: &own) { .int($0) }
    set("showsDoneInCalendar", \.calendar.showsDone, in: &own) { .bool($0) }
    set("calendarZone", \.calendar.displayZone, in: &own) { $0.map { .string($0) } ?? .null }
    set("firstHour", \.calendar.hours.first, in: &own) { .int($0) }
    set("lastHour", \.calendar.hours.last, in: &own) { .int($0) }
    set("calendarSplit", \.calendar.split.isOpen, in: &own) { .bool($0) }
    set("calendarSplitWidth", \.calendar.split.width, in: &own) { .int($0) }
    set("calendarSplitView", \.calendar.split.view, in: &own) { .string($0.rawValue) }
    set("calendarSplitDays", \.calendar.split.dayCount, in: &own) { .int($0) }
    set("calendarSplitWeeks", \.calendar.split.weekCount, in: &own) { .int($0) }
    if !own.isEmpty { all[Self.own] = .object(own) }
    return .object(all)
  }
}

extension TaskFilter {
  /// Nil when it is damaged. Choices that mean nothing here are left out, as in the current app.
  init?(_ json: JSONValue) {
    guard let id = json["id"]?.string, id.wholeMatch(of: #/[a-zA-Z0-9_-]{1,64}/#) != nil else { return nil }
    let name = (json["name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxName)
    if name.isEmpty { return nil }
    func choices<Value: Equatable>(_ key: String, _ read: (JSONValue) -> Value?) -> [Value] {
      (json[key]?.array ?? []).compactMap(read).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    self.init(id: id, name: String(name))
    projects = choices("projects") { $0.string.flatMap { $0.isEmpty ? nil : $0 } }
    tags = choices("tags") { $0.string.flatMap { $0.isEmpty ? nil : $0 } }
    priorities = choices("priorities") { $0.int.flatMap(Priority.init) }
    dates = choices("dates") { $0.string.flatMap(Due.init) }
    status = json["status"]?.string.flatMap(Status.init) ?? .open
  }
  var json: JSONValue {
    .object([
      "id": .string(id), "name": .string(name), "projects": .array(projects.map { .string($0) }), "tags": .array(tags.map { .string($0) }),
      "priorities": .array(priorities.map { .int($0.rawValue) }), "dates": .array(dates.map { .string($0.rawValue) }), "status": .string(status.rawValue),
    ])
  }
}
