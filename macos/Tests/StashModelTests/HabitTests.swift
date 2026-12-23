import Foundation
import StashModel
import Testing

/// The same cases as `habits/model.test.ts` and `activity/model.test.ts` in the current app.
@MainActor @Suite struct HabitTests {
  private func day(_ text: String) -> Day { Day(text)! }
  private func habit(_ frequency: HabitFrequency = .daily, from start: String = "2026-10-01") -> Habit {
    var habit = Habit(id: "h", name: "Read", tint: .teal, start: day(start))
    habit.frequency = frequency
    return habit
  }
  private func done(_ days: [String]) -> [Day: CheckIn] { Dictionary(uniqueKeysWithValues: days.map { (day($0), CheckIn(isDone: true)) }) }
  private func stats(_ habit: Habit, _ days: [String], _ today: String) -> HabitStats { HabitStats(habit, done(days), today: day(today)) }

  @Test func countsOnlyDailyTargets() {
    let monday = day("2026-11-02")
    let library = Library()
    library.add(habit())
    var weekly = Habit(id: "w", name: "Run", tint: .teal, start: monday)
    weekly.frequency = .weekly(2)
    library.add(weekly)
    library.setCheckIn("h", monday, today: monday) { $0.isDone = true }
    #expect(library.dailyProgress(on: monday) == (1, 1))
    library.updateHabit("h") { $0.frequency = .weekdays([2]) }
    #expect(library.dailyProgress(on: monday) == (0, 0))
    library.updateHabit("h") { $0.isArchived = true }
    #expect(library.dailyProgress(on: monday.adding(days: 1)!) == (0, 0))
    #expect(Habit.limited("A🇮🇩B", to: 2) == "A")
    #expect(Habit.limited("A🇮🇩B", to: 3) == "A🇮🇩")
  }

