import Foundation

public enum ProjectStatus: String, CaseIterable, Identifiable, Codable, Sendable {
  // In the order lists sort them.
  case active, planned, onHold = "on_hold", done, cancelled
  public var id: Self { self }
  public var label: String {
    switch self {
    case .active: "Active"
    case .planned: "Planned"
    case .onHold: "On hold"
    case .done: "Done"
    case .cancelled: "Cancelled"
    }
  }
  public var tint: Tint {
    switch self {
    case .active: .blue
    case .planned: .violet
    case .onHold: .amber
    case .done: .teal
    case .cancelled: .grey
    }
  }
}

public struct Project: Identifiable, Equatable, Sendable {
  public let id: String
  public var name: String
  public var details = ""
  public var status = ProjectStatus.active
  public var tint: Tint
  public var start: Day?
  public var end: Day?
  public var notebookID: String?

  public init(id: String = newID(), name: String, tint: Tint) {
    (self.id, self.name, self.tint) = (id, name, tint)
  }
}

public enum ProjectHealth: Int, Sendable {
  case overdue, atRisk, onTrack
  public var label: String { ["Overdue", "At risk", "On track"][rawValue] }
  public var tint: Tint { [.coral, .amber, .teal][rawValue] }
}

/// A project with everything counted from its tasks.
public struct ProjectSummary: Identifiable, Equatable, Sendable {
  public let project: Project
  public let done: Int, total: Int, overdue: Int
  public let health: ProjectHealth?
  public var id: String { project.id }
  public var open: Int { total - done }
  /// Nil without tasks.
  public var ratio: Double? { total == 0 ? nil : Double(done) / Double(total) }

  public init(_ project: Project, done: Int, total: Int, overdue: Int = 0, today: Day = .today) {
    self.overdue = overdue
    (self.project, self.done, self.total) = (project, done, total)
    health = Self.health(project, done: done, total: total, today)
  }
  /// Only active projects with an end date have one. Behind means progress trails the time gone by over 15%.
  private static func health(_ project: Project, done: Int, total: Int, _ today: Day) -> ProjectHealth? {
    guard project.status == .active, let end = project.end else { return nil }
    if today > end { return .overdue }
    guard let start = project.start, total > 0 else { return .onTrack }
    let span = start.days(until: end)
    let elapsed = span <= 0 ? (today >= end ? 1 : 0) : min(1, max(0, Double(start.days(until: today)) / Double(span)))
    return elapsed - Double(done) / Double(total) > 0.15 ? .atRisk : .onTrack
  }
}

public enum ProjectSort: String, CaseIterable, Sendable {
  case health, name, status, end, progress, open

  /// Projects missing the value always come last.
  public func sorted(_ rows: [ProjectSummary], descending: Bool = false) -> [ProjectSummary] {
    func order<Value: Comparable>(_ value: (ProjectSummary) -> Value?) -> [ProjectSummary] {
      rows.enumerated().sorted { first, second in
        let (a, b) = (first.element, second.element)
        let (x, y) = (value(a), value(b))
        if (x == nil) != (y == nil) { return x != nil }
        if let x, let y, x != y { return descending ? x > y : x < y }
        // Equal health: the sooner deadline first.
        if self == .health, x != nil, a.project.end != b.project.end { return a.project.end! < b.project.end! }
        let names = a.project.name.localizedStandardCompare(b.project.name)
        return names == .orderedSame ? first.offset < second.offset : names == .orderedAscending
      }
      .map(\.element)
    }
    switch self {
    case .health: return order { $0.health?.rawValue }
    case .name: return order { $0.project.name.lowercased() }
    case .status: return order { ProjectStatus.allCases.firstIndex(of: $0.project.status) }
    case .end: return order(\.project.end)
    case .progress: return order(\.ratio)
    case .open: return order { $0.open }
    }
  }
}

/// Whole months around every dated project and today, with one to spare on each side.
public struct ProjectTimeline: Equatable, Sendable {
  public let start: Day, end: Day
  public let months: [Day]
  public var days: Int { start.days(until: end) + 1 }

  /// Nil when no project has a date.
  public init?(_ projects: [Project], today: Day = .today) {
    let dates = projects.flatMap { [$0.start, $0.end].compactMap { $0 } }
    guard !dates.isEmpty else { return nil }
    let all = dates + [today]
    guard let start = all.min()!.firstOfMonth.adding(months: -1), let last = all.max()!.firstOfMonth.adding(months: 2),
      let end = last.adding(days: -1)
    else { return nil }
    (self.start, self.end) = (start, end)
    months = Array(sequence(first: start) { $0.adding(months: 1) }.prefix { $0 <= end })
  }
}
