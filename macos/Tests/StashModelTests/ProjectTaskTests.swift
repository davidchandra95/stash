import Foundation
import Testing

@testable import StashModel

@MainActor
struct ProjectTaskTests {
  private let today = Day("2026-12-23")!
  private let project = Project(id: "project", name: "Workshop", tint: .blue)

  @Test func cancelledTasksStayFindableWithoutCountingAsWork() throws {
    var task = TaskItem(title: "Return the spare key")
    task.projectID = project.id
    task.priority = .high
    task.due = today.adding(days: -1)
    task.reminders = [0]
    task.tags = ["errands"]
    task.stage = .doing
    task.stage = .cancelled
    #expect(task.stage.column == .done && !task.isOpen && !task.isDone && !task.isStarted)
    #expect(!task.isOverdue(today) && !TaskDates().isOverdue(task, today: today))
    let library = Library(projects: [project], tasks: [task])
    #expect(library.tasks(in: project.id).map(\.id) == [task.id])
    #expect(library.search("spare").tasks.first?.stage == .cancelled)
    #expect(library.unplanned(today: today).isEmpty && library.activity().days.isEmpty)
    for list in TaskList.allCases {
      #expect(library.sections(list, today: today).isEmpty)
      #expect(library.count(list, today: today) == 0)
    }
    for status in TaskFilter.Status.allCases {
      var filter = TaskFilter()
      filter.status = status
      #expect(!filter.matches(task, today: today))
      #expect(library.sections(filter, today: today).isEmpty)
    }
    let summary = try #require(library.summaries(today: today).first)
    #expect(summary.done == 0 && summary.open == 0 && summary.total == 0 && summary.overdue == 0)
    #expect(summary.ratio == nil)
    library.updateTask(task.id) { $0.projectID = nil }
    #expect(library.sections(.inbox, today: today).first?.title == "Won't do")
    #expect(library.count(.inbox, today: today) == 0)
    library.updateTask(task.id) { $0.stage = .toDo }
    #expect(library.count(.inbox, today: today) == 1 && library.count(.today, today: today) == 1)
    #expect(library.unplanned().first?.id == task.id)
  }

  @Test func cancellingAnOccurrenceLeavesItsScheduleAndRemindersIntact() throws {
    var task = TaskItem(title: "Review plans")
    task.schedule = Schedule(today, Clock("11:30"), repeats: .init(.week))
    task.stage = .doing
    task.reminders = [30]
    task.steps = [.init(title: "Read", isDone: true)]
    let library = Library(tasks: [task])
    let before = try #require(library.task(task.id))
    let now = Calendar.current.startOfDay(for: today.date)
    func plan() -> ReminderPlan { ReminderPlan(library.tasks, .init(), now: now) }
    let alerts = plan().upcoming
    #expect(alerts.count == 1)
    library.updateTask(task.id) { $0.stage = .cancelled }
    #expect(library.tasks.count == 1 && plan().upcoming.isEmpty)
    #expect(plan().changes(to: alerts).remove == alerts.map(\.id))
    for showDone in [true, false] {
      #expect(CalendarLayout.entries(library.tasks, days: [today], showsDone: showDone).isEmpty)
    }
    library.updateTask(task.id) { $0.stage = .doing }
    #expect(library.task(task.id) == before && plan().upcoming == alerts)
    #expect(CalendarLayout.entries(library.tasks, days: [today], showsDone: false)[today]?.count == 1)
    library.updateTask(task.id) { $0.stage = .cancelled }
    let copy = try #require(library.complete(task.id, today: today, now: now))
    #expect(copy.isDone && !copy.isCancelled && copy.repeats == nil)
    #expect(library.task(task.id)?.stage == .toDo && library.task(task.id)?.due == today.adding(days: 7))
  }

