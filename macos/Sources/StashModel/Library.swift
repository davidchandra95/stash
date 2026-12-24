import Foundation
import Observation
import StashDocument

public enum NoteScope: Hashable, Sendable {
  case all, quickAccess, trash
  case notebook(String)
}
public enum NoteSort: String, CaseIterable, Identifiable, Sendable {
  case edited, title, pinned
  public var id: Self { self }
  public var label: String {
    switch self {
    case .edited: "Last edited"
    case .title: "Title"
    case .pinned: "Pinned first"
    }
  }
}
public struct NoteFilter: Equatable, Sendable {
  public var isPinned = false
  public var hasOpenTasks = false
  public var status: NoteStatus?
  public var tag: String?
  public init() {}
  public var isActive: Bool { self != NoteFilter() }
}
public enum TaskList: String, CaseIterable, Identifiable, Sendable {
  case today, next7, inbox, high, completed
  public var id: Self { self }
  public var label: String {
    switch self {
    case .today: "Today"
    case .next7: "Next 7 days"
    case .inbox: "Inbox"
    case .high: "High priority"
    case .completed: "Completed"
    }
  }
}
public struct TaskSection: Identifiable, Equatable {
  /// What dragging a task inside it changes.
  public enum Order: Equatable, Sendable {
    /// Finished tasks stay where they are.
    case fixed
    /// The place in the Inbox or project.
    case byHand
    /// The place on a day. Tasks from other days move to it. Nil is the overdue tasks, which only change places.
    case onDay(Day?)
  }
  public let title: String
  public let tasks: [TaskItem]
  public let order: Order
  public var id: String { title }
  public init(title: String, tasks: [TaskItem], order: Order = .fixed) { (self.title, self.tasks, self.order) = (title, tasks, order) }
}

/// Something in the library that was added, changed or removed.
public enum LibraryChange: Hashable, Sendable {
  case notebooks
  case note(String), project(String), task(String), habit(String)
  case checkIn(String, Day)
  /// The places of tasks on their days.
  case dayOrder
}

/// Everything the app shows. All of it is in memory and every change is reported, so that
/// the storage can save it. Without storage nothing is kept.
@MainActor @Observable
public final class Library {
  public private(set) var notebooks: [Notebook]
  public private(set) var notes: [Note]
  public private(set) var projects: [Project]
  public private(set) var tasks: [TaskItem]
  /// Keep the last label of a deleted task for existing links without making it actionable.
  package var deletedTaskTitles: [String: String] = [:]
  public private(set) var habits: [Habit]
  /// By habit and day. Days without any are left out.
  public private(set) var checkIns: [String: [Day: CheckIn]]

  @ObservationIgnored public var onChange: ((LibraryChange) -> Void)?
  /// Notes that are in the library file.
  @ObservationIgnored public var storedNotes: Set<String> = []
  /// How many notes were edited on each day. Nil without storage.
  public var noteDays: [Day: Int]?
  private func report(_ change: LibraryChange) { onChange?(change) }

  public init(
    notebooks: [Notebook] = [], notes: [Note] = [], projects: [Project] = [], tasks: [TaskItem] = [], habits: [Habit] = [],
    checkIns: [String: [Day: CheckIn]] = [:]
  ) {
    (self.notebooks, self.notes, self.projects, self.tasks) = (notebooks, notes, projects, tasks)
    (self.habits, self.checkIns) = (habits, checkIns)
    numberTasks()
  }
  /// Shows what a library file holds. Nothing is reported.
  public func load(_ other: Library) {
    (notebooks, notes, projects, tasks) = (other.notebooks, other.notes, other.projects, other.tasks)
    deletedTaskTitles = other.deletedTaskTitles
    (habits, checkIns, noteDays, storedNotes) = (other.habits, other.checkIns, other.noteDays, other.storedNotes)
    numberTasks()
  }
  private func numberTasks() {
    ends = (tasks.compactMap(\.sort).min() ?? 0, tasks.compactMap(\.sort).max() ?? 0)
    for index in tasks.indices where tasks[index].sort == nil { tasks[index].sort = last() }
  }

  // MARK: Notebooks

