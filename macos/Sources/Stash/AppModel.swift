import AppKit
import Combine
import OSLog
import StashDocument
import StashEditor
import StashModel
import StashStorage
import SwiftUI

enum Area: String, CaseIterable, Identifiable {
  case home, notes, tasks, projects, calendar, habits
  var id: Self { self }
  var title: String { rawValue.capitalized }
  var symbol: String {
    switch self {
    case .home: "house"
    case .notes: "notebook-pen"
    case .tasks: "circle-check"
    case .projects: "target"
    case .calendar: "calendar-days"
    case .habits: "flame"
    }
  }
}

struct Toast: Identifiable {
  let id = UUID()
  let message: String
  var undo: (() -> Void)?
  var viewCapture: (() -> Void)?
  /// What the button is called.
  var action = "Undo"
  /// It shows where it was asked for.
  enum Place: Equatable { case main, note(String), menuBar }
  var place = Place.main
}

/// What the window shows, and the actions shared by its screens, menus and shortcuts.
@MainActor @Observable
final class AppModel {
  enum Overlay { case quickAdd, search, bodySearch, project, editProject, habit, filter, settings }

  let library: Library
  /// Nil for the sample, which isn't saved.
  private(set) var storage: Storage?
  let pdfs = PDFDesk()
  private(set) var area = Area.home
  /// The open note. It covers the area it was opened from.
  private(set) var noteID: String?
  private(set) var tabs: [String] = []
  var showsNoteList = true
  /// The notes that links were followed from to get to a tab's note, the last one at the end.
  private var trails: [String: [String]] = [:]
  private var forwardTrails: [String: [String]] = [:]
  var nextNote: Note? { noteID.flatMap { forwardTrails[$0]?.last }.flatMap { library.note($0) } }
  var notePane: NotePane? { didSet { if case .beside(let id) = oldValue, notePane != oldValue { close(id) } } }
  /// Only the note, without the bars around it.
  var isFocusMode = false
  /// The note with the cursor, when two are side by side.
  var focusedNoteID: String?
  /// The notebook in the form.
  var editedNotebook: Notebook?
  var notebookBeingDeleted: Notebook?

  var scope = NoteScope.all
  var noteFilter = NoteFilter()
  var noteSort = NoteSort.edited
  var showsCovers = true

  var taskList = TaskList.today {
    didSet {
      if taskList != oldValue || filterID != nil { finishEdit() }
      filterID = nil
    }
  }
  /// The filter that is open instead of a list.
  private(set) var filterID: String?
  /// The filter in the form, which may be a new one.
  private(set) var editedFilter: TaskFilter?
  var selectedTaskID: String?
  /// The task being changed in its row.
  struct TaskEdit {
    let id: String
    let composer: Composer
  }
  private(set) var taskEdit: TaskEdit?
  /// The task under the pointer, for the shortcut.
  @ObservationIgnored var hoveredTaskID: String?

  /// The open project. Without one the area shows them all.
  private(set) var projectID: String?
  var projectLayout = ProjectLayout.cards
  var showsAllProjects = false
  var projectSort = ProjectSort.health
  var isProjectSortDescending = false
  var showsBoard = false { didSet { if showsBoard != oldValue { finishEdit() } } }
  /// The project in the form, which may be a new one.
  private(set) var editedProject: Project?
  var projectBeingDeleted: Project?

  let calendar = CalendarModel()
  let splitCalendar = CalendarModel(isSplit: true)

  /// The habit whose details are open.
  private(set) var habitID: String?
  /// The day whose note is shown in the details.
  var habitDay = Day.today
  var showsActivity = false { didSet { if showsActivity != oldValue { habitID = nil } } }
  var showsArchivedHabits = false
  /// The habit in the form.
  private(set) var editedHabit: Habit?

  var settingsPage = SettingsPage.appearance

  enum CreationOrigin: Hashable { case toolbar, page, empty, editProject(String), chooseNotebook, newFilter, editFilter, filterTab(String) }
  private(set) var creationOrigin: CreationOrigin = .toolbar
  private(set) var overlay: Overlay?
  /// Counts openings, so that opening again never brings back a panel that is still fading out.
  private(set) var overlayNumber = 0
  @ObservationIgnored private(set) lazy var quickComposer = composer()
  private(set) var toast: Toast?
  /// Changes at midnight, so lists move on while the app stays open.
  private(set) var today = Day.today
  var taskDates: TaskDates { TaskDates(library.tasks, in: calendar.clock) }

