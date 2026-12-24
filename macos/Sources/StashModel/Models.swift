import Foundation
import StashDocument

/// The colors a notebook or project can have.
public enum Tint: String, Codable, CaseIterable, Sendable {
  case coral, lime, blue, sky, violet, amber, teal, pink, grey

  /// How the library stores it.
  public var hex: String {
    switch self {
    case .coral: "#f4623a"
    case .lime: "#7fbb3c"
    case .blue: "#4f86f7"
    case .sky: "#3fb4dd"
    case .violet: "#ac8cf5"
    case .amber: "#f5ae00"
    case .teal: "#2fb597"
    case .pink: "#f071a9"
    case .grey: "#a0a0ac"
    }
  }
  /// The closest one to any stored color, such as one picked in the current app.
  public init(hex: String) {
    if let exact = Tint.allCases.first(where: { $0.hex == hex.lowercased() }) { self = exact; return }
    let color = Self.hue(hex)
    guard let hue = color.hue, color.saturation > 0.12 else { self = .grey; return }
    func distance(_ tint: Tint) -> Double {
      let apart = abs(Self.hue(tint.hex).hue! - hue)
      return min(apart, 360 - apart)
    }
    self = Tint.allCases.filter { $0 != .grey }.min { distance($0) < distance($1) }!
  }
  private static func hue(_ hex: String) -> (hue: Double?, saturation: Double) {
    guard let value = Int(hex.dropFirst(), radix: 16), hex.utf8.count == 7 else { return (nil, 0) }
    let (r, g, b) = (Double(value >> 16) / 255, Double(value >> 8 & 0xff) / 255, Double(value & 0xff) / 255)
    let top = max(r, g, b), range = top - min(r, g, b)
    guard range > 0 else { return (nil, 0) }
    let sector = top == r ? (g - b) / range : top == g ? 2 + (b - r) / range : 4 + (r - g) / range
    return ((sector * 60 + 360).truncatingRemainder(dividingBy: 360), range / top)
  }
}

public struct Notebook: Identifiable, Equatable, Codable, Sendable {
  public let id: String
  public var name: String
  public var tint: Tint
  public var parentID: String?
  public var rootID: String?, relativePath: String?
  public init(id: String = newID(), name: String, tint: Tint, parentID: String? = nil) {
    (self.id, self.name, self.tint, self.parentID) = (id, name, tint, parentID)
  }
}

public enum NoteStatus: String, CaseIterable, Identifiable, Codable, Sendable {
  case active, onHold, completed, dropped
  public var id: Self { self }
  public var label: String {
    switch self {
    case .active: "Active"
    case .onHold: "On hold"
    case .completed: "Completed"
    case .dropped: "Dropped"
    }
  }
  public var tint: Tint {
    switch self {
    case .active: .blue
    case .onHold: .amber
    case .completed: .teal
    case .dropped: .grey
    }
  }
}

public struct Note: Identifiable, Equatable {
  public let id: String
  public var title: String
  public var notebookIDs: [String]
  public var tags: [String] = []
  public var status: NoteStatus?
  public var isPinned = false
  public var isQuickAccess = false
  public var isTrashed = false
  /// Its text lives in a Markdown file in a linked folder.
  public var isLinked = false
  public var linkedPath: String?, fileUnavailable: String?
  public var updated: Date
  /// Nil until the note is opened, so that a big library opens fast.
  public var content: Node? { didSet { if content !== oldValue { summarize() } } }

  /// The note's text on one line, for previews and search.
  public private(set) var text = ""
  /// Checklist items done and in all. Nil without a checklist.
  public private(set) var progress: Progress?
  public struct Progress: Equatable, Sendable {
    public let done: Int, total: Int
    public init(done: Int, total: Int) { (self.done, self.total) = (done, total) }
  }

  public init(id: String = newID(), title: String, notebookIDs: [String], content: Node, updated: Date = Date()) {
    (self.id, self.title, self.notebookIDs, self.content, self.updated) = (id, title, notebookIDs, content, updated)
    summarize()
  }
  /// A stored note whose content is still in the library file.
  public init(id: String, title: String, notebookIDs: [String], text: String, progress: Progress?, updated: Date) {
    (self.id, self.title, self.notebookIDs, self.updated) = (id, title, notebookIDs, updated)
    (self.text, self.progress) = (text, progress)
  }
  public var displayTitle: String { title.isEmpty ? "Untitled" : title }

  /// Turns every run of spaces and line breaks into one space. By bytes, since a library has megabytes of text.
  package static func oneLine(_ text: String) -> String {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(text.utf8.count)
    text.forEachWord { word in
      if !bytes.isEmpty { bytes.append(0x20) }
      bytes.append(contentsOf: word)
    }
    return String(decoding: bytes, as: UTF8.self)
  }

  private(set) var hasReferences = false