  @Test func describesFrequencies() {
    #expect(HabitFrequency.daily.label == "Every day")
    #expect(HabitFrequency.weekdays([5, 1, 2, 3, 4]).label == "Weekdays" && HabitFrequency.weekdays([6, 7]).label == "Weekends")
    #expect(HabitFrequency.weekdays([3, 1]).label == "Mon, Wed")
    #expect(HabitFrequency.weekly(1).label == "Once a week" && HabitFrequency.weekly(3).label == "3 times a week")
  }
  @Test func isDueOnItsDays() {
    let some = habit(.weekdays([1, 3]))
    #expect(some.isDue(day("2026-11-02")) && !some.isDue(day("2026-11-03")) && some.isDue(day("2026-11-04")))
    #expect(!habit(from: "2026-11-05").isDue(day("2026-11-04")))
  }
  @Test func countsDaysInARow() {
    let days = ["2026-11-01", "2026-11-02", "2026-11-04", "2026-11-05", "2026-11-06"]
    let open = stats(habit(), days, "2026-11-07")
    #expect(open.current == 3 && open.best == 3 && open.total == 5, "Today isn't over yet")
    #expect(stats(habit(), days + ["2026-11-07"], "2026-11-07").current == 4)
    #expect(stats(habit(), days, "2026-11-08").current == 0, "A missed day breaks it")
    let later = stats(habit(from: "2026-11-05"), days, "2026-11-07")
    #expect(later.current == 2 && later.total == 2, "Days before the start don't count")
    #expect(stats(habit(), ["2026-11-09"], "2026-11-07").total == 0)
    #expect(stats(habit(from: "2026-12-01"), [], "2026-11-07") == stats(habit(from: "2026-12-05"), [], "2026-11-07"))
  }
  @Test func skipsDaysThatAreNotDue() {
    let some = habit(.weekdays([1, 3, 5]), from: "2026-10-30"), days = ["2026-10-30", "2026-11-02", "2026-11-04", "2026-11-06"]
    #expect(stats(some, days, "2026-11-08").current == 4)
    #expect(stats(some, days, "2026-11-09").current == 4)
    let missed = stats(some, days, "2026-11-12")
    #expect(missed.current == 0 && missed.best == 4)
  }
  @Test func countsWeeksThatHadEnough() {
    let twice = habit(.weekly(2), from: "2026-10-19")
    let days = ["2026-10-20", "2026-10-22", "2026-10-27", "2026-10-30", "2026-11-03"]
    let open = stats(twice, days, "2026-11-05")
    #expect(open.unit == .week && open.current == 2 && open.best == 2 && open.thisWeek == 1)
    let met = stats(twice, days + ["2026-11-05"], "2026-11-05")
    #expect(met.current == 3 && met.best == 3 && met.thisWeek == 2)
    #expect(stats(twice, days, "2026-11-10").current == 0)
  }
  @Test func keepsCheckIns() throws {
    let library = Library(habits: [habit(from: "2026-11-01")]), today = day("2026-11-05")
    func set(_ text: String, _ change: (inout CheckIn) -> Void) { library.setCheckIn("h", day(text), today: today, change) }
    set("2026-11-04") { $0.isDone = true }
    set("2026-11-04") { $0.note = "Chapter 3" }
    #expect(library.checkIn("h", day("2026-11-04")) == CheckIn(isDone: true, note: "Chapter 3"))
    set("2026-11-06") { $0.isDone = true }
    set("2026-10-31") { $0.isDone = true }
    set("2026-11-03") { $0.isDone = true }
    set("2026-11-03") { $0.isDone = false }
    #expect(library.checkIns["h"]?.count == 1, "Not after today, before the start, or once nothing is left")
    let restore = try #require(library.deleteHabit("h"))
    #expect(library.habits.isEmpty && library.checkIns["h"] == nil)
    restore()
    #expect(library.checkIn("h", day("2026-11-04")).isDone)
    library.updateHabit("h") { $0.isArchived = true }
    set("2026-11-05") { $0.isDone = true }
    #expect(!library.checkIn("h", today).isDone && library.habits(on: today).isEmpty, "Archived habits rest")
  }
  @Test func readsTheActivity() {
    let today = day("2026-11-05")
    var activity = Activity()
    for (text, count) in [("2026-11-05", 1), ("2026-11-04", 2), ("2026-11-03", 9), ("2026-11-01", 3), ("2025-01-01", 20)] {
      activity.days[day(text)] = .init(notes: 0, tasks: 1, habits: count - 1)
    }
    let stats = ActivityStats(activity, .all, today: today)
    #expect(stats.current == 3 && stats.longest == 3 && stats.activeDays == 4 && stats.busiest?.day == day("2026-11-03"))
    #expect(ActivityStats(activity, .habits, today: today).current == 2, "Yesterday still counts")
    #expect(ActivityStats(activity, .notes, today: today) == ActivityStats(Activity(), .all, today: today))
    let grid = ActivityGrid(activity, .all, weeks: 53, today: today)
    #expect(grid.first.isoWeekday == 1 && grid.levels.count == 52 * 7 + 4 && grid.levels.last == 1 && grid.levels[52 * 7 + 1] == 4)
    #expect(grid.day(week: 52, weekday: 3) == today && grid.day(week: 52, weekday: 4) == nil && grid.months.count >= 12)
    #expect(activity.describe(day("2026-11-04"), .all) == "1 task completed, 1 habit checked off")
    #expect(activity.describe(day("2026-11-02"), .all) == "Nothing yet")
  }
  @Test func countsWhatTheLibraryHolds() throws {
    let library = try Library.sample()
    let activity = library.activity(), today = Day.today
    #expect(library.habits.count == 5 && library.habits.count { $0.isArchived } == 1)
    #expect(activity.count(today, .habits) == library.habits.count { library.checkIn($0.id, today).isDone })
    #expect(ActivityStats(activity, .all).activeDays > 60 && library.search("walk").habits.map(\.id) == ["walk"])
  }
}