  @Test func cancellationClearsCompletionAndCanBeUndone() throws {
    var task = TaskItem(title: "Order labels")
    task.isStarted = true
    task.completed = today.date
    let done = task
    task.stage = .cancelled
    #expect(task.completed == nil && task.isCancelled)
    let encoded = try JSONEncoder().encode(task)
    #expect(try JSONDecoder().decode(TaskItem.self, from: encoded) == task)
    task.restoreStatus(from: done)
    #expect(task == done)
    task.stage = .cancelled
    task.stage = .done
    #expect(task.isDone && !task.isCancelled && !task.isStarted)
  }

  private func board(_ stages: [TaskStage]) -> Library {
    let cards = stages.enumerated().map { index, stage in
      var task = TaskItem(id: String(index), title: "Card \(index)")
      task.projectID = project.id
      task.stage = stage
      return task
    }
    return Library(projects: [project], tasks: cards)
  }

  @Test func insertsAtEveryBoardGap() throws {
    let stages: [TaskStage] = [.doing, .toDo, .cancelled, .doing, .toDo, .done, .doing, .toDo]
    for source in stages.indices {
      for target in TaskStage.columns {
        let id = String(source)
        let peers = stages.indices.filter { stages[$0].column == target && $0 != source }.map(String.init)
        for slot in 0...peers.count {
          let library = board(stages)
          let original = library.tasks
          var expected = peers
          expected.insert(id, at: slot)
          let undo = library.moveCard(id, to: target, in: project.id, at: slot)
          let cards = library.tasks(in: project.id).filter { $0.stage.column == target }
          #expect(cards.map(\.id) == expected)
          let expectedStage = stages[source].column == target ? stages[source] : target
          #expect(library.task(id)?.stage == expectedStage)
          #expect((undo == nil) == (library.tasks == original))
          undo?()
          #expect(library.tasks == original)
        }
      }
    }
  }

  @Test func boardPlacementHandlesTiedSortKeysAndKeepsLaterEdits() throws {
    let library = board([.toDo, .toDo, .doing])
    library.updateTask("1") { $0.sort = 1 }
    var inbox = TaskItem(title: "Keep this order")
    inbox.sort = 999
    library.add(inbox)
    let original = library.tasks
    let undo = try #require(library.moveCard("2", to: .toDo, in: project.id, at: 1))
    #expect(library.tasks(in: project.id).map(\.id) == ["0", "2", "1"])
    #expect(library.task(inbox.id) == inbox)
    library.updateTask("2") { $0.title = "Edited" }
    undo()
    var expected = original
    expected[2].title = "Edited"
    #expect(library.tasks == expected)
    #expect(library.moveCard("2", to: .cancelled, in: project.id, at: 0) == nil)
    #expect(library.moveCard("2", to: .done, in: "missing", at: 0) == nil)
    #expect(library.moveCard("gone", to: .toDo, in: project.id, at: 1) == nil)
  }

  @Test func placingARepeatOnlyMovesItsFinishedCardIntoDone() throws {
    let library = board([.done, .cancelled])
    var series = TaskItem(title: "Routine")
    series.schedule = Schedule(Day.today, Clock("13:00"), repeats: .init(.day))
    series.steps = [.init(title: "Prepare", isDone: true)]
    series.dayOrder = 2
    library.add(series)
    var expected = library.tasks
    let undo = try #require(library.moveCard(series.id, to: .done, in: project.id, at: 1))
    let closed = library.tasks(in: project.id).filter { !$0.isOpen }
    try #require(closed.count == 3)
    #expect(closed[0].id == "0" && closed[2].id == "1")
    #expect(closed[1].isDone && closed[1].title == series.title && closed[1].repeats == nil)
    let next = try #require(library.task(series.id))
    #expect(next.due == Day.today.adding(days: 1) && next.projectID == project.id && next.stage == .toDo)
    library.updateTask(series.id) { $0.title = "Edited routine" }
    undo()
    expected[2].title = "Edited routine"
    #expect(library.tasks == expected)
  }
}