  public func notebook(_ id: String?) -> Notebook? { notebooks.first { $0.id == id } }
  public func notebook(of note: Note) -> Notebook? { note.notebookIDs.first.flatMap { notebook($0) } }
  public func children(of id: String?) -> [Notebook] { notebooks.filter { $0.parentID == id } }
  /// Keep library order among siblings. A linked folder can start inside a
  /// regular notebook, so promote it when only linked destinations are allowed.
  public func notebooksInOrder(linked: Bool? = nil) -> [(notebook: Notebook, depth: Int)] {
    let allowed = notebooks.filter { book in linked.map { $0 == (book.rootID != nil) } ?? true }
    let ids = Set(allowed.map(\.id))
    let children = Dictionary(grouping: allowed) { $0.parentID.flatMap { ids.contains($0) ? $0 : nil } }
    var stack = (children[nil] ?? []).reversed().map { ($0, 0) }
    var result: [(Notebook, Int)] = []
    while let (book, depth) = stack.popLast() {
      result.append((book, depth))
      for child in (children[book.id] ?? []).reversed() { stack.append((child, depth + 1)) }
    }
    return result
  }

  /// Ordered from the top notebook through the selection.
  public func notebookPath(to id: String) -> [Notebook] {
    var path: [Notebook] = [], seen: Set<String> = []
    var next = notebook(id)
    while let book = next, seen.insert(book.id).inserted {
      path.append(book)
      next = notebook(book.parentID)
    }
    return path.reversed()
  }
  public func root(of id: String) -> String { notebookPath(to: id).first?.id ?? id }
  /// The notebook and everything inside it.
  private func family(of id: String) -> Set<String> {
    var found: Set<String> = [id], queue = [id]
    while let next = queue.popLast() {
      for child in children(of: next) where found.insert(child.id).inserted { queue.append(child.id) }
    }
    return found
  }
  @discardableResult
  public func addNotebook(named name: String, tint: Tint, parentID: String? = nil) -> Notebook {
    let notebook = Notebook(name: name, tint: tint, parentID: parentID)
    notebooks.append(notebook)
    report(.notebooks)
    return notebook
  }

  public func updateNotebook(_ id: String, _ change: (inout Notebook) -> Void) {
    guard let index = notebooks.firstIndex(where: { $0.id == id }) else { return }
    var notebook = notebooks[index]
    change(&notebook)
    guard notebook != notebooks[index] else { return }
    notebooks[index] = notebook
    report(.notebooks)
  }
  /// Where deleting a notebook leaves the ones inside it and its notes.
  public struct NotebookDeletion: Equatable, Sendable {
    /// Otherwise the notebooks inside move up to where it was.
    public var includesChildren = false
    /// To the trash. Otherwise they only leave the notebook.
    public var trashesNotes = false
    public init(includesChildren: Bool = false, trashesNotes: Bool = false) { (self.includesChildren, self.trashesNotes) = (includesChildren, trashesNotes) }
  }
  public func notebooks(removedBy deletion: NotebookDeletion, of id: String) -> Set<String> { deletion.includesChildren ? family(of: id) : [id] }
  public func notes(inNotebooks ids: Set<String>) -> [Note] { notes.filter { !$0.isTrashed && !ids.isDisjoint(with: $0.notebookIDs) } }
  /// Nothing is reported: the storage deletes a notebook in the file by itself.
  public func deleteNotebook(_ id: String, _ deletion: NotebookDeletion) {
    guard let deleted = notebook(id) else { return }
    let removed = notebooks(removedBy: deletion, of: id)
    notebooks.removeAll { removed.contains($0.id) }
    for index in notebooks.indices where notebooks[index].parentID == id { notebooks[index].parentID = deleted.parentID }
    for index in notes.indices where !removed.isDisjoint(with: notes[index].notebookIDs) {
      notes[index].notebookIDs.removeAll { removed.contains($0) }
      if deletion.trashesNotes { notes[index].isTrashed = true }
    }
  }

  // MARK: Notes

  public func note(_ id: String) -> Note? { notes.first { $0.id == id } }
  /// A save may run off the main thread. Capture the current values, never the live library.
  package var referenceTitles: ReferenceTitle {
    { [notes, tasks, deletedTaskTitles] node in
      guard let id = node.referenceID else { return nil }
      if node.type.name == "noteReference" { return notes.first { $0.id == id }?.displayTitle }
      return tasks.first { $0.id == id }?.title ?? deletedTaskTitles[id]
    }
  }

  /// Unopened notes already have the stored search text. For loaded links, follow renames.
  public func preview(of note: Note) -> String {
    guard note.hasReferences, let content = note.content else { return note.text }
    return Note.oneLine(content.plainText(titles: referenceTitles))
  }

