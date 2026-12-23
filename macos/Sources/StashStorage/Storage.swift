import Foundation
import OSLog
import Observation
import StashDocument
import StashModel

/// Keeps a `Library` in a folder: loads it once and then saves every change in the background.
@MainActor @Observable
public final class Storage {
  /// Set while something isn't saved. It is still in the app, so nothing is lost before quitting.
  public private(set) var problem: String?
  /// What was typed in an open note and isn't in the library yet.
  @ObservationIgnored public var draft: (String) -> (title: String, content: Node)? = { _ in nil }

  /// Everything about syncing is in Sync.swift.
  public internal(set) var sync = SyncState()
  /// Called right after synced changes were put into the library.
  @ObservationIgnored public var onSynced: () -> Void = {}
  @ObservationIgnored var automaticSync: Task<Void, Never>?
  @ObservationIgnored var lastChange = ContinuousClock.now

  enum Key: Hashable { case notebooks, note(String), projects, habits, dayOrder, synced, deleted }
  let file: LibraryFile
  let library: Library
  @ObservationIgnored let queue: SaveQueue<Key>

  // What the library file holds, to build on it and to send only what changed.
  @ObservationIgnored var stored = Contents()
  @ObservationIgnored var changedProjects: Set<String> = []
  @ObservationIgnored var changedTasks: Set<String> = []
  @ObservationIgnored var changedHabits: Set<String> = []
  @ObservationIgnored var changedCheckIns: Set<CheckInKey> = []
  /// Records the library refused, and why. Their next change, or trying again, saves them once more.
  @ObservationIgnored private var refused: [Refusal: String] = [:]
  private enum Refusal: Hashable { case notebooks, note(String), project(String), task(String), habit(String), checkIn(CheckInKey) }

  struct CheckInKey: Hashable { let habit: String, day: Day }
  struct StoredNote { var revision: Int64, note: Note? }
  struct Contents {
    var notes: [String: StoredNote] = [:]
    var notebooks: [String: NotebookRecord] = [:], preferences: Int64 = 0, appearance = JSONValue.null
    var projects: [String: ProjectRecord] = [:], tasks: [String: TaskRecord] = [:]
    var habits: [String: HabitRecord] = [:], checkIns: [CheckInKey: CheckInRecord] = [:]
  }

  private init(_ file: LibraryFile, _ library: Library, _ stored: Contents, _ queue: SaveQueue<Key>) {
    (self.file, self.library, self.stored, self.queue) = (file, library, stored, queue)
    queue.onStatus = { [weak self] status in self?.statusChanged(status) }
    library.onChange = { [weak self] in self?.changed($0) }
  }
  deinit { automaticSync?.cancel() }

  // MARK: Opening

