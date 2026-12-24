import Foundation

/// A list of tasks that keeps itself up to date. The current app has the same ones, see `src/projects/filters.ts`.
///
/// A task has to match every condition. Within a condition any of the choices will do, and none matches everything.
public struct TaskFilter: Identifiable, Hashable, Sendable {
  public enum Due: String, CaseIterable, Identifiable, Sendable {
    case overdue, today, tomorrow, next7, later, none
    public var id: Self { self }
    public var label: String {
      switch self {
      case .overdue: "Overdue"
      case .today: "Today"
      case .tomorrow: "Tomorrow"
      case .next7: "Next 7 days"
      case .later: "Later"
      case .none: "No date"
      }
    }
  }
  public enum Status: String, CaseIterable, Sendable { case open, done, all }

  /// Stands for tasks without a project.
  public static let inbox = "inbox"
  public static let limit = 50, maxName = 60

  public var id: String
  public var name: String
  public var projects: [String] = []
  public var tags: [String] = []
  public var priorities: [Priority] = []
  public var dates: [Due] = []
  public var status = Status.open

  public init(id: String = newID(), name: String = "") { (self.id, self.name) = (id, name) }

  public func matches(_ task: TaskItem, today: Day = .today, taskDates: TaskDates = .init()) -> Bool {
    guard !task.isCancelled else { return false }
    if status != .all, task.isDone != (status == .done) { return false }
    if !projects.isEmpty, !projects.contains(task.projectID ?? Self.inbox) { return false }
    if !tags.isEmpty, !task.tags.contains(where: tags.contains) { return false }
    if !priorities.isEmpty, !priorities.contains(task.priority) { return false }
    guard !dates.isEmpty else { return true }
    guard let due = taskDates.due(task) else { return dates.contains(.none) }
    let days = today.days(until: due)
    // Today and tomorrow are part of the next seven days.
    return dates.contains(days < 0 ? .overdue : days == 0 ? .today : days == 1 ? .tomorrow : days < 7 ? .next7 : .later)
      || (0..<7).contains(days) && dates.contains(.next7)
  }
}

extension Library {
  /// The tasks a filter finds, the soonest first.
  public func sections(_ filter: TaskFilter, today: Day = .today, dates: TaskDates = .init()) -> [TaskSection] {
    let found = tasks.filter { filter.matches($0, today: today, taskDates: dates) }
    let open = found.filter(\.isOpen).sorted(by: dates.byTime)
    return [
      TaskSection(title: "Overdue", tasks: open.filter { dates.isOverdue($0, today: today) }),
      TaskSection(title: "To do", tasks: open.filter { !dates.isOverdue($0, today: today) }),
      TaskSection(title: "Completed", tasks: found.filter(\.isDone).sorted { $0.completed! > $1.completed! }),
    ].filter { !$0.tasks.isEmpty }
  }
  /// How many open tasks a filter finds.
  public func count(_ filter: TaskFilter, today: Day = .today, dates: TaskDates = .init()) -> Int { tasks.count { $0.isOpen && filter.matches($0, today: today, taskDates: dates) } }

  /// The conditions in one line.
  public func summary(of filter: TaskFilter) -> String {
    func any(_ words: [String]) -> String { words.formatted(.list(type: .or).locale(Locale(identifier: "en_US"))) }
    var parts = [["open": "Open tasks", "done": "Completed tasks", "all": "Open and completed tasks"][filter.status.rawValue]!]
    if !filter.projects.isEmpty {
      let names = filter.projects.compactMap { $0 == TaskFilter.inbox ? "Inbox" : project($0)?.name }
      parts[0] += " in " + (names.isEmpty ? "a deleted project" : any(names))
    }
    if !filter.tags.isEmpty { parts.append(any(filter.tags.map { "#" + $0 })) }
    if !filter.priorities.isEmpty {
      parts.append(any(filter.priorities.map { $0 == .none ? "no" : $0.label.lowercased() }) + " priority")
    }
    if !filter.dates.isEmpty { parts.append(any(filter.dates.map { $0.label.lowercased() })) }
    return parts.joined(separator: ", ")
  }
}