  /// Every note outside the trash, last edited first.
  public var recentNotes: [Note] { notes.filter { !$0.isTrashed }.sorted { $0.updated > $1.updated } }
  public var noteTags: [String] { Set(notes.filter { !$0.isTrashed }.flatMap(\.tags)).sorted() }

  public func notes(in scope: NoteScope, filter: NoteFilter = .init(), sort: NoteSort = .edited) -> [Note] {
    let family: Set<String> = if case .notebook(let id) = scope { family(of: id) } else { [] }
    let found = notes.filter { note in
      let inScope =
        switch scope {
        case .all: !note.isTrashed
        case .quickAccess: !note.isTrashed && note.isQuickAccess
        case .trash: note.isTrashed
        case .notebook: !note.isTrashed && !family.isDisjoint(with: note.notebookIDs)
        }
      return inScope && (!filter.isPinned || note.isPinned)
        && (!filter.hasOpenTasks || note.progress.map { $0.done < $0.total } ?? false)
        && (filter.status == nil || note.status == filter.status)
        && (filter.tag == nil || note.tags.contains(filter.tag!))
    }
    return found.sorted { a, b in
      switch sort {
      case .title:
        let order = a.displayTitle.localizedStandardCompare(b.displayTitle)
        return order == .orderedSame ? a.updated > b.updated : order == .orderedAscending
      case .pinned where a.isPinned != b.isPinned: return a.isPinned
      default: return a.updated > b.updated
      }
    }
  }

  @discardableResult
  public func addNote(titled title: String = "", in notebookID: String?) -> Note {
    var note = Note(
      title: title, notebookIDs: notebookID.map { [$0] } ?? [], content: Schema.notes.emptyDocument)
    note.isLinked = notebook(notebookID)?.rootID != nil
    add(note)
    return note
  }
  public func add(_ note: Note) {
    notes.append(note)
    report(.note(note.id))
  }
  public func updateNote(_ id: String, _ change: (inout Note) -> Void) {
    guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
    var note = notes[index]
    change(&note)
    guard note != notes[index] else { return }
    notes[index] = note
    report(.note(id))
  }
  /// What the storage read or worked out. It is saved already.
  public func adopt(_ id: String, _ change: (inout Note) -> Void) {
    guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
    var note = notes[index]
    change(&note)
    if note != notes[index] { notes[index] = note }
  }
  /// Removes a new note that nothing was written in. One that was saved before stays.
  public func discardNote(_ id: String) { if !storedNotes.contains(id) { notes.removeAll { $0.id == id } } }

  // MARK: Projects

  public func project(_ id: String?) -> Project? { projects.first { $0.id == id } }
  public func add(_ project: Project) {
    projects.append(project)
    report(.project(project.id))
  }
  public func updateProject(_ id: String, _ change: (inout Project) -> Void) {
    guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
    var project = projects[index]
    change(&project)
    guard project != projects[index] else { return }
    projects[index] = project
    report(.project(id))
  }
  /// Its tasks go along, or back to the Inbox. Returns what brings everything back.
  public func deleteProject(_ id: String, withTasks: Bool) -> (() -> Void)? {
    guard let index = projects.firstIndex(where: { $0.id == id }) else { return nil }
    let project = projects.remove(at: index)
    let own = tasks.filter { $0.projectID == id }, ids = Set(own.map(\.id))
    if withTasks {
      for task in own { deletedTaskTitles[task.id] = task.title }
      tasks.removeAll { ids.contains($0.id) }
    } else {
      for index in tasks.indices where ids.contains(tasks[index].id) { tasks[index].projectID = nil }
    }
    func reportAll() {
      report(.project(id))
      ids.forEach { report(.task($0)) }
    }
    reportAll()
    return { [weak self] in
      guard let self else { return }
      defer { reportAll() }
      projects.insert(project, at: min(index, projects.count))
      if withTasks {
        for task in own { deletedTaskTitles[task.id] = nil }
        return tasks += own
      }
      for index in tasks.indices where ids.contains(tasks[index].id) && tasks[index].projectID == nil && tasks[index].notebookID == nil { tasks[index].projectID = id }
    }
  }
  public func summaries(today: Day = .today) -> [ProjectSummary] {
    var counts: [String: (done: Int, total: Int, overdue: Int)] = [:]
    for task in tasks {
      guard let id = task.projectID, !task.isCancelled else { continue }
      counts[id, default: (0, 0, 0)].total += 1
      if task.isOverdue(today) { counts[id]!.overdue += 1 }
      if task.isDone { counts[id]!.done += 1 }
    }
    return projects.map { ProjectSummary($0, done: counts[$0.id]?.done ?? 0, total: counts[$0.id]?.total ?? 0, overdue: counts[$0.id]?.overdue ?? 0, today: today) }
  }
  /// A project's tasks, the open ones first.
  public func tasks(in projectID: String) -> [TaskItem] {
    tasks.filter { $0.projectID == projectID }.sorted { $0.isOpen != $1.isOpen ? $0.isOpen : Self.byHand($0, $1) }
  }