  /// Opens the library in a folder, or makes a new one, and shows it.
  public static func open(_ folder: URL, in library: Library, idle: Duration = .milliseconds(750), longest: Duration = .seconds(2)) async throws -> Storage {
    let file = LibraryFile(folder: folder)
    let (stored, loaded) = try await read(file, places: dayOrder(file))
    let sync: SyncRecord = try await file.call("sync_status")
    library.load(loaded.library())
    let storage = Storage(file, library, stored, SaveQueue(idle: idle, longest: longest, urgent: .notebooks))
    storage.showSync(sync)
    storage.scheduleSync()
    Task.detached(priority: .utility) {
      let _: Bool? = try? await file.call("build_search_index")
    }
    return storage
  }
  /// Everything in the file, besides the contents of notes.
  nonisolated static func read(_ file: LibraryFile, places: [String: Int]) async throws -> (Contents, Loaded) {
    let (main, appearance): (LibraryRecord, JSONValue) = try await file.call("library") { data in
      (try LibraryFile.decode(data), try JSONValue(data: data)["ok"]?["appearance"] ?? .null)
    }
    async let projects: ProjectsRecord = file.call("projects")
    async let habits: HabitsRecord = file.call("habits")
    async let lists: [ChecklistRecord] = file.call("checklists")
    async let days: [ActivityRecord] = file.call("activity")
    return try await read(main, appearance, projects, habits, lists, days, places)
  }
  struct Loaded {
    var notebooks: [Notebook], notes: [Note], projects: [Project], tasks: [TaskItem], habits: [Habit]
    var checkIns: [String: [Day: CheckIn]], days: [Day: Int]
    @MainActor func library() -> Library {
      let library = Library(notebooks: notebooks, notes: notes, projects: projects, tasks: tasks, habits: habits, checkIns: checkIns)
      library.noteDays = days
      library.storedNotes = Set(notes.map(\.id))
      return library
    }
  }
  /// Turns the records into what the app shows, away from the main thread.
  private nonisolated static func read(
    _ main: LibraryRecord, _ appearance: JSONValue, _ projects: ProjectsRecord, _ habits: HabitsRecord, _ lists: [ChecklistRecord],
    _ days: [ActivityRecord], _ places: [String: Int]
  ) async -> (Contents, Loaded) {
    var stored = Contents()
    (stored.preferences, stored.appearance) = (main.preferencesRevision, appearance)
    stored.notebooks = Dictionary(uniqueKeysWithValues: main.notebooks.map { ($0.id, $0) })
    stored.projects = Dictionary(uniqueKeysWithValues: projects.projects.map { ($0.id, $0) })
    stored.tasks = Dictionary(uniqueKeysWithValues: projects.tasks.map { ($0.id, $0) })
    stored.habits = Dictionary(uniqueKeysWithValues: habits.habits.map { ($0.id, $0) })

    let progress = Dictionary(uniqueKeysWithValues: lists.map { ($0.id, Note.Progress(done: $0.done, total: $0.total)) })
    let notes = main.notes.map { record in
      var note = Note(record, progress: progress[record.id])
      note.isLinked = record.source != nil
      stored.notes[record.id] = StoredNote(revision: record.revision, note: note)
      return note
    }
    let tasks = projects.tasks.filter { $0.deletedAt == nil }.compactMap { record in
      var task = TaskItem(record)
      task?.dayOrder = places[record.id]
      return task
    }
    var checkIns: [String: [Day: CheckIn]] = [:]
    for record in habits.checkins {
      guard let day = Day(record.date) else { continue }
      stored.checkIns[CheckInKey(habit: record.habitId, day: day)] = record
      let checkIn = CheckIn(isDone: record.done, note: record.note)
      if checkIn != CheckIn(), stored.habits[record.habitId]?.deletedAt == nil { checkIns[record.habitId, default: [:]][day] = checkIn }
    }
    let loaded = Loaded(
      notebooks: main.notebooks.map(Notebook.init), notes: notes, projects: projects.projects.filter { $0.deletedAt == nil }.map(Project.init),
      tasks: tasks, habits: habits.habits.filter { $0.deletedAt == nil }.compactMap(Habit.init), checkIns: checkIns,
      days: Dictionary(days.map { ($0.date, $0.notes) }, uniquingKeysWith: +))
    return (stored, loaded)
  }

  /// Puts a note's content into the library, if it isn't there yet.
  public func load(_ id: String) async throws {
    var content: Node, revision: Int64?
    repeat {
      guard library.note(id)?.content == nil else { return }
      revision = stored.notes[id]?.revision
      content = try await file.content(of: id)
      // A sync may have changed the note while it was being read.
    } while revision != stored.notes[id]?.revision
    guard library.note(id)?.content == nil else { return }
    library.adopt(id) { $0.content = content }
    stored.notes[id]?.note?.content = content
  }
  /// Counts the notes edited on each day again.
  public func refreshActivity() async throws {
    try? await queue.flush()
    let days: [ActivityRecord] = try await file.call("activity")
    library.noteDays = Dictionary(days.map { ($0.date, $0.notes) }, uniquingKeysWith: +)
  }

  // MARK: Saving

