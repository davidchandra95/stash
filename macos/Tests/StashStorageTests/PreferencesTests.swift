import Foundation
import StashDocument
import StashModel
import Testing

@testable import StashStorage

@MainActor
final class PreferencesTests {
  private let folder = URL.temporaryDirectory.appending(path: "stash-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
  deinit { try? FileManager.default.removeItem(at: folder) }

  private static let changed = {
    var all = Preferences()
    (all.mode, all.accent, all.isCompact, all.startsWithLastNote, all.lastNoteID) = (.dark, .coral, true, true, "note")
    (all.showsCounts, all.hasMotion, all.showsMenuBarIcon) = (false, false, false)
    (all.noteFont, all.textSize, all.writingWidth, all.lineSpacing) = (.serif, .large, .wide, .airy)
    (all.usesMarkdownShortcuts, all.checksSpelling, all.alwaysShowsToolbar, all.isTypewriter) = (false, false, true, true)
    (all.noteNotebookID, all.noteStatus, all.newTasks.priority, all.newTasks.length) = ("home", .active, .medium, 90)
    (all.reminders, all.remindersSeen) = (ReminderDefaults(timed: 15, allDay: nil), Date(timeIntervalSince1970: 1_798_000_000))
    (all.calendar.firstWeekday, all.calendar.hourHeight, all.calendar.showsDone) = (0, 72, false)
    (all.calendar.view, all.calendar.dayCount, all.calendar.weekCount) = (.days, 9, 5)
    all.calendar.displayZone = "America/New_York"
    all.calendar.hours = CalendarHours(first: 7, last: 19)
    (all.calendar.split.isOpen, all.calendar.split.width) = (true, 672)
    (all.calendar.split.view, all.calendar.split.dayCount, all.calendar.split.weekCount) = (.weeks, 4, 6)
    var filter = TaskFilter(id: "f1", name: "Work this week")
    (filter.projects, filter.tags, filter.priorities, filter.dates, filter.status) = (["p1", TaskFilter.inbox], ["work"], [.high, .none], [.overdue, .next7], .all)
    all.shortcuts = ["bold": "Mod+Alt+b", "search": ""]
    all.filters = [filter, TaskFilter(id: "f2", name: "Everything")]
    return all
  }()

  @Test func preservesUnknownAndClearedShortcutBindings() throws {
    let json = try JSONValue(data: Data(#"{"shortcuts":{"bold":"Mod+Alt+b","search":null,"later":"Mod+d"}}"#.utf8))
    var prefs = Preferences(json)
    #expect(prefs.shortcuts["search"] == "")
    prefs.shortcuts["bold"] = nil
    let written = prefs.written(over: json)
    #expect(written["shortcuts"]?["later"]?.string == "Mod+d")
    #expect(written["shortcuts"]?["search"] == .null)
    #expect(written["shortcuts"]?["bold"] == nil)
  }

  @Test func readsEverythingItWrites() {
    #expect(Preferences(.null) == Preferences() && Preferences(Storage.firstAppearance) == Preferences(), "A new library starts with the defaults")
    let written = Self.changed.written(over: Storage.firstAppearance)
    #expect(Preferences(written) == Self.changed)
    #expect(Preferences(Preferences().written(over: written)) == Preferences(), "And back")
    for accent in Preferences.Accent.allCases {
      var one = Preferences()
      one.accent = accent
      #expect(Preferences(one.written(over: .null)).accent == accent)
    }
  }

  @Test func ignoresInvalidCalendarSettings() {
    let stored: JSONValue = .object(["native": .object([
      "calendarZone": .string("Invalid/Name"), "firstHour": .int(23), "lastHour": .int(0),
      "calendarSplitView": .string("bad"), "calendarSplitWidth": .int(9999),
      "calendarSplitDays": .int(-3), "calendarSplitWeeks": .int(23),
    ])])
    #expect(Preferences(stored).calendar == Preferences.Calendar())
    #expect(Preferences(stored).written(over: stored) == stored)
  }

  @Test func leavesTheRestOfTheCurrentAppAlone() {
    let current = JSONValue.object([
      "colorMode": .string("sepia"), "accent": .string("graphite"), "noteFont": .string("font:Optima"), "codeFont": .string("menlo"), "size": .int(16),
      "width": .int(62), "lineSpacing": .double(1.2), "defaultTaskTimedReminder": .null, "defaultTaskDateMode": .string("range"), "defaultTaskDuration": .int(45),
      "tagColors": .object(["trip": .string("red")]),
    ])
    var preferences = Preferences(current)
    #expect(preferences.mode == .paper && preferences.textSize == .medium && preferences.writingWidth == .narrow && preferences.lineSpacing == .tight)
    #expect(preferences.reminders == ReminderDefaults(timed: nil, allDay: 0) && preferences.newTasks.length == 45)
    #expect(preferences.written(over: current) == current, "Reading changes nothing")
    preferences.isCompact = true
    var expected = current.object!
    expected["density"] = .string("compact")
    #expect(preferences.written(over: current) == .object(expected), "Only what was changed is written")
  }

  @Test func paperKeepsItsOwnWritingAndAccentChoices() {
    var prefs = Preferences()
    prefs.activeNoteFont = .mono
    prefs.activeAccent = .teal
    let original = prefs.written(over: Storage.firstAppearance)
    prefs.mode = .paper
    #expect(prefs.activeNoteFont == .serif && prefs.activeAccent == .coral)
    prefs.activeNoteFont = .sans
    prefs.activeAccent = .violet
    let saved = prefs.written(over: original)
    #expect(saved["colorMode"] == .string("sepia"))
    #expect(saved["noteFont"] == original["noteFont"] && saved["accent"] == original["accent"])
    var reopened = Preferences(saved)
    #expect(reopened == prefs)
    reopened.mode = .light
    #expect(reopened.activeNoteFont == .mono && reopened.activeAccent == .teal)
    reopened.mode = .paper
    #expect(reopened.activeNoteFont == .sans && reopened.activeAccent == .violet)
  }

  /// The same cases as in `src/projects/filters.test.ts`.
  @Test func readsTheFiltersOfTheCurrentApp() throws {
    let saved = #"""
      {"taskFilters": [
        {"id": "a", "name": "  Work  ", "projects": ["p1", "p1", 4], "tags": ["deep-work", ""], "priorities": [3, 9, 3], "dates": ["today", "someday"], "status": "nope"},
        {"id": "a", "name": "Duplicate id"}, {"id": "b", "name": "   "}, {"id": "bad id!", "name": "Bad id"}, null, "text",
        {"id": "c", "name": "Done", "status": "done"}
      ]}
      """#
    let json = try JSONValue(data: Data(saved.utf8))
    var work = TaskFilter(id: "a", name: "Work"), done = TaskFilter(id: "c", name: "Done")
    (work.projects, work.tags, work.priorities, work.dates, done.status) = (["p1"], ["deep-work"], [.high], [.today], .done)
    let preferences = Preferences(json)
    #expect(preferences.filters == [work, done])
    #expect(preferences.written(over: json) == json, "Reading changes nothing")
    let written = work.json
    #expect(written == (try JSONValue(data: Data(#"{"id":"a","name":"Work","projects":["p1"],"tags":["deep-work"],"priorities":[3],"dates":["today"],"status":"open"}"#.utf8))))
    let many = JSONValue.object(["taskFilters": .array((0..<60).map { .object(["id": .string("f\($0)"), "name": .string("x")]) })])
    #expect(Preferences(many).filters.count == 50 && Preferences(.object(["taskFilters": .object([:])])).filters.isEmpty)
  }

  /// Through the real library, which checks every value.
  @Test func keepsSettingsAndReminders() async throws {
    func opened(_ use: (Library, Storage) async throws -> Void) async throws {
      let library = Library()
      var storage: Storage?
      for _ in 0..<100 where storage == nil {
        do { storage = try await Storage.open(folder, in: library, idle: .seconds(60), longest: .seconds(60)) } catch let error as StorageError
          where error.message.contains("already open")
        { try await Task.sleep(for: .milliseconds(20)) }
      }
      try await use(library, try #require(storage))
      #expect(await storage!.save(), "\(storage!.problem ?? "")")
    }
    try await opened { library, storage in
      #expect(storage.preferences == Preferences())
      storage.preferences = Self.changed
      storage.setAutomaticSync(minutes: 5)
      for (id, reminders) in [("usual", nil), ("off", []), ("two", [0, 30])] as [(String, [Int]?)] {
        var task = TaskItem(id: id, title: id)
        (task.schedule, task.reminders) = (Schedule(Day("2026-12-23"), Clock("15:30")), reminders)
        library.add(task)
      }
    }
    try await opened { library, storage in
      #expect(storage.preferences == Self.changed && storage.sync.minutes == 5)
      #expect(library.task("usual")?.reminders == .some(nil) && library.task("off")?.reminders == [] && library.task("two")?.reminders == [0, 30])
      library.updateTask("two") { $0.reminders = nil }
      storage.preferences.accent = .pink
      storage.preferences.mode = .paper
      storage.preferences.activeAccent = .teal
    }
    try await opened { library, storage in
      #expect(library.task("two")?.reminders == .some(nil) && library.task("off")?.reminders == [])
      #expect(storage.preferences.accent == .pink && storage.preferences.textSize == .large)
      #expect(storage.preferences.mode == .paper && storage.preferences.activeAccent == .teal)
    }
  }
}