  // MARK: Tasks

  public func task(_ id: String?) -> TaskItem? { tasks.first { $0.id == id } }
  public var taskTags: [String] { Set(tasks.flatMap(\.tags) + noteTags).sorted() }

  /// The lowest and highest place in use.
  @ObservationIgnored private var ends = (first: 0.0, last: 0.0)
  private func first() -> Double { ends.first -= 1; return ends.first }
  private func last() -> Double { ends.last += 1; return ends.last }

  /// A new task goes on top.
  public func add(_ task: TaskItem) {
    var task = task
    task.sort = task.sort ?? first()
    deletedTaskTitles[task.id] = nil
    tasks.append(task)
    report(.task(task.id))
    if task.dayOrder != nil { report(.dayOrder) }
  }
  public func updateTask(_ id: String, _ change: (inout TaskItem) -> Void) {
    guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
    let old = tasks[index]
    var task = old
    change(&task)
    guard task != old else { return }
    // Somewhere else it has no place yet: last in a project, and by its time on a day.
    if task.projectID != old.projectID { task.sort = last() }
    if (task.due, task.time) != (old.due, old.time) { task.dayOrder = nil }
    replace(index, with: task)
  }
  private func replace(_ index: Int, with task: TaskItem) {
    var old = tasks[index]
    var task = task
    task.reconcileWork(from: old)
    guard task != old else { return }
    tasks[index] = task
    if old.dayOrder != task.dayOrder { report(.dayOrder) }
    old.dayOrder = task.dayOrder
    if old != task { report(.task(task.id)) }
  }
  /// Marks a task done. One that repeats moves to its next day instead and leaves a done copy behind.
  /// Returns the copy.
  @discardableResult
  public func complete(_ id: String, today: Day? = nil, now: Date = Date()) -> TaskItem? {
    guard let task = task(id), !task.isDone else { return nil }
    let work = task.repeats == nil || task.floatingTime == true ? nil : task.calendarWork
    let clock = work?.sourceClock ?? .local
    let current = today ?? clock.day(now)
    let anchor = work.map { clock.span($0).first } ?? task.due ?? current
    guard let next = task.repeats?.next(after: anchor, today: current) else {
      updateTask(id) { $0.completed = now }
      return nil
    }
    var done = task.copy()
    (done.completed, done.repeats) = (now, nil)
    updateTask(id) {
      if let work {
        let days = anchor.days(until: next.day)
        $0.setCalendarWork(work.shifted(days: days))
        if !work.linked { $0.due = task.due?.adding(days: days) }
      } else {
        $0.due = next.day
      }
      ($0.repeats, $0.stage) = (next.rule, .toDo)
      for index in $0.steps.indices { $0.steps[index].isDone = false }
    }
    tasks.append(done)
    report(.task(done.id))
    return done
  }
  /// Brings back a task exactly as it was, its place included.
  public func restore(_ task: TaskItem) {
    if let index = tasks.firstIndex(where: { $0.id == task.id }) { replace(index, with: task) }
  }
  /// Undo a calendar drop without reverting a later title or status edit.
  /// Inserting between rows can also have numbered previously unordered tasks.
  public func restoreSchedule(_ task: TaskItem, previousRows: [TaskItem] = []) {
    guard var current = self.task(task.id) else { return }
    (current.due, current.time, current.endTime) = (task.due, task.time, task.endTime)
    (current.work, current.floatingTime, current.dayOrder) = (task.work, task.floatingTime, task.dayOrder)
    restore(current)
    guard !previousRows.isEmpty else { return }
    let order = Dictionary(uniqueKeysWithValues: previousRows.map { ($0.id, $0.dayOrder) })
    var changed = tasks
    for index in changed.indices {
      if let previous = order[changed[index].id] { changed[index].dayOrder = previous }
    }
    if changed != tasks {
      tasks = changed
      report(.dayOrder)
    }
  }
  /// Puts a task between two others of its list.
  public func place(_ id: String, after: String?, before: String?) {
    _ = insert(id, after: after, before: before, within: nil)
  }
  /// Usually only one key changes. When two keys are equal or too close, remember
  /// the old keys so a board undo can restore the original list order exactly.
  private func insert(_ id: String, after: String?, before: String?, within projectID: String?) -> [String: Double] {
    guard let index = tasks.firstIndex(where: { $0.id == id }) else { return [:] }
    func middle() -> Double? {
      switch (task(after)?.sort, task(before)?.sort) {
      case (let above?, let below?):
        let middle = above / 2 + below / 2
        return above < middle && middle < below ? middle : nil
      case (let above?, nil): return above + 1 > above ? above + 1 : nil
      case (nil, let below?): return below - 1 < below ? below - 1 : nil
      case (nil, nil): return task(id)?.sort
      }
    }
    var previous: [String: Double] = [:]
    if middle() == nil {
      // No room left between them.
      let order = tasks.indices.filter { projectID == nil || tasks[$0].projectID == projectID }
        .sorted { Self.byHand(tasks[$0], tasks[$1]) }
      for (place, index) in order.enumerated() where tasks[index].sort != Double(place) {
        previous[tasks[index].id] = tasks[index].sort
        tasks[index].sort = Double(place)
        report(.task(tasks[index].id))
      }
      numberTasks()
    }
    guard let sort = middle(), tasks[index].sort != sort else { return previous }
    tasks[index].sort = sort
    report(.task(id))
    ends = (min(ends.first, sort), max(ends.last, sort))
    return previous
  }

