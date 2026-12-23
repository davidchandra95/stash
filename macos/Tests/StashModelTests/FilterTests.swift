import Foundation
import Testing

@testable import StashModel

/// The same cases as in `src/projects/filters.test.ts`.
@MainActor
struct FilterTests {
  private let today = Day("2026-11-07")!
  private func task(_ id: String = "t", _ change: (inout TaskItem) -> Void = { _ in }) -> TaskItem {
    var task = TaskItem(id: id, title: "Task")
    change(&task)
    return task
  }
  private func filter(_ change: (inout TaskFilter) -> Void = { _ in }) -> TaskFilter {
    var filter = TaskFilter(id: "f", name: "Filter")
    change(&filter)
    return filter
  }

  @Test func choosesOpenDoneOrBoth() {
    let done = task { $0.completed = Date() }, started = task { $0.isStarted = true }
    #expect(filter().matches(task(), today: today) && filter().matches(started, today: today) && !filter().matches(done, today: today))
    let finished = filter { $0.status = .done }, all = filter { $0.status = .all }
    #expect(finished.matches(done, today: today) && !finished.matches(task(), today: today))
    #expect(all.matches(done, today: today) && all.matches(task(), today: today))
  }
  @Test func needsEveryConditionAndAnyChoice() {
    let filter = filter { ($0.projects, $0.tags, $0.priorities) = (["p1", TaskFilter.inbox], ["work", "home"], [.high, .medium]) }
    func matches(_ project: String?, _ tags: [String], _ priority: Priority) -> Bool {
      filter.matches(task { ($0.projectID, $0.tags, $0.priority) = (project, tags, priority) }, today: today)
    }
    #expect(matches("p1", ["home"], .medium) && matches(nil, ["work", "x"], .high))
    #expect(!matches("p2", ["work"], .high) && !matches("p1", ["x"], .high) && !matches("p1", ["work"], .low) && !matches("p1", [], .high))
  }
  @Test(arguments: [
    ("2026-11-06", TaskFilter.Due.overdue, true), ("2026-11-07", .overdue, false), ("2026-11-07", .today, true), ("2026-11-08", .tomorrow, true),
    ("2026-11-07", .next7, true), ("2026-11-08", .next7, true), ("2026-11-13", .next7, true), ("2026-11-14", .next7, false),
    ("2026-11-14", .later, true), ("2026-11-06", .next7, false), ("", .none, true), ("", .today, false),
  ])
  func sortsDates(_ due: String, _ date: TaskFilter.Due, _ isFound: Bool) {
    #expect(filter { $0.dates = [date] }.matches(task { $0.due = Day(due) }, today: today) == isFound)
  }
  @Test func groupsAndCounts() {
    let library = Library(tasks: [
      task("soon") { ($0.due, $0.tags) = (Day("2026-11-09"), ["work"]) }, task("undated") { $0.tags = ["work"] },
      task("late") { ($0.due, $0.tags) = (Day("2026-11-01"), ["work"]) }, task("done") { ($0.completed, $0.tags) = (Date(), ["work"]) },
      task("other") { $0.due = Day("2026-11-01") },
    ])
    let work = filter { ($0.tags, $0.status) = (["work"], .all) }
    let sections = library.sections(work, today: today)
    #expect(sections.map(\.title) == ["Overdue", "To do", "Completed"])
    #expect(sections.map { $0.tasks.map(\.id) } == [["late"], ["soon", "undated"], ["done"]])
    #expect(library.count(work, today: today) == 3)
  }
  @Test func saysWhatItFinds() {
    let library = Library(projects: [Project(id: "p1", name: "Launch", tint: .blue)])
    #expect(library.summary(of: filter()) == "Open tasks")
    let all = filter { ($0.projects, $0.tags, $0.priorities, $0.dates, $0.status) = (["p1", TaskFilter.inbox], ["work"], [.high], [.today, .overdue], .all) }
    #expect(library.summary(of: all) == "Open and completed tasks in Launch or Inbox, #work, high priority, today or overdue")
    #expect(library.summary(of: filter { $0.projects = ["gone"] }) == "Open tasks in a deleted project")
  }
}