  /// An open note was typed in. Its text is read when it is saved, so this costs nothing.
  public func typed(in id: String) { changed(.note(id)) }
  /// Saves everything now. False when something could not be saved.
  @discardableResult
  public func save() async -> Bool {
    // Something may change while the rest is being saved.
    repeat { do { try await queue.flush() } catch { break } } while queue.status == .saving
    return problem == nil
  }
  /// What was chosen in Settings.
  public var preferences: Preferences {
    get { Preferences(stored.appearance) }
    set {
      guard newValue != preferences else { return }
      stored.appearance = newValue.written(over: stored.appearance.isNull ? Self.firstAppearance : stored.appearance)
      changed(.notebooks)
    }
  }
  /// Tries again what could not be saved.
  @discardableResult
  public func retry() async -> Bool {
    for refusal in refused.keys {
      switch refusal {
      case .notebooks: changed(.notebooks)
      case .note(let id): changed(.note(id))
      case .project(let id): changed(.project(id))
      case .task(let id): changed(.task(id))
      case .habit(let id): changed(.habit(id))
      case .checkIn(let key): changed(.checkIn(key.habit, key.day))
      }
    }
    return await save()
  }

  func changed(_ change: LibraryChange) {
    lastChange = .now
    switch change {
    case .notebooks: add(.notebooks, saveNotebooks)
    case .note(let id): add(.note(id)) { [weak self] in try await self?.saveNote(id, $0) }
    case .project(let id):
      changedProjects.insert(id)
      add(.projects, saveProjects)
    case .task(let id):
      changedTasks.insert(id)
      add(.projects, saveProjects)
    case .habit(let id):
      changedHabits.insert(id)
      add(.habits, saveHabits)
    case .checkIn(let habit, let day):
      changedCheckIns.insert(CheckInKey(habit: habit, day: day))
      add(.habits, saveHabits)
    case .dayOrder: add(.dayOrder, saveDayOrder)
    }
  }
  /// What a save sent. It stays the same when the save is repeated, so that a save that did
  /// arrive is recognized and not made twice.
  private final class Attempt { var input: Any? }
  private func add(_ key: Key, _ save: @escaping (Attempt) async throws -> Void) {
    let attempt = Attempt()
    queue.add(key) { try await save(attempt) }
  }
  private func statusChanged(_ status: SaveQueue<Key>.Status) {
    if status == .saved { showProblem() }
  }
  private func showProblem(_ failure: String? = nil) {
    let problem = failure ?? refused.values.first
    if problem != self.problem { self.problem = problem }
  }
  /// A record the library refuses must not keep the others from being saved. When the file itself
  /// fails, everything waits.
  private func attempt(_ refusals: [Refusal], _ title: String, _ save: () async throws -> Void) async throws {
    let name = title.count > 40 ? title.prefix(38) + "…”" : title
    do {
      try await save()
      refusals.forEach { refused[$0] = nil }
    } catch let error as StorageError where !error.isFile {
      refusals.forEach { refused[$0] = "\(name): \(error.localizedDescription)" }
      showProblem()
    } catch {
      showProblem(error.localizedDescription)
      throw error
    }
  }

  private struct NoteInput {
    let note: Note, hasContent: Bool, revision: Int64
    let operation = newID()
    func data() throws -> Data {
      var input: [String: JSONValue] = [
        "id": .string(note.id), "title": .string(note.title), "notebookIds": .array(note.notebookIDs.map { .string($0) }),
        "quickAccess": .bool(note.isQuickAccess), "tags": .array(note.tags.map { .string($0) }), "text": .string(""),
        "pinned": .bool(note.isPinned), "trashed": .bool(note.isTrashed), "status": note.status.map { .string($0.rawValue) } ?? .null,
        "expectedRevision": .int(Int(revision)), "operationId": .string(operation),
      ]
      if hasContent, let content = note.content { (input["content"], input["text"]) = (content.json, .string(content.plainText)) }
      return try JSONValue.object(input).data()
    }
  }
  private func saveNote(_ id: String, _ attempt: Attempt) async throws {
    if attempt.input == nil {
      guard var note = library.note(id) else { return }
      if let draft = draft(id) { (note.title, note.content) = (draft.title, draft.content) }
      let old = stored.notes[id]
      // A new note is only kept once there is something in it.
      if old == nil, note.title.isEmpty, note.content == Schema.notes.emptyDocument { return }
      let hasContent = note.content != nil && note.content !== old?.note?.content
      if !hasContent, let old = old?.note, old.hasSameDetails(as: note) { return }
      attempt.input = NoteInput(note: note, hasContent: hasContent, revision: old?.revision ?? 0)
    }
    let input = attempt.input as! NoteInput
    try await self.attempt([.note(id)], "“\(input.note.displayTitle)”") {
      let saved: SavedNote = try await file.call("save_note", input.data, reply: LibraryFile.decode)
      stored.notes[id] = StoredNote(revision: saved.revision, note: input.note)
      library.storedNotes.insert(id)
      if input.hasContent { library.adopt(id) { $0.tags = saved.tags } }
    }
  }