  /// The index is a gap among the other cards in the destination column. A
  /// cancelled card stays cancelled when rearranging the Done column.
  public func moveCard(_ id: String, to column: TaskStage, in projectID: String, at index: Int) -> (() -> Void)? {
    guard TaskStage.columns.contains(column), project(projectID) != nil, let before = task(id) else { return nil }
    let cards = tasks(in: projectID).filter { $0.stage.column == column }
    let others = cards.filter { $0.id != id }
    let slot = max(0, min(index, others.count))
    if cards.firstIndex(where: { $0.id == id }) == slot { return nil }
    updateTask(id) {
      $0.projectID = projectID
      if $0.stage.column != column, column != .done { $0.stage = column }
    }
    // On a repeating task only the finished occurrence goes in Done.
    let occurrence = column == .done && before.isOpen ? complete(id) : nil
    let changed = insert(occurrence?.id ?? id, after: slot > 0 ? others[slot - 1].id : nil,
                         before: slot < others.count ? others[slot].id : nil, within: projectID)
    guard let after = task(id) else { return nil }
    return { [weak self] in
      guard let self, var current = task(id), current.projectID == projectID else { return }
      if let occurrence {
        deleteTask(occurrence.id)
        current.schedule = before.schedule
        (current.work, current.floatingTime, current.dayOrder) = (before.work, before.floatingTime, before.dayOrder)
        let checks = Dictionary(uniqueKeysWithValues: before.steps.map { ($0.id, $0.isDone) })
        for i in current.steps.indices {
          if let done = checks[current.steps[i].id] { current.steps[i].isDone = done }
        }
      }
      if current.stage == after.stage { current.restoreStatus(from: before) }
      (current.projectID, current.sort) = (before.projectID, before.sort)
      restore(current)
      if !changed.isEmpty {
        for (other, rank) in changed where other != id {
          updateTask(other) { $0.sort = rank }
        }
        numberTasks()
      }
    }
  }
  /// Puts the tasks of a day in this order. A task from another day moves to it and keeps its time.
  public func arrange(_ ids: [String], on day: Day?, in clock: CalendarClock = .local) {
    let places = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
    var changed = tasks
    var moved: [String] = []
    for index in changed.indices {
      guard let place = places[changed[index].id] else { continue }
      changed[index].dayOrder = place
      if let day, clock.due(of: changed[index]) != day {
        changed[index].moveDue(to: day, in: clock)
        moved.append(changed[index].id)
      }
    }
    guard changed != tasks else { return }
    tasks = changed
    moved.forEach { report(.task($0)) }
    report(.dayOrder)
  }
  @discardableResult
  public func deleteTask(_ id: String) -> TaskItem? {
    guard let index = tasks.firstIndex(where: { $0.id == id }) else { return nil }
    defer { report(.task(id)) }
    deletedTaskTitles[id] = tasks[index].title
    return tasks.remove(at: index)
  }

