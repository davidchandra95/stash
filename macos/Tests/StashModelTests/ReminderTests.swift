import Foundation
import Testing

@testable import StashModel

struct ReminderTests {
  private let day = Day("2026-12-23")!
  private func date(_ day: String, _ time: String) -> Date {
    let day = Day(day)!, time = Clock(time)!
    return Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: time.minutes / 60, minute: time.minutes % 60))!
  }
  private func task(_ id: String, _ time: String? = nil, _ reminders: [Int]? = nil, on day: String = "2026-12-23") -> TaskItem {
    var task = TaskItem(id: id, title: "Task \(id)")
    (task.schedule, task.reminders) = (Schedule(Day(day), time.flatMap { Clock($0) }), reminders)
    return task
  }

  @Test func countsBackFromTheTask() {
    #expect(task("a", "15:30").moment == date("2026-12-23", "15:30"))
    #expect(task("a").moment == date("2026-12-23", "09:00"), "A day without a time reminds in the morning")
    #expect(TaskItem(title: "Someday").moment == nil)
    var planned = task("a")
    planned.work = CalendarWork(.timed(date("2026-12-21", "14:00"), nil, zone: TimeZone.current.identifier), linked: false)
    #expect(planned.moment == planned.workStart && planned.isTimed, "The time to work on it comes before its deadline")

    let defaults = ReminderDefaults(timed: 15, allDay: nil)
    #expect(task("a", "15:30").reminderMinutes(defaults) == [15] && task("a").reminderMinutes(defaults) == [])
    #expect(task("a", "15:30", []).reminderMinutes(defaults) == [], "None is off, whatever is usual")
    #expect(task("a", "15:30", [60, 0]).reminderMinutes(defaults) == [0, 60])
  }

  @Test func describesReminders() {
    #expect(Reminders.label(0, isTimed: true) == "When it starts" && Reminders.label(0, isTimed: false) == "On the day, 9:00")
    #expect([5, 60, 120, 1440, 10_080, 90].map { Reminders.label($0, isTimed: true) }
      == ["5 min before", "1 hour before", "2 hours before", "1 day before", "1 week before", "90 min before"])
    #expect(Reminders.message(1440, isTimed: false) == "Due in 1 day" && Reminders.message(0, isTimed: true) == "Starts now")
    #expect(Reminders.choices(isTimed: false, with: [45]) == [0, 45, 1440, 2880, 10_080], "What a task has can always be taken off")
    #expect(Reminders.summary([], isTimed: true) == "Off" && Reminders.summary([0, 5], isTimed: true) == "2 reminders")
  }

  @Test func listsWhatIsDue() {
    let now = date("2026-12-23", "12:00")
    var done = task("done", "11:00")
    done.completed = now
    let tasks = [
      task("morning"), task("lunch", "12:30", [0, 60]), task("old", on: "2026-12-10"), task("week", "18:00", on: "2026-12-17"), done, TaskItem(title: "Someday"),
    ]
    let plan = ReminderPlan(tasks, .init(), now: now)
    #expect(plan.upcoming.map(\.date) == [date("2026-12-23", "12:30")])
    #expect(plan.recent.map(\.reminder.taskID) == ["lunch", "morning", "week"], "The last 7 days, the latest first, without finished tasks")
    #expect(plan.recent[0].date == date("2026-12-23", "11:30") && plan.recent[0].reminder.message == "Starts in 1 hour")
  }

  @Test func matchesWhatTheSystemHolds() throws {
    let now = date("2026-12-23", "12:00")
    var tasks = [task("a", "15:00", [0, 30]), task("b", "16:00")]
    func plan() -> ReminderPlan { ReminderPlan(tasks, .init(), now: now) }
    let first = plan().changes(to: [])
    #expect(first.add.map(\.taskID) == ["a", "a", "b"] && first.remove.isEmpty)
    // As it is read back from the system.
    var held = first.add.compactMap { PendingReminder(id: $0.id, title: $0.title, message: $0.message) }
    #expect(held == first.add && held.map(\.isAhead) == [true, false, false])
    #expect(plan().changes(to: held).add.isEmpty && plan().changes(to: held).remove.isEmpty, "Nothing is scheduled twice")

    let snooze = held[1].snoozed(minutes: 10, now: now)
    #expect(snooze.date == date("2026-12-23", "12:10") && PendingReminder(id: snooze.id, title: snooze.title, message: snooze.message) == snooze)
    held.append(snooze)
    #expect(plan().changes(to: held).snoozes == [snooze])

    tasks[1].title = "Renamed"
    #expect(plan().changes(to: held).add.map(\.title) == ["Renamed"])
    tasks[0].time = Clock("17:00")
    let moved = plan().changes(to: held)
    #expect(Set(moved.remove) == [held[0].id, held[1].id, snooze.id], "A moved task forgets its old times and its snooze")
    #expect(moved.add.count == 3)
    tasks[0].completed = now
    #expect(plan().changes(to: held).add.map(\.taskID) == ["b"])
    #expect(PendingReminder(id: "something.else", title: "", message: "") == nil && PendingReminder(id: "stash.task.a.x.y", title: "", message: "") == nil)
  }

  @Test func keepsToTheLimitOfTheSystem() {
    let now = date("2026-12-23", "08:00")
    let tasks = (0..<100).map { task("t\($0)", Clock(minutes: 600 + $0)!.text) }
    let plan = ReminderPlan(tasks, .init(), now: now)
    let first = plan.changes(to: [])
    #expect(first.add.map(\.taskID) == (0..<64).map { "t\($0)" }, "The soonest go first")
    let snooze = first.add[0].snoozed(minutes: 60, now: now), next = plan.changes(to: first.add + [snooze])
    #expect(next.remove == [first.add[63].id] && next.snoozes == [snooze], "A snooze takes the place of the last one")
  }

  @Test func givesNewTasksWhatIsUsual() {
    var draft = TaskDraft(priority: .low, length: 60, today: day)
    draft.setText("Call the plumber 3pm")
    #expect(draft.time == Clock("15:00") && draft.endTime == Clock("16:00") && draft.priority == .low)
    draft.setText("Call the plumber 3pm-3:30pm p1")
    #expect(draft.endTime == Clock("15:30") && draft.priority == .high, "What is typed wins")
    draft.setText("Stars 23:30")
    #expect(draft.endTime == Clock("00:30"))
    draft.reminders = [15]
    #expect(draft.task().reminders == [15] && TaskDraft(editing: draft.task(), today: day).reminders == [15])
  }

  @MainActor @Test func movesRemindersAlongWithARepeatingTask() throws {
    let library = Library()
    var plants = task("plants", "10:00", [0, 30])
    plants.repeats = TaskRepeat(.week)
    library.add(plants)
    let done = try #require(library.complete("plants", today: day, now: date("2026-12-23", "10:05")))
    let plan = ReminderPlan(library.tasks, .init(), now: date("2026-12-23", "10:05"))
    #expect(plan.upcoming.map(\.date) == [date("2026-12-30", "09:30"), date("2026-12-30", "10:00")] && plan.recent.isEmpty)
    #expect(done.isDone)
  }
}
