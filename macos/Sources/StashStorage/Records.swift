import Foundation
import StashDocument
import StashModel

// What crosses to the shared storage. The names are those of the stored records.

struct NotebookRecord: Codable, Equatable {
  var id: String, name: String, color: String
  var icon = "notebook"
  var parentId: String?, rootId: String?, relativePath: String?
}
struct NoteRecord: Decodable {
  struct Source: Decodable {
    let rootId: String, relativePath: String, fingerprint: String
    let unavailable: String?, markdown: String?, trashPath: String?
  }
  let originals: [String]?, prefix: String?, assets: [String: String]?, hrefs: [String: String]?
  let id: String, title: String, notebookIds: [String], quickAccess: Bool, tags: [String], text: String
  let pinned: Bool, trashed: Bool, updated: Int64, revision: Int64, status: String?
  let source: Source?
}
public struct FolderRoot: Decodable, Identifiable {
  public let id: String, path: String, error: String?
}
struct FileConflict: Decodable {
  struct Draft: Decodable {
    let id: String, title: String, markdown: String?
    var expectedFingerprint: String?
  }
  var fromDisk: Bool { draft.markdown != nil || draft.expectedFingerprint != nil }
  let draft: Draft, error: String
}
struct LibraryRecord: Decodable {
  let roots: [FolderRoot], conflicts: [FileConflict]
  let notes: [NoteRecord], notebooks: [NotebookRecord], preferencesRevision: Int64
}
struct ChecklistRecord: Decodable { let id: String, done: Int, total: Int }
struct ActivityRecord: Decodable { let date: Day, notes: Int }
struct Saved: Decodable { let revision: Int64 }
struct SavedNote: Decodable {
  let revision: Int64, tags: [String], title: String?, source: NoteRecord.Source?
}

struct ProjectRecord: Codable, Equatable {
  var id: String, name: String, description: String, status: String
  var startDate: String?, endDate: String?, notebookId: String?
  var color: String, sort: Double
  var deletedAt: Int64?, revision: Int64
}
struct TaskRecord: Codable, Equatable {
  struct Step: Codable, Equatable { var id: String, title: String, done: Bool }
  struct Repeat: Codable, Equatable {
    var unit: TaskRepeat.Unit, interval: Int, weekdays: [Int]?, monthDay: Int?, from: String
  }
  /// Days, or moments in milliseconds. The end is not part of it.
  enum Schedule: Codable, Equatable {
    case allDay(start: String, end: String)
    case point(start: Int64, timeZone: String)
    case range(start: Int64, end: Int64, timeZone: String)
  }
  var id: String, title: String, description: String, status: String
  var projectId: String?, notebookId: String? = nil, priority: Int
  var startDate: String?, dueDate: String?, dueTime: String?
  var schedule: Schedule?
  var dueLinked: Bool
  var reminders: [Int]?, tags: [String]?, checklist: [Step]?, `repeat`: Repeat?
  var completedAt: Int64?
  var sort: Double, created: Int64
  var deletedAt: Int64?
  var revision: Int64
}
struct ProjectsRecord: Codable { var projects: [ProjectRecord] = [], tasks: [TaskRecord] = [] }

struct HabitRecord: Codable, Equatable {
  struct Frequency: Codable, Equatable {
    var kind: String
    var days: [Int]?
    var times: Int?
  }
  var id: String, name: String, color: String, frequency: Frequency, startDate: String
  var archivedAt: Int64?, sort: Double, deletedAt: Int64?, revision: Int64
}
struct CheckInRecord: Codable, Equatable {
  var habitId: String, date: String, done: Bool, note: String, revision: Int64
}
struct HabitsRecord: Codable { var habits: [HabitRecord] = [], checkins: [CheckInRecord] = [] }

/// A record on its way in: `revision` is the one the change was made to, 0 for a new record.
/// The storage sets the times itself.
struct Outgoing<Record: Encodable>: Encodable {
  let record: Record, revision: Int64, isDeleted: Bool
  private enum Keys: String, CodingKey { case expectedRevision, deleted }
  func encode(to encoder: Encoder) throws {
    try record.encode(to: encoder)
    var container = encoder.container(keyedBy: Keys.self)
    try container.encode(revision, forKey: .expectedRevision)
    try container.encode(isDeleted, forKey: .deleted)
  }
}

extension Date {
  init(milliseconds: Int64) { self.init(timeIntervalSince1970: Double(milliseconds) / 1000) }
  var milliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}

extension TaskRecord.Schedule {
  private enum Keys: String, CodingKey { case kind, start, end, timeZone }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: Keys.self)
    switch try values.decode(String.self, forKey: .kind) {
    case "allDay":
      self = .allDay(start: try values.decode(String.self, forKey: .start), end: try values.decode(String.self, forKey: .end))
    case "point":
      self = .point(start: try values.decode(Int64.self, forKey: .start), timeZone: try values.decode(String.self, forKey: .timeZone))
    case "range":
      self = .range(
        start: try values.decode(Int64.self, forKey: .start), end: try values.decode(Int64.self, forKey: .end),
        timeZone: try values.decode(String.self, forKey: .timeZone))
    case let kind:
      throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "Unknown schedule: \(kind)")
    }
  }
  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: Keys.self)
    switch self {
    case .allDay(let start, let end):
      try values.encode("allDay", forKey: .kind)
      try values.encode(start, forKey: .start)
      try values.encode(end, forKey: .end)
    case .point(let start, let zone):
      try values.encode("point", forKey: .kind)
      try values.encode(start, forKey: .start)
      try values.encode(zone, forKey: .timeZone)
    case .range(let start, let end, let zone):
      try values.encode("range", forKey: .kind)
      try values.encode(start, forKey: .start)
      try values.encode(end, forKey: .end)
      try values.encode(zone, forKey: .timeZone)
    }
  }
}
