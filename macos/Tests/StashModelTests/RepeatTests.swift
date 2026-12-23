import Foundation
import StashModel
import Testing

/// The same cases as `repeat.test.ts` in the current app.
@Suite struct RepeatTests {
  private func next(_ rule: TaskRepeat, _ day: String, _ today: String? = nil) -> String? {
    rule.next(after: Day(day)!, today: Day(today ?? day)!)?.day.text
  }
  @Test func followsTheSchedule() {
    #expect(next(.init(.day), "2026-11-04") == "2026-11-05")
    #expect(next(.init(.day, every: 3), "2026-11-04") == "2026-11-07")
    #expect(next(.init(.week), "2026-11-04") == "2026-11-11")
    #expect(next(.init(.week), "2026-11-16", "2026-11-04") == "2026-11-23", "Done early")
    #expect(next(.init(.week), "2026-10-05", "2026-11-04") == "2026-11-09", "Skips days that have passed")
    #expect(next(.init(.month), "2026-08-15", "2026-11-04") == "2026-11-15")
  }
  @Test func usesTheChosenWeekdays() {
    // 2 November 2026 is a Monday.
    #expect(next(.init(.week, on: [1, 5]), "2026-11-02") == "2026-11-06")
    #expect(next(.init(.week, on: [1, 5]), "2026-11-06") == "2026-11-09")
    #expect(next(.init(.week, every: 2, on: [1, 5]), "2026-11-06") == "2026-11-16")
    #expect(next(.init(.week, every: 2, on: [7]), "2026-11-02") == "2026-11-08")
  }
  @Test func remembersTheEndOfTheMonth() throws {
    let first = try #require(TaskRepeat(.month).next(after: Day("2027-01-31")!, today: Day("2027-01-31")!))
    #expect(first.day.text == "2027-02-28" && first.rule.monthDay == 31)
    #expect(first.rule.next(after: first.day, today: first.day)?.day.text == "2027-03-31")
    let moved = try #require(TaskRepeat(.month, monthDay: 31).next(after: Day("2027-02-15")!, today: Day("2027-02-15")!))
    #expect(moved.day.text == "2027-03-15" && moved.rule.monthDay == nil)
    #expect(next(.init(.year), "2028-02-29") == "2029-02-28")
    #expect(next(.init(.year, every: 3, monthDay: 29), "2029-02-28") == "2032-02-29")
  }
  @Test func countsFromCompletion() {
    #expect(next(.init(.day, every: 3, afterCompletion: true), "2026-11-01", "2026-11-04") == "2026-11-07")
    #expect(next(.init(.week, afterCompletion: true), "2026-12-25", "2026-11-04") == "2026-11-11")
    #expect(next(.init(.month, afterCompletion: true), "2026-01-01", "2027-01-31") == "2027-02-28")
  }
  @Test func saysWhatItDoes() {
    #expect(TaskRepeat(.day).label == "Every day")
    #expect(TaskRepeat(.week, every: 2, on: [5, 1]).label == "Every 2 weeks on Mon, Fri")
    #expect(TaskRepeat(.month, afterCompletion: true).label == "1 month after completion")
  }
  @Test func changesASchedule() {
    let monday = Day("2026-11-02")!
    var schedule = Schedule(monday, Clock("10:00"), to: Clock("11:30"), repeats: .init(.week, on: [1]))
    schedule.setDay(Day("2026-11-05")!)
    #expect(schedule.repeats?.weekdays == [4] && schedule.endTime == Clock("11:30"))
    schedule.setTime(Clock("23:00"))
    #expect(schedule.endTime == Clock("0:30"), "The length stays")
    schedule.setTime(nil)
    #expect(schedule.endTime == nil && schedule.repeats != nil)
    #expect(Schedule(nil, Clock("10:00"), repeats: .init(.day)) == Schedule())
    var undated = Schedule()
    undated.setRepeat(.init(.day), today: monday)
    #expect(undated.day == monday, "It needs a day to come back to")
  }
  @MainActor @Test func comesBackWhenDone() throws {
    let library = Library(notebooks: [], notes: [], projects: [], tasks: [])
    let today = Day("2026-11-04")!
    var task = TaskItem(title: "Water the plants")
    (task.due, task.time, task.repeats, task.isStarted) = (today, Clock("9:00"), .init(.day, every: 2), true)
    task.steps = [.init(title: "Kitchen", isDone: true)]
    library.add(task)
    let done = try #require(library.complete(task.id, today: today))
    let now = try #require(library.task(task.id))
    #expect(now.due == Day("2026-11-06") && !now.isDone && !now.isStarted && now.time == task.time && now.steps[0].isDone == false)
    #expect(done.id != task.id && done.isDone && done.repeats == nil && done.due == today && done.steps[0].isDone)
    #expect(library.tasks.count == 2)
  }
}
