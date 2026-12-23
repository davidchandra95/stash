import Foundation
import StashDocument

extension Library {
  /// Made-up notes and tasks, dated around today.
  public static func sample(now: Date = Date()) throws -> Library {
    struct Sample: Decodable {
      struct Note: Decodable {
        let id: String, title: String, notebook: String, hoursAgo: Double, tags: [String]
        let status: NoteStatus?
        let pinned: Bool?, quickAccess: Bool?, trashed: Bool?
      }
      struct Step: Decodable {
        let title: String, isDone: Bool
        init(from decoder: Decoder) throws {
          var list = try decoder.unkeyedContainer()
          (title, isDone) = (try list.decode(String.self), try list.decode(Bool.self))
        }
      }
      struct Task: Decodable {
        let title: String
        let project: String?, inDays: Int?, time: Clock?, endTime: Clock?, priority: Priority?
        let tags: [String]?, steps: [Step]?, done: Bool?, started: Bool?
      }
      struct Project: Decodable {
        let id: String, name: String, details: String, tint: Tint, status: ProjectStatus
        let startsIn: Int?, endsIn: Int?, notebook: String?
      }
      struct Habit: Decodable {
        let id: String, name: String, tint: Tint, startedDaysAgo: Int
        let weekdays: Set<Int>?, timesAWeek: Int?, archived: Bool?
        /// A 1 for each day it was done, going back from today and then over again.
        let days: String
        let notes: [String: String]?
      }
      let notebooks: [Notebook], projects: [Project], notes: [Note], tasks: [Task], habits: [Habit]
    }
    let data = try Data(contentsOf: Bundle.module.url(forResource: "sample-library", withExtension: "json")!)
    let sample = try JSONDecoder().decode(Sample.self, from: data)
    // Note content keeps its own reader, which checks it against the schema.
    let contents = try JSONValue(data: data)["notes"]!.array!.map { try Node(json: $0["content"]!) }
    let today = Day(now)

    let notes = zip(sample.notes, contents).map { entry, content in
      var note = StashModel.Note(
        id: entry.id, title: entry.title, notebookIDs: [entry.notebook], content: content,
        updated: now.addingTimeInterval(-entry.hoursAgo * 3600))
      (note.tags, note.status) = (entry.tags, entry.status)
      (note.isPinned, note.isQuickAccess) = (entry.pinned ?? false, entry.quickAccess ?? false)
      note.isTrashed = entry.trashed ?? false
      return note
    }
    let projects = sample.projects.map { entry in
      var project = StashModel.Project(id: entry.id, name: entry.name, tint: entry.tint)
      (project.details, project.status, project.notebookID) = (entry.details, entry.status, entry.notebook)
      project.start = entry.startsIn.flatMap { today.adding(days: $0) }
      project.end = entry.endsIn.flatMap { today.adding(days: $0) }
      return project
    }
    let tasks = sample.tasks.enumerated().map { index, entry in
      var task = TaskItem(id: "task-\(index + 1)", title: entry.title, created: now.addingTimeInterval(-86_400 - Double(index)))
      task.projectID = entry.project
      task.due = entry.inDays.flatMap { today.adding(days: $0) }
      (task.time, task.endTime) = (entry.time, entry.endTime)
      (task.priority, task.tags) = (entry.priority ?? .none, entry.tags ?? [])
      task.steps = (entry.steps ?? []).enumerated().map { .init(id: "\($0)", title: $1.title, isDone: $1.isDone) }
      task.isStarted = entry.started ?? false
      if entry.done == true { task.completed = task.due?.date }
      return task
    }
    var checkIns: [String: [Day: CheckIn]] = [:]
    let habits = sample.habits.map { entry in
      var habit = StashModel.Habit(id: entry.id, name: entry.name, tint: entry.tint, start: today.adding(days: -entry.startedDaysAgo)!)
      habit.frequency = entry.weekdays.map { .weekdays($0) } ?? entry.timesAWeek.map { .weekly($0) } ?? .daily
      habit.isArchived = entry.archived ?? false
      let days = Array(entry.days)
      for ago in 0...entry.startedDaysAgo {
        guard let day = today.adding(days: -ago), days[ago % days.count] == "1", habit.isDue(day) else { continue }
        checkIns[habit.id, default: [:]][day] = CheckIn(isDone: true, note: entry.notes?["\(ago)"] ?? "")
      }
      return habit
    }
    return Library(notebooks: sample.notebooks, notes: notes, projects: projects, tasks: tasks, habits: habits, checkIns: checkIns)
  }
}