  static func byTime(_ a: TaskItem, _ b: TaskItem) -> Bool { TaskDates().byTime(a, b) }
  private static func byHand(_ a: TaskItem, _ b: TaskItem) -> Bool {
    if a.sort != b.sort { return a.sort ?? 0 < b.sort ?? 0 }
    if a.created != b.created { return a.created < b.created }
    return a.id < b.id
  }
  /// A day someone put in order keeps that order. What came later joins on top, or by its time.
  private static func arranged(_ tasks: [TaskItem], dates: TaskDates) -> [TaskItem] {
    let placed = tasks.enumerated().filter { $1.dayOrder != nil }
      .sorted { ($0.element.dayOrder!, $0.offset) < ($1.element.dayOrder!, $1.offset) }.map(\.element)
    if placed.isEmpty { return tasks }
    let new = tasks.filter { $0.dayOrder == nil }
    var result = placed
    for task in new where dates.time(task) != nil {
      let later = result.firstIndex { dates.time($0) != nil && dates.byTime(task, $0) }
      result.insert(task, at: later ?? result.count)
    }
    return new.filter { dates.time($0) == nil } + result
  }
  public func sections(_ list: TaskList, today: Day = .today, dates: TaskDates = .init()) -> [TaskSection] {
    let sorted = tasks.sorted(by: dates.byTime)
    let open = sorted.filter(\.isOpen)
    func section(_ title: String, _ tasks: [TaskItem], _ order: TaskSection.Order = .fixed) -> [TaskSection] {
      if tasks.isEmpty { return [] }
      let tasks =
        switch order {
        case .fixed: tasks
        case .byHand: tasks.sorted(by: Self.byHand)
        case .onDay: Self.arranged(tasks, dates: dates)
        }
      return [TaskSection(title: title, tasks: tasks, order: order)]
    }
    let overdue = section("Overdue", open.filter { dates.isOverdue($0, today: today) }, .onDay(nil))
    switch list {
    case .today:
      return overdue + section("Today", open.filter { dates.due($0) == today }, .onDay(today))
        + section("Done", sorted.filter { $0.isDone && dates.due($0) == today })
    case .next7:
      let days = (0..<7).compactMap { today.adding(days: $0) }
      return overdue + days.flatMap { day in section(day.name(today: today), open.filter { dates.due($0) == day }, .onDay(day)) }
    case .inbox:
      return section("Inbox", open.filter { $0.projectID == nil }, .byHand)
        + section(TaskStage.cancelled.label, sorted.filter { $0.projectID == nil && $0.isCancelled })
    case .high: return section("High priority", open.filter { $0.priority == .high }, .byHand)
    case .completed:
      return section("Completed", tasks.filter(\.isDone).sorted { $0.completed! > $1.completed! })
    }
  }
  /// Open tasks to find a time for: a deadline alone does not reserve time.
  public func unplanned(today: Day = .today) -> [TaskItem] {
    tasks.filter { $0.isOpen && $0.time == nil && $0.work == nil }.sorted(by: Self.byTime)
  }
  /// How many open tasks a list has.
  public func count(_ list: TaskList, today: Day = .today, dates: TaskDates = .init()) -> Int {
    if list == .completed { return 0 }
    let last = list == .next7 ? today.adding(days: 6) ?? today : today
    return tasks.count { task in
      guard task.isOpen else { return false }
      switch list {
      case .today, .next7: return dates.due(task).map { $0 <= last } ?? false
      case .inbox: return task.projectID == nil
      case .high: return task.priority == .high
      case .completed: return false
      }
    }
  }

  // MARK: Habits