  @ObservationIgnored weak var window: NSWindow?
  /// Whether the main window was closed while the app goes on.
  @ObservationIgnored private(set) var isMainClosed = false
  /// The notes in windows of their own.
  private(set) var noteWindows: [String: NoteWindow] = [:]
  /// The note whose own window has the focus.
  var keyNoteID: String?
  @ObservationIgnored var menuBar: MenuBar?
  /// The tests keep their windows out of sight.
  @ObservationIgnored var bringForward: (NSWindow) -> Void = {
    NSApp.activate()
    if $0.isMiniaturized { $0.deminiaturize(nil) }
    $0.makeKeyAndOrderFront(nil)
  }
  @ObservationIgnored private weak var focusBeforeOverlay: NSResponder?
  private var openNotes: [String: OpenNote] = [:]
  /// Reads the content of the note that was asked for last.
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var dayChanges: AnyCancellable?
  private static let log = Logger(subsystem: "local.upnote2.native", category: "app")

  /// What was chosen in Settings. Changing it here saves it and applies it.
  var preferences = Preferences() {
    didSet {
      guard preferences != oldValue else { return }
      storage?.preferences = preferences
      apply(preferences, since: oldValue)
    }
  }
  @ObservationIgnored private let notifier: Notifier?
  @ObservationIgnored private(set) lazy var reminders = ReminderCenter(library, notifier) { [weak self] in self?.preferences.reminders ?? .init() }