  private func saveNotebooks(_ attempt: Attempt) async throws {
    struct Input: Encodable { let notebooks: [NotebookRecord], expectedRevision: Int64, operationId = newID() }
    if attempt.input == nil {
      let input = Input(
        notebooks: library.notebooks.map { NotebookRecord($0, over: stored.notebooks[$0.id]) }, expectedRevision: stored.preferences)
      attempt.input = input
    }
    try await self.attempt([.notebooks], "Notebooks") {
      let (input, appearance) = (attempt.input as! Input, stored.appearance)
      let saved: Saved = try await file.call("save_preferences", {
        // With all the settings that only the current app has.
        var object = try JSONValue(data: JSONEncoder().encode(input)).object!
        object["appearance"] = appearance.isNull ? Self.firstAppearance : appearance
        return try JSONValue.object(object).data()
      }, reply: LibraryFile.decode)
      stored.preferences = saved.revision
      if stored.appearance.isNull { stored.appearance = Self.firstAppearance }
      for notebook in input.notebooks { stored.notebooks[notebook.id] = notebook }
    }
  }
  /// The settings a library has to have.
  nonisolated static let firstAppearance = JSONValue.object([
    "noteFont": .string("system"), "codeFont": .string("sf-mono"), "size": .int(17), "width": .int(80),
  ])

  private func saveProjects(_ attempt: Attempt) async throws {
    struct Input: Encodable { var projects: [Outgoing<ProjectRecord>], tasks: [Outgoing<TaskRecord>] }
    if attempt.input == nil {
      var last = stored.projects.values.map(\.sort).max() ?? 0
      let projects = changedProjects.sorted().compactMap { id -> Outgoing<ProjectRecord>? in
        let old = stored.projects[id]
        guard let project = library.project(id) else { return old.map { Outgoing(record: $0, revision: $0.revision, isDeleted: true) } }
        if old == nil { last += 1 }
        return Outgoing(record: ProjectRecord(project, over: old, sort: last), revision: old?.revision ?? 0, isDeleted: false)
      }
      let tasks = changedTasks.sorted().compactMap { id -> Outgoing<TaskRecord>? in
        let old = stored.tasks[id]
        guard let task = library.task(id) else { return old.map { Outgoing(record: $0, revision: $0.revision, isDeleted: true) } }
        return Outgoing(record: TaskRecord(task, over: old), revision: old?.revision ?? 0, isDeleted: false)
      }
      (changedProjects, changedTasks) = ([], [])
      attempt.input = Input(projects: projects, tasks: tasks)
    }
    func send(_ input: Input) async throws {
      let saved: ProjectsRecord = try await file.call("save_projects", input)
      for record in saved.projects { stored.projects[record.id] = record }
      for record in saved.tasks {
        stored.tasks[record.id] = record
        library.adopt(task: record.id) { $0.workStart = record.workStart }
      }
    }
    let input = attempt.input as! Input
    guard !input.projects.isEmpty || !input.tasks.isEmpty else { return }
    do {
      try await send(input)
      input.projects.forEach { refused[.project($0.record.id)] = nil }
      input.tasks.forEach { refused[.task($0.record.id)] = nil }
    } catch let error as StorageError where !error.isFile {
      // The library takes all of them or none. One by one, only those with something wrong stay behind.
      for project in input.projects {
        try await self.attempt([.project(project.record.id)], "“\(project.record.name)”") { try await send(Input(projects: [project], tasks: [])) }
      }
      for task in input.tasks {
        try await self.attempt([.task(task.record.id)], "“\(task.record.title)”") { try await send(Input(projects: [], tasks: [task])) }
      }
    } catch {
      showProblem(error.localizedDescription)
      throw error
    }
  }