  public func habit(_ id: String?) -> Habit? { habits.first { $0.id == id } }
  public func add(_ habit: Habit) {
    habits.append(habit)
    report(.habit(habit.id))
  }
  public func updateHabit(_ id: String, _ change: (inout Habit) -> Void) {
    guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
    var habit = habits[index]
    change(&habit)
    guard habit != habits[index] else { return }
    habits[index] = habit
    report(.habit(id))
  }
  /// Returns what brings it back with its check-ins.
  public func deleteHabit(_ id: String) -> (() -> Void)? {
    guard let index = habits.firstIndex(where: { $0.id == id }) else { return nil }
    let habit = habits.remove(at: index), days = checkIns.removeValue(forKey: id)
    report(.habit(id))
    return { [weak self] in
      guard let self else { return }
      habits.insert(habit, at: min(index, habits.count))
      checkIns[id] = days
      report(.habit(id))
    }
  }
  public func checkIn(_ id: String, _ day: Day) -> CheckIn { checkIns[id]?[day] ?? CheckIn() }
  /// Only for days from the start of the habit up to today.
  public func setCheckIn(_ id: String, _ day: Day, today: Day = .today, _ change: (inout CheckIn) -> Void) {
    guard let habit = habit(id), !habit.isArchived, day >= habit.start, day <= today else { return }
    let old = checkIn(id, day)
    var new = old
    change(&new)
    new.note = Habit.limited(new.note, to: Habit.maxNote)
    guard new != old else { return }
    checkIns[id, default: [:]][day] = new == CheckIn() ? nil : new
    report(.checkIn(id, day))
  }
  /// Weekly targets can be met on any day, so they have no daily quota.
  public func dailyProgress(on day: Day) -> (done: Int, total: Int) {
    var done = 0, total = 0
    for habit in habits where !habit.isArchived && habit.isDue(day) {
      if case .weekly = habit.frequency { continue }
      total += 1
      if checkIn(habit.id, day).isDone { done += 1 }
    }
    return (done, total)
  }
  /// The habits to do on a day, those for a number of times a week included.
  public func habits(on day: Day) -> [Habit] { habits.filter { !$0.isArchived && $0.isDue(day) } }

  /// Without storage a note counts only on the day it was last edited.
  public func activity() -> Activity {
    var activity = Activity()
    if let noteDays { for (day, count) in noteDays { activity.days[day, default: .init()].notes = count } }
    for note in notes where noteDays == nil && !note.isTrashed { activity.days[Day(note.updated), default: .init()].notes += 1 }
    for task in tasks { if let completed = task.completed { activity.days[Day(completed), default: .init()].tasks += 1 } }
    for days in checkIns.values { for (day, checkIn) in days where checkIn.isDone { activity.days[day, default: .init()].habits += 1 } }
    return activity
  }

  // MARK: Search

  public struct Results: Equatable {
    public var notes: [Note] = []
    public var tasks: [TaskItem] = []
    public var projects: [Project] = []
    public var habits: [Habit] = []
    public var isEmpty: Bool { notes.isEmpty && tasks.isEmpty && projects.isEmpty && habits.isEmpty }
  }
  /// Search just the body, as in the main app. Stop as soon as the list fills.
  public func searchBodies(_ query: String, limit: Int = 12) -> [Note] {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    return Array(recentNotes.lazy.filter { note in
      let text = self.preview(of: note)
      return words.allSatisfy { text.localizedStandardContains($0) }
    }.prefix(limit))
  }

  /// Notes, tasks, projects and habits that have every word. Matches in titles come first.
  public func search(_ query: String, limit: Int = 6) -> Results {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !words.isEmpty else { return Results(notes: Array(recentNotes.prefix(limit))) }
    func has(_ text: String) -> Bool { words.allSatisfy { text.localizedStandardContains($0) } }
    let found = recentNotes.filter { note in
      has(([note.title, preview(of: note)] + note.tags.map { "#\($0)" } + note.notebookIDs.compactMap { notebook($0)?.name })
        .joined(separator: " "))
    }
    let titled = found.filter { has($0.title) }, rest = found.filter { !has($0.title) }
    let tasks = tasks.filter { has(([$0.title, project($0.projectID)?.name ?? ""] + $0.tags.map { "#\($0)" }).joined(separator: " ")) }
      .sorted { $0.isOpen != $1.isOpen ? $0.isOpen : Self.byTime($0, $1) }
    return Results(
      notes: Array((titled + rest).prefix(limit)), tasks: Array(tasks.prefix(limit)),
      projects: Array(projects.filter { has($0.name) }.prefix(limit)), habits: Array(habits.filter { has($0.name) }.prefix(limit)))
  }
}