  /// Without a notifier, reminders are listed but don't notify.
  init(library: Library, notifier: Notifier? = nil) {
    (self.library, self.notifier) = (library, notifier)
    // The selected zone can roll over at a different time from this Mac.
    dayChanges = NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
      .merge(with: NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
      .map { _ in Date() }
      .merge(with: Timer.publish(every: 60, on: .main, in: .common).autoconnect())
      .receive(on: DispatchQueue.main)
      .sink { [weak self] now in
        MainActor.assumeIsolated {
          guard let self else { return }
          let day = Day(now)
          if self.today != day { self.today = day }
          self.calendar.refreshClock(now: now)
          self.splitCalendar.refreshClock(now: now)
        }
      }
    calendar.onOptions = { [weak self] in self?.preferences.calendar = $0 }
    splitCalendar.onOptions = calendar.onOptions
    followTaskReferences()
  }

  private func followTaskReferences() {
    withObservationTracking { _ = library.tasks } onChange: { [weak self] in
      Task { @MainActor in
        self?.followTaskReferences()
        self?.renameLinks()
      }
    }
  }
  private func apply(_ new: Preferences, since old: Preferences) {
    if new.mode != old.mode { NSApp?.appearance = new.mode.appearance }
    if calendar.options != new.calendar { calendar.options = new.calendar }
    if splitCalendar.options != new.calendar { splitCalendar.options = new.calendar }
    if new.calendar.displayZone != old.calendar.displayZone { quickComposer.follow(calendar.clock) }
    if new.newTasks != old.newTasks { quickComposer.refresh() }
    if new.showsMenuBarIcon != old.showsMenuBarIcon { menuBar?.update() }
    guard !new.looks(like: old) else { return }
    Look.current.follow(new)
    for (id, open) in openNotes {
      let new = remake(open)
      if let view = focusBeforeOverlay as? NSView, view.isDescendant(of: open.view) { focusBeforeOverlay = new.view }
      openNotes[id] = new
    }
  }
  /// The same open note in new views, for another look or another window.
  private func remake(_ open: OpenNote) -> OpenNote {
    open.settle()
    let new = OpenNote(again: open)
    connect(new)
    return new
  }
  /// A new task being typed, with what Settings says about new tasks.
  func composer(_ defaults: Composer.Defaults = .init()) -> Composer {
    var defaults = defaults
    if defaults.calendarClock == nil { defaults.calendarClock = calendar.clock }
    return Composer(library, defaults) { [weak self] in self?.preferences.newTasks ?? .init() }
  }

  // MARK: Storage

  /// Opens the library in a folder and keeps it saved from then on.
  func open(_ folder: URL) async throws {
    let storage = try await Storage.open(folder, in: library)
    storage.draft = { [weak self] in self?.openNotes[$0]?.draft }
    storage.onSynced = { [weak self] in self?.takeSyncedChanges() }
    preferences = storage.preferences
    self.storage = storage
    await refreshPDFs()
    if preferences.startsWithLastNote, let id = preferences.lastNoteID { self.open(id) }
    startReminders()
  }
  func startReminders() {
    reminders.start { [weak self] in self?.openReminder($0) }
  }
  /// Shows the task of a reminder that was clicked.
  func openReminder(_ taskID: String) {
    showMain()
    dismissOverlay()
    if let task = library.task(taskID) { reveal(task) } else { say("That task was deleted") }
  }
  /// Saves everything, including what was typed just now. False when something could not be saved.
  @discardableResult
  func save() async -> Bool {
    pdfs.reader?.scrolled()
    settle()
    return await storage?.save() ?? true
  }
  func sync() {
    settle()
    Task { await storage?.syncNow() }
  }
  func showSettings(_ page: SettingsPage? = nil) {
    if let page { settingsPage = page }
    present(.settings)
  }
  /// The library was changed by other devices. Whatever is open follows.
  private func takeSyncedChanges() {
    for (id, open) in openNotes {
      guard let note = library.note(id), !note.isTrashed else {
        removeOpenNote(id)
        continue
      }
      guard let content = note.content, note.title != open.title || content !== open.doc && content != open.doc else { continue }
      do {
        let new = try editor(id, note.title, content)
        new.takePlace(of: open)
        open.discard()
        openNotes[id] = new
      } catch {
        removeOpenNote(id)
        couldNotOpen(note, error)
      }
    }
    renameLinks()
    if let edit = taskEdit, library.task(edit.id) == nil { taskEdit = nil }
    if case .notebook(let id) = scope, library.notebook(id) == nil { scope = .all }
  }
  private func removeOpenNote(_ id: String) {
    guard let open = openNotes.removeValue(forKey: id) else { return }
    open.discard()
    let hadWindow = noteWindows[id] != nil
    closeWindow(of: id)
    defer { if hadWindow { say("“\(open.title.isEmpty ? "Untitled" : open.title)” was deleted on another device") } }
    clearForwardHistory(id)
    for key in trails.keys { trails[key]?.removeAll { $0 == id } }
    if notePane == .beside(id) { notePane = nil }
    let index = tabs.firstIndex(of: id)
    tabs.removeAll { $0 == id }
    guard noteID == id else { return }
    noteID = nil
    showTab(near: index)
    say("“\(open.title.isEmpty ? "Untitled" : open.title)” was deleted on another device")
  }
  func refreshActivity() async {
    do { try await storage?.refreshActivity() } catch { say("The activity could not be read. \(error.localizedDescription)") }
  }
  /// Reads a note's content and then opens it, unless something else was opened in the meantime.
  private func load(_ note: Note, _ storage: Storage, _ open: @escaping () -> Void) {
    loading?.cancel()
    loading = Task { [weak self] in
      do {
        try await storage.load(note.id)
        if !Task.isCancelled { open() }
      } catch {
        if !Task.isCancelled { self?.couldNotOpen(note, error) }
      }
    }
  }
  private func couldNotOpen(_ note: Note, _ error: Error) {
    Self.log.error("Opening a note failed: \(String(describing: error), privacy: .private)")
    say("“\(note.displayTitle)” could not be opened. It has not been changed.")
  }

  // MARK: Moving around

  func show(_ area: Area) {
    comeForward()
    loading?.cancel()
    finishEdit()
    leaveNote()
    (selectedTaskID, projectID, habitID) = (nil, nil, nil)
    pdfs.showingLibrary = false
    self.area = area
  }
  /// The open note, ready for editing.
  var note: OpenNote? { noteID.flatMap { openNotes[$0] } }

  func openNote(_ id: String) -> OpenNote? { openNotes[id] }
  /// Makes the editor of a note. Returns false while it still has to be read, or when it can't be opened.
  private func prepare(_ id: String, _ retry: @escaping () -> Void) -> Bool {
    guard let note = library.note(id), !note.isTrashed else { return false }
    if openNotes[id] != nil { return true }
    guard let content = note.content else {
      if let storage { load(note, storage, retry) }
      return false
    }
    do {
      openNotes[id] = try editor(id, note.title, content)
      return true
    } catch {
      couldNotOpen(note, error)
      return false
    }
  }
  /// With a note it was followed from, there is a way back to that one.
  func open(_ id: String, inNewTab: Bool = false, followedFrom source: String? = nil) {
    if let own = noteWindows[id] {
      menuBar?.hide()
      return bringForward(own.window)
    }
    guard prepare(id, { [weak self] in self?.open(id, inNewTab: inNewTab, followedFrom: source) }) else { return }
    comeForward()
    loading?.cancel()
    finishEdit()
    let previous = noteID
    if previous != id { self.note?.settle() }
    if let previous, previous != id, !inNewTab, source != nil || !tabs.contains(id) {
      forwardTrails[previous] = nil
    }
    let trail = source.map { (trails[$0] ?? []) + [$0] }
    if !tabs.contains(id) {
      if !inNewTab, let previous, let index = tabs.firstIndex(of: previous) {
        tabs[index] = id
        let old = trails.removeValue(forKey: previous) ?? []
        if let trail { trails[id] = trail }
        (old + [previous]).forEach(close)
      } else {
        tabs.append(id)
      }
    } else if let trail, trails[id] == nil {
      trails[id] = trail
    }
    show(id)
  }
  private func show(_ id: String) {
    leavePDF()
    noteID = id
    focusedNoteID = id
    if notePane == .beside(id) { notePane = nil }
    selectedTaskID = nil
    preferences.lastNoteID = id
  }
  private func editor(_ id: String, _ title: String, _ content: Node) throws -> OpenNote {
    let open = try OpenNote(id: id, title: title, doc: content)
    connect(open)
    return open
  }
  private func connect(_ open: OpenNote) {
    connectLinks(open)
    if storage != nil { open.rememberFolds() }
    open.onSettle = { [weak self] in self?.updatePreview($0) }
    open.onEdit = { [weak self, id = open.id] in self?.storage?.typed(in: id) }
  }
  /// Opens a second note to the right of the open one.
  func openBeside(_ id: String) {
    if let own = noteWindows[id] { return bringForward(own.window) }
    guard let noteID, id != noteID, prepare(id, { [weak self] in self?.openBeside(id) }) else { return }
    loading?.cancel()
    notePane = .beside(id)
    focusedNoteID = id
  }
  func toggle(_ pane: NotePane) { notePane = notePane == pane ? nil : pane }
  /// The note that a link was followed from.
  var previousNote: Note? { noteID.flatMap { trails[$0]?.last }.flatMap { library.note($0) } }
  /// Goes back to where a link was followed, or else to the list.
  func goBack() {
    guard let id = noteID, var trail = trails[id], let previous = trail.popLast() else { return leaveNote() }
    guard prepare(previous, { [weak self] in self?.goBack() }) else { return }
    trails[id] = nil
    forwardTrails[previous] = (forwardTrails.removeValue(forKey: id) ?? []) + [id]
    note?.settle()
    if !tabs.contains(previous), let index = tabs.firstIndex(of: id) {
      tabs[index] = previous
      if !trail.isEmpty { trails[previous] = trail }
      close(id)
    }
    show(previous)
  }
  func goForward() {
    guard let id = noteID, var trail = forwardTrails[id], let next = trail.popLast(),
      prepare(next, { [weak self] in self?.goForward() }) else { return }
    let back = (trails[id] ?? []) + [id]
    open(next, followedFrom: id)
    trails[next] = back
    forwardTrails[next] = trail.isEmpty ? nil : trail
  }
  private func clearForwardHistory(_ id: String) {
    forwardTrails[id] = nil
    for key in Array(forwardTrails.keys) { forwardTrails[key]?.removeAll { $0 == id } }
  }
  func leaveNote() {
    leavePDF()
    loading?.cancel()
    guard let id = noteID else { return }
    note?.settle()
    besideNote?.settle()
    (noteID, notePane, isFocusMode) = (nil, nil, false)
    if isBlank(id) { closeTab(id) }
  }
  func closeTab(_ id: String) {
    clearForwardHistory(id)
    if pdfs.companion == id { hidePDFNote() }
    openNotes[id]?.settle()
    let index = tabs.firstIndex(of: id)
    tabs.removeAll { $0 == id }
    let trail = trails.removeValue(forKey: id) ?? []
    if noteID == id {
      noteID = nil
      if !showTab(near: index) { (notePane, isFocusMode) = (nil, false) }
    }
    (trail + [id]).forEach(close)
  }
  /// Shows the tab that took the place of a closed one.
  @discardableResult
  private func showTab(near index: Int?) -> Bool {
    guard let index, !tabs.isEmpty else { return false }
    let id = tabs[min(index, tabs.count - 1)]
    guard prepare(id, { [weak self] in self?.open(id) }) else { return false }
    show(id)
    return true
  }
  /// Closes a note everywhere, because it is going away.
  func forget(_ id: String) {
    clearForwardHistory(id)
    for key in trails.keys { trails[key]?.removeAll { $0 == id } }
    if notePane == .beside(id) { notePane = nil }
    closeWindow(of: id)
    if tabs.contains(id) { closeTab(id) } else { close(id) }
  }

  // MARK: Windows

  /// Moves a note to a window of its own, with its place and its undo steps.
  func openInWindow(_ id: String) {
    if library.note(id)?.isLinked == true {
      say("Linked Markdown notes open in the main window.")
      return open(id)
    }
    if let own = noteWindows[id] { return bringForward(own.window) }
    guard prepare(id, { [weak self] in self?.openInWindow(id) }), let open = openNotes[id] else { return }
    loading?.cancel()
    let new = remake(open)
    new.takesFocus = true
    let own = NoteWindow(self, id, from: keyNoteID.flatMap { noteWindows[$0]?.window } ?? window)
    // Before it leaves the main window, so that it isn't let go of.
    noteWindows[id] = own
    clearForwardHistory(id)
    for key in trails.keys { trails[key]?.removeAll { $0 == id } }
    if notePane == .beside(id) { notePane = nil }
    if tabs.contains(id) { closeTab(id) }
    openNotes[id] = new
    bringForward(own.window)
  }
  func attachPDFNote(_ id: String) {
    guard let reader = pdfs.reader, noteWindows[id] == nil, library.note(id)?.content != nil,
      prepare(id, {}) else { return }
    if !tabs.contains(id) { tabs.append(id) }
    openNotes[id]?.takesFocus = false
    pdfs.companion = id
    UserDefaults.standard.set(true, forKey: "pdf.notes." + reader.item.id)
  }
  func openInMainWindow(_ id: String, besidePDF: Bool = false) {
    guard let own = noteWindows.removeValue(forKey: id), let open = openNotes[id] else { return }
    let new = remake(open)
    new.takesFocus = true
    openNotes[id] = new
    if keyNoteID == id { keyNoteID = nil }
    own.window.close()
    showMain()
    if !besidePDF { self.open(id, inNewTab: noteID != nil) }
  }
  func noteWindowClosed(_ id: String) {
    guard noteWindows.removeValue(forKey: id) != nil else { return }
    if keyNoteID == id { keyNoteID = nil }
    close(id)
  }
  /// Leaves the note itself to the caller.
  private func closeWindow(of id: String) {
    guard let own = noteWindows.removeValue(forKey: id) else { return }
    if keyNoteID == id { keyNoteID = nil }
    own.window.close()
  }
  func showMain() {
    menuBar?.hide()
    isMainClosed = false
    window.map(bringForward)
  }
  /// For what was asked for somewhere else and shows in the main window.
  private func comeForward() {
    if isMainClosed || keyNoteID != nil || menuBar?.isShown == true { showMain() }
  }
  /// The app goes on in the menu bar or in the windows of notes. Without any of them it quits.
  func closeMain() {
    guard let window else { return }
    guard menuBar?.isInstalled == true || !noteWindows.isEmpty else { return window.close() }
    settle()
    isMainClosed = true
    guard window.styleMask.contains(.fullScreen) else { return window.orderOut(nil) }
    // A window that is ordered out in full screen leaves an empty space behind.
    var exit: NSObjectProtocol?
    exit = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated {
        exit.map(NotificationCenter.default.removeObserver)
        if self?.isMainClosed == true { self?.window?.orderOut(nil) }
      }
    }
    window.toggleFullScreen(nil)
  }
  /// Lets go of a note's editor, unless it is still shown or a way back leads to it.
  private func close(_ id: String) {
    guard !tabs.contains(id), noteWindows[id] == nil, notePane != .beside(id), !trails.values.contains(where: { $0.contains(id) }) else { return }
    openNotes[id]?.settle()
    let blank = isBlank(id)
    openNotes[id] = nil
    if blank { library.discardNote(id) }
  }
  /// A new note that nothing was written in.
  private func isBlank(_ id: String) -> Bool {
    library.note(id).map { $0.title.isEmpty && $0.content == Schema.notes.emptyDocument } ?? false
  }
  private func updatePreview(_ open: OpenNote) {
    let title = library.note(open.id)?.title
    defer { if title != open.title { renameLinks() } }
    // onEdit already queued the draft. Reporting it again after the 600 ms
    // preview delay would restart the 750 ms idle save at that point.
    library.adopt(open.id) { note in
      guard note.title != open.title || note.content !== open.doc && note.content != open.doc else { return }
      // The library finds the same tags when it saves the text.
      (note.title, note.content, note.tags, note.updated) = (open.title, open.doc, open.doc.tags.sorted(), Date())
    }
  }
  /// Links show what their note is called now.
  private func renameLinks() { openNotes.values.forEach { $0.view.renameReferences() } }
  /// Puts everything typed so far into the library.
  func settle() { openNotes.values.forEach { $0.settle() } }