  private func saveHabits(_ attempt: Attempt) async throws {
    struct Input: Encodable { var habits: [Outgoing<HabitRecord>], checkins: [Outgoing<CheckInRecord>] }
    if attempt.input == nil {
      var last = stored.habits.values.map(\.sort).max() ?? 0
      let habits = changedHabits.sorted().compactMap { id -> Outgoing<HabitRecord>? in
        let old = stored.habits[id]
        guard let habit = library.habit(id) else { return old.map { Outgoing(record: $0, revision: $0.revision, isDeleted: true) } }
        if old == nil { last += 1 }
        return Outgoing(record: HabitRecord(habit, over: old, sort: last), revision: old?.revision ?? 0, isDeleted: false)
      }
      // Those of a deleted habit stay, for when it comes back.
      let checkIns = changedCheckIns.filter { library.habit($0.habit) != nil }.map { key in
        let old = stored.checkIns[key], new = library.checkIn(key.habit, key.day), revision = old?.revision ?? 0
        let record = CheckInRecord(habitId: key.habit, date: key.day.text, done: new.isDone, note: new.note, revision: revision)
        return Outgoing(record: record, revision: revision, isDeleted: false)
      }
      (changedHabits, changedCheckIns) = ([], [])
      attempt.input = Input(habits: habits, checkins: checkIns)
    }
    func send(_ input: Input) async throws {
      let saved: HabitsRecord = try await file.call("save_habits", input)
      for record in saved.habits { stored.habits[record.id] = record }
      for record in saved.checkins { if let day = Day(record.date) { stored.checkIns[CheckInKey(habit: record.habitId, day: day)] = record } }
    }
    func key(_ record: CheckInRecord) -> CheckInKey { CheckInKey(habit: record.habitId, day: Day(record.date)!) }
    let input = attempt.input as! Input
    guard !input.habits.isEmpty || !input.checkins.isEmpty else { return }
    do {
      try await send(input)
      input.habits.forEach { refused[.habit($0.record.id)] = nil }
      input.checkins.forEach { refused[.checkIn(key($0.record))] = nil }
    } catch let error as StorageError where !error.isFile {
      for habit in input.habits {
        try await self.attempt([.habit(habit.record.id)], "“\(habit.record.name)”") { try await send(Input(habits: [habit], checkins: [])) }
      }
      for checkIn in input.checkins {
        let name = library.habit(checkIn.record.habitId)?.name ?? "Habit"
        try await self.attempt([.checkIn(key(checkIn.record))], "“\(name)”") { try await send(Input(habits: [], checkins: [checkIn])) }
      }
    } catch {
      showProblem(error.localizedDescription)
      throw error
    }
  }

  // The order of tasks on a day has no field in the library yet, so it stays on this Mac.

  private func saveDayOrder(_ attempt: Attempt) async throws {
    let places = Dictionary(uniqueKeysWithValues: library.tasks.compactMap { task in task.dayOrder.map { (task.id, $0) } })
    let url = Self.dayOrderFile(file)
    do {
      try await Task.detached { try JSONEncoder().encode(places).write(to: url, options: .atomic) }.value
    } catch {
      showProblem(error.localizedDescription)
      throw error
    }
  }
  /// A damaged file only costs the order, so it doesn't keep the library from opening.
  private nonisolated static func dayOrder(_ file: LibraryFile) async -> [String: Int] {
    let url = dayOrderFile(file)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return [:] }
    do { return try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: url)) } catch {
      Logger(subsystem: "local.upnote2.native", category: "storage").error("The order of tasks on their days could not be read: \(error)")
      return [:]
    }
  }
  private nonisolated static func dayOrderFile(_ file: LibraryFile) -> URL { file.folder.appending(path: "day-order.json") }
}

extension Note {
  /// Everything that is saved besides the content.
  func hasSameDetails(as other: Note) -> Bool {
    title == other.title && notebookIDs == other.notebookIDs && status == other.status && isPinned == other.isPinned
      && isQuickAccess == other.isQuickAccess && isTrashed == other.isTrashed
  }
}