  private mutating func summarize() {
    guard let content else { return }
    var references = false
    text = Note.oneLine(content.plainText { _ in
      references = true
      return nil
    })
    hasReferences = references
    var done = 0, total = 0
    content.descendants { node, _, _, _ in
      if node.attrs["kind"]?.string == "task" {
        total += 1
        if node.attrs["checked"]?.bool == true { done += 1 }
      }
      return !node.isTextblock
    }
    progress = total > 0 ? Progress(done: done, total: total) : nil
  }
}

public enum Priority: Int, CaseIterable, Identifiable, Codable, Sendable {
  case none, low, medium, high
  public var id: Self { self }
  public var label: String { ["None", "Low", "Medium", "High"][rawValue] }
  /// What to type for it, "p1" being the highest.
  public var word: String { "p\(4 - rawValue)" }
}

/// Stored task statuses. The board groups both ways of closing a task together.
public enum TaskStage: String, CaseIterable, Identifiable, Sendable {
  case toDo = "todo", doing, done, cancelled
  public static let columns: [Self] = [.toDo, .doing, .done]
  public var column: Self { self == .cancelled ? .done : self }
  public var id: Self { self }
  public var label: String {
    switch self {
    case .toDo: "To do"
    case .doing: "Doing"
    case .done: "Done"
    case .cancelled: "Won't do"
    }
  }
}

public struct TaskItem: Identifiable, Equatable, Codable, Sendable {
  public struct Step: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var title: String
    public var isDone: Bool
    public init(id: String = newID(), title: String, isDone: Bool = false) {
      (self.id, self.title, self.isDone) = (id, title, isDone)
    }
  }
  public private(set) var id: String
  public var title: String
  public var details = ""
  /// A direct notebook assignment has no project.
  public var projectID: String? {
    didSet { if projectID != nil { notebookID = nil } }
  }
  public var notebookID: String?
  public var priority = Priority.none
  public var due: Day?
  /// Only with a date.
  public var time: Clock?
  public var endTime: Clock?
  /// Only with a date.
  public var repeats: TaskRepeat?
  public var tags: [String] = []
  public var steps: [Step] = []
  /// Can be true on a completed task so undoing the check restores Doing.
  public var isStarted = false { didSet { if isStarted { cancelled = nil } } }
  public var completed: Date? { didSet { if completed != nil { cancelled = nil } } }
  /// Absent on older encoded tasks. Cancellation never creates a completion date.
  private var cancelled: Bool?
  public var created: Date
  /// Its place in the Inbox or project, lowest first. Nil until it is in a library.
  public var sort: Double?
  /// Its place on its day once that day was put in order by hand.
  public var dayOrder: Int?
  /// Minutes before the task. Nil is the usual ones from Settings, none at all is off.
  public var reminders: [Int]?
  public var work: CalendarWork?
  /// Legacy records can have a due time without an absolute schedule.
  public var floatingTime: Bool?

  public init(id: String = newID(), title: String, created: Date = Date()) {
    (self.id, self.title, self.created) = (id, title, created)
  }
  public var isDone: Bool { completed != nil }
  public var isCancelled: Bool { cancelled == true }
  public var isOpen: Bool { !isDone && !isCancelled }
  public var stage: TaskStage {
    get { isCancelled ? .cancelled : isDone ? .done : isStarted ? .doing : .toDo }
    set {
      if newValue == .done { completed = completed ?? Date(); return }
      completed = nil
      isStarted = newValue == .doing
      cancelled = newValue == .cancelled ? true : nil
    }
  }
  /// Keep a later title or date edit when undoing a status change.
  public mutating func restoreStatus(from previous: TaskItem) {
    stage = previous.stage
    isStarted = previous.isStarted
    completed = previous.completed
  }
  /// The end only stays with the time it belongs to.
  public mutating func setSchedule(_ day: Day?, _ time: Clock?) {
    schedule = Schedule(day, time, to: self.time == time ? endTime : nil, repeats: repeats)
  }
  public var schedule: Schedule {
    get { Schedule(due, time, to: endTime, repeats: repeats) }
    set { (due, time, endTime, repeats) = (newValue.day, newValue.time, newValue.endTime, newValue.repeats) }
  }
  func copy() -> TaskItem {
    var copy = self
    copy.id = newID()
    return copy
  }
  public func isOverdue(_ today: Day = .today) -> Bool { isOpen && due.map { $0 < today } ?? false }
  /// "Today, 9:30 to 10:00", "Fri 25 Dec" or "No date".
  public func when(_ today: Day = .today) -> String { Self.when(due, time, endTime, today: today) ?? "No date" }
  static func when(_ due: Day?, _ time: Clock?, _ end: Clock?, today: Day) -> String? {
    guard let due else { return nil }
    guard let time else { return due.name(today: today) }
    return "\(due.name(today: today)), \(time.label)" + (end.map { " to \($0.label)" } ?? "")
  }
}

public func newID() -> String { UUID().uuidString.lowercased() }