  /// The notes beside the open one: the list it was opened from.
  var listScope: NoteScope {
    guard area == .notes, scope != .trash, let noteID, library.notes(in: scope).contains(where: { $0.id == noteID }) else {
      return .all
    }
    return scope
  }
  func title(of scope: NoteScope) -> String {
    switch scope {
    case .all: "Everything"
    case .quickAccess: "Quick Access"
    case .trash: "Trash"
    case .notebook(let id): library.notebook(id)?.name ?? "Notebook"
    }
  }

  // MARK: Notes

  func newNote(titled title: String = "", in notebookID: String? = nil) {
    let notebook: String? =
      if let notebookID { notebookID }
      else if let noteID = keyNoteID ?? noteID { library.note(noteID)?.notebookIDs.first }
      else if area == .notes, case .notebook(let id) = scope { id }
      else { library.notebook(preferences.noteNotebookID)?.id }
    let note = addNote(titled: title, in: notebook)
    open(note.id, inNewTab: noteID != nil)
    if title.isEmpty { self.note?.focusesTitle = true }
  }
  func addNote(titled title: String, in notebookID: String?) -> Note {
    let note = library.addNote(titled: title, in: notebookID)
    if let status = preferences.noteStatus { library.updateNote(note.id) { $0.status = status } }
    return note
  }
  /// Adds a note without opening it.
  func keepNote(titled title: String) {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return }
    let note = addNote(titled: title, in: library.notebook(preferences.noteNotebookID)?.id)
    say("Note added", action: "Open") { [weak self] in self?.open(note.id) }
  }
  func trashNote(_ id: String) {
    guard let note = library.note(id) else { return }
    forget(id)
    library.updateNote(id) { $0.isTrashed = true }
    say("“\(note.displayTitle)” moved to Trash") { [library] in library.updateNote(id) { $0.isTrashed = false } }
  }
  func restoreNote(_ id: String) {
    guard let note = library.note(id) else { return }
    library.updateNote(id) { $0.isTrashed = false }
    say("“\(note.displayTitle)” restored") { [library] in library.updateNote(id) { $0.isTrashed = true } }
  }
  func move(_ id: String, to notebookID: String?) {
    guard let note = library.note(id), note.isLinked == (library.notebook(notebookID)?.rootID != nil) else { return }
    let extra = note.isLinked ? note.notebookIDs.filter { library.notebook($0)?.rootID == nil } : []
    library.updateNote(id) { $0.notebookIDs = (notebookID.map { [$0] } ?? []) + extra }
  }

  var notebookBeingNamed: Notebook?

  func notebookDraft(in parentID: String? = nil) -> Notebook {
    var parent = library.notebook(parentID)
    if parentID == nil, area == .notes, case .notebook(let id) = scope {
      let path = library.notebookPath(to: id)
      if path.allSatisfy({ $0.rootID == nil }) { parent = path.last }
    }
    return Notebook(name: "", tint: parent?.tint ?? nextTint, parentID: parent?.id)
  }

  func newNotebook(in parentID: String? = nil) { notebookBeingNamed = notebookDraft(in: parentID) }

  func addNotebook(_ draft: Notebook) {
    let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    if let parentID = draft.parentID {
      guard let parent = library.notebook(parentID) else {
        say("The parent notebook is no longer available.")
        return
      }
      if parent.rootID != nil {
        folderTask { [self] storage in
          try await storage.createChild(parentID, named: name)
          if let created = library.children(of: parentID).first(where: { $0.name == name }) { open(created) }
        }
        return
      }
    }
    open(library.addNotebook(named: name, tint: draft.tint, parentID: draft.parentID))
  }
  func editNotebook(_ id: String) {
    guard let book = library.notebook(id), book.rootID == nil else { return }
    editedNotebook = book
  }
  func open(_ notebook: Notebook) {
    show(.notes)
    noteFilter = NoteFilter()
    scope = .notebook(notebook.id)
  }
  /// The color used least so far.
  private var nextTint: Tint {
    Tint.allCases.min { a, b in library.notebooks.count { $0.tint == a } < library.notebooks.count { $0.tint == b } }!
  }

  // MARK: Projects

  func openProject(_ id: String) {
    show(.projects)
    projectID = id
  }
  func closeProject() {
    finishEdit()
    (projectID, selectedTaskID) = (nil, nil)
  }
  func newProject(from origin: CreationOrigin = .toolbar) {
    creationOrigin = origin
    let tint = Tint.allCases.min { a, b in library.projects.count { $0.tint == a } < library.projects.count { $0.tint == b } }!
    editedProject = Project(name: "", tint: tint)
    present(.project)
  }
  func editProject(_ id: String, from origin: CreationOrigin? = nil) {
    creationOrigin = origin ?? .editProject(id)
    editedProject = library.project(id)
    if editedProject != nil { present(.editProject) }
  }
  func save(_ project: Project) {
    dismissOverlay()
    if library.project(project.id) != nil { return library.updateProject(project.id) { $0 = project } }
    library.add(project)
    openProject(project.id)
  }
  /// Asks what to do with its tasks. Without any it is deleted right away.
  func askToDeleteProject(_ id: String) {
    if library.tasks(in: id).isEmpty { deleteProject(id, withTasks: false) } else { projectBeingDeleted = library.project(id) }
  }
  func deleteProject(_ id: String, withTasks: Bool) {
    guard let project = library.project(id) else { return }
    let hasTasks = !library.tasks(in: id).isEmpty
    guard let restore = library.deleteProject(id, withTasks: withTasks) else { return }
    projectBeingDeleted = nil
    if projectID == id { closeProject() }
    let tasks = !hasTasks ? "" : withTasks ? " and its tasks" : ". Its tasks are in the Inbox"
    say("Deleted “\(project.name)”\(tasks)", undo: restore)
  }

  // MARK: Habits

  func newHabit(from origin: CreationOrigin = .toolbar) {
    creationOrigin = origin
    let tint = Tint.allCases.min { a, b in library.habits.count { $0.tint == a } < library.habits.count { $0.tint == b } }!
    editedHabit = Habit(name: "", tint: tint, start: today)
    present(.habit)
  }
  /// Adds it and stays on the page it was made from.
  func add(_ habit: Habit) {
    dismissOverlay()
    library.add(habit)
    say("Added “\(habit.name)” to Habits") { [weak self] in
      if self?.habitID == habit.id { self?.habitID = nil }
      _ = self?.library.deleteHabit(habit.id)
    }
  }
  /// Shows a habit's details from anywhere.
  func openHabit(_ id: String, on day: Day? = nil) {
    if area != .habits || noteID != nil { show(.habits) }
    showsActivity = false
    (habitID, habitDay) = (id, day ?? today)
  }
  func selectHabit(_ id: String?) { (habitID, habitDay) = (id == habitID ? nil : id, today) }
  func toggle(_ habit: Habit, on day: Day) { library.setCheckIn(habit.id, day, today: today) { $0.isDone.toggle() } }
  func setArchived(_ isArchived: Bool, _ habit: Habit) {
    library.updateHabit(habit.id) { $0.isArchived = isArchived }
    if habitID == habit.id { habitID = nil }
    say("“\(habit.name)” \(isArchived ? "archived" : "restored")") { [library] in library.updateHabit(habit.id) { $0.isArchived = !isArchived } }
  }
  func deleteHabit(_ habit: Habit) {
    if habitID == habit.id { habitID = nil }
    if let restore = library.deleteHabit(habit.id) { say("Deleted “\(habit.name)”", undo: restore) }
  }

  // MARK: Tasks

  func add(_ task: TaskItem) {
    library.add(task)
    let place = library.project(task.projectID).map { "to \($0.name)" }
    let today = calendar.today
    let when = calendar.clock.due(of: task).map { due in
      let day = due.name(today: today)
      return "for " + (abs(today.days(until: due)) <= 1 ? day.lowercased() : day)
    }
    let details = [place, when].compactMap { $0 }
    say("Added " + (details.isEmpty ? "to Inbox" : details.joined(separator: " "))) { [weak self] in self?.removeTask(task.id) }
  }
  private func removeTask(_ id: String) {
    if selectedTaskID == id { selectedTaskID = nil }
    library.deleteTask(id)
  }
  /// Shows a task in the list it is in.
  func reveal(_ task: TaskItem) {
    if task.isCancelled, let owner = library.project(task.projectID) {
      openProject(owner.id)
      selectedTaskID = task.id
      return
    }
    let lists: [TaskList] = task.isDone ? [.completed] : [.today, .next7, .inbox, .high]
    let dates = taskDates
    let list = lists.first { library.sections($0, today: calendar.today, dates: dates).contains { $0.tasks.contains { $0.id == task.id } } }
    if let list { taskList = list }
    show(.tasks)
    selectedTaskID = task.id
  }
  /// Opens or closes a task's details next to where it was clicked.
  func selectTask(_ id: String) {
    if area == .home {
      taskList = .today
      show(.tasks)
    }
    selectedTaskID = selectedTaskID == id ? nil : id
  }
  func editTask(_ id: String) {
    finishEdit()
    guard let task = library.task(id) else { return }
    taskEdit = TaskEdit(id: id, composer: Composer(library, editing: task, clock: calendar.clock))
  }
  /// Changes the task under the pointer, or else the one whose details are open.
  func editTaskAtPointer() {
    let showsRows = area == .tasks || area == .projects && projectID != nil && !showsBoard
    guard noteID == nil, overlay == nil, let id = hoveredTaskID ?? (showsRows ? selectedTaskID : nil) else { return NSSound.beep() }
    editTask(id)
  }
  /// Going anywhere else keeps what was typed. Only Cancel and Escape drop it.
  func finishEdit(saving: Bool = true) {
    guard let edit = taskEdit else { return }
    taskEdit = nil
    if saving, !edit.composer.draft.isEmpty {
      change(edit.id, { _ in "Task updated" }) { edit.composer.apply(to: &$0) }
    }
  }
  /// Changes a task and offers to undo it, since it may leave the list.
  func change(_ id: String, _ message: (TaskItem) -> String?, _ change: (inout TaskItem) -> Void) {
    guard let before = library.task(id) else { return }
    library.updateTask(id, change)
    guard let after = library.task(id), after != before, let message = message(after) else { return }
    say(message) { [library] in library.restore(before) }
  }
  func setSchedule(_ schedule: Schedule, of task: TaskItem) {
    guard let current = library.task(task.id) else { return }
    guard let next = calendar.clock.setting(schedule, on: current) else {
      return say("That time does not exist in this time zone. Choose another time.")
    }
    change(task.id, { _ in
      guard next.due != current.due || next.work != current.work else { return nil }
      return "“\(next.title)”: \(schedule.label(self.calendar.today) ?? "No date")"
    }) { $0 = next }
  }
  func setPriority(_ priority: Priority, of id: String) {
    change(id, { "“\($0.title)”: \(priority == .none ? "no" : priority.label.lowercased()) priority" }) { $0.priority = priority }
  }
  func setProject(_ projectID: String?, of id: String) {
    let name = library.project(projectID)?.name ?? "Inbox"
    change(id, { "“\($0.title)” moved to \(name)" }) { $0.projectID = projectID; $0.notebookID = nil }
  }
  func setTag(_ tag: String, _ isOn: Bool, of id: String) {
    library.updateTask(id) { task in
      task.tags.removeAll { $0 == tag }
      if isOn { task.tags.append(tag) }
    }
  }
  func move(_ task: TaskItem, to stage: TaskStage) {
    guard let before = library.task(task.id), before.stage != stage else { return }
    if stage == .done { return complete(before) }
    library.updateTask(task.id) { $0.stage = stage }
    if stage == .cancelled || before.isCancelled {
      say("“\(before.title)”: \(stage.label)") { [library] in
        library.updateTask(before.id) { current in
          guard current.stage == stage else { return }
          current.restoreStatus(from: before)
        }
      }
    }
  }
  func toggle(_ task: TaskItem) {
    guard let task = library.task(task.id) else { return }
    if task.isDone { library.updateTask(task.id) { $0.completed = nil } } else { complete(task) }
  }
  private func complete(_ task: TaskItem) {
    guard let before = library.task(task.id) else { return }
    guard let copy = library.complete(task.id) else {
      return say("Task completed") { [library] in library.updateTask(task.id) { $0.stage = before.stage } }
    }
    let next = library.task(task.id).flatMap { calendar.clock.due(of: $0)?.name(today: calendar.today) } ?? ""
    say("“\(task.title)” done. Next: \(next)") { [library] in
      library.deleteTask(copy.id)
      library.restore(before)
    }
  }
  func deleteTask(_ id: String) {
    if selectedTaskID == id { selectedTaskID = nil }
    if taskEdit?.id == id { taskEdit = nil }
    guard let task = library.deleteTask(id) else { return }
    say("Task deleted") { [library] in library.add(task) }
  }

  // MARK: Filters

  func filter(_ id: String?) -> TaskFilter? { preferences.filters.first { $0.id == id } }
  func openFilter(_ id: String) {
    show(.tasks)
    filterID = id
  }
  func newFilter() {
    guard preferences.filters.count < TaskFilter.limit else { return say("You can save \(TaskFilter.limit) filters. Delete one to add another.") }
    creationOrigin = .newFilter
    editedFilter = TaskFilter()
    present(.filter)
  }
  func editFilter(_ id: String, from origin: CreationOrigin = .editFilter) {
    creationOrigin = origin
    editedFilter = filter(id)
    if editedFilter != nil { present(.filter) }
  }
  func save(_ filter: TaskFilter) {
    dismissOverlay()
    if let index = preferences.filters.firstIndex(where: { $0.id == filter.id }) { return preferences.filters[index] = filter }
    preferences.filters.append(filter)
    openFilter(filter.id)
  }
  func duplicateFilter(_ id: String) {
    guard var copy = filter(id), preferences.filters.count < TaskFilter.limit else { return NSSound.beep() }
    (copy.id, copy.name) = (newID(), String("\(copy.name) copy".prefix(TaskFilter.maxName)))
    save(copy)
  }
  func deleteFilter(_ id: String) {
    guard let index = preferences.filters.firstIndex(where: { $0.id == id }) else { return }
    let filter = preferences.filters.remove(at: index), wasOpen = filterID == id
    if wasOpen {
      taskList = .today
      selectedTaskID = nil
    }
    say("Filter “\(filter.name)” deleted") { [weak self] in
      guard let self, self.filter(id) == nil else { return }
      preferences.filters.insert(filter, at: min(index, preferences.filters.count))
      if wasOpen, area == .tasks { openFilter(id) }
    }
  }

  // MARK: Overlays and messages

  func present(_ overlay: Overlay) {
    comeForward()
    if self.overlay == nil { focusBeforeOverlay = window?.firstResponder }
    if self.overlay != overlay { overlayNumber += 1 }
    self.overlay = overlay
  }
  /// Closes the overlay and goes back to where the cursor was.
  func dismissOverlay() {
    guard overlay != nil else { return }
    overlay = nil
    if let view = focusBeforeOverlay as? NSView, view.window === window { window?.makeFirstResponder(view) }
    focusBeforeOverlay = nil
  }
  func say(_ message: String, action: String = "Undo", undo: (() -> Void)? = nil) {
    let place: Toast.Place = menuBar?.isShown == true ? .menuBar : keyNoteID.map { .note($0) } ?? .main
    let toast = Toast(message: message, undo: undo, action: action, place: place)
    self.toast = toast
    NSAccessibility.post(
      element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: message])
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(5))
      if self?.toast?.id == toast.id { self?.toast = nil }
    }
  }
  func sayCapture(_ message: String, view: @escaping () -> Void, undo: @escaping () -> Void) {
    say(message, undo: undo)
    toast?.viewCapture = view
  }
  func undoToast() {
    let action = toast?.undo
    toast = nil
    action?()
  }
  func dismissToast() { toast = nil }
}
