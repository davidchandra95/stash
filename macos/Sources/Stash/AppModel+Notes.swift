import AppKit
import SwiftUI
import StashDocument
import StashEditor
import StashModel
import StashStorage

/// What is shown to the right of the open note.
enum NotePane: Equatable { case info, history, beside(String) }

/// Links between notes, and what else can be done with a note.
extension AppModel {
  // MARK: Following links

  func connectLinks(_ open: OpenNote) {
    let id = open.id
    open.writingApp = self
    let metadata = NSHostingView(rootView: NoteMetadata(note: open))
    metadata.sizingOptions = []
    open.view.metadata = metadata
    open.view.taskAppearance = { [weak self] id in
      guard let task = self?.library.task(id) else { return nil }
      var detail: [String] = []
      if task.isCancelled { detail.append(task.stage.label) }
      if task.due != nil { detail.append(task.when()) }
      if task.repeats != nil { detail.append("Repeats") }
      if !task.steps.isEmpty { detail.append("\(task.steps.filter(\.isDone).count)/\(task.steps.count)") }
      if task.priority != .none { detail.append(task.priority.label) }
      detail += task.tags.map { "#" + $0 }
      return TaskAppearance(done: task.isDone, doing: task.isStarted, cancelled: task.isCancelled, detail: detail.joined(separator: " · "), mark: task.stage.mark)
    }
    open.view.toggleTask = { [weak self] id in
      if let task = self?.library.task(id) { self?.toggle(task) }
    }
    open.view.taskTitle = { [weak self] in self?.library.task($0)?.title ?? self?.library.deletedTaskTitles[$0] }
    open.view.noteTitle = { [weak self] in self?.library.note($0)?.displayTitle }
    open.view.onOpen = { [weak self] link, inNewTab in self?.follow(link, from: id, inNewTab: inNewTab) }
    open.view.onFocus = { [weak self] in if let self, focusedNoteID != id, noteWindows[id] == nil { focusedNoteID = id } }
    open.linkOptions = { [weak self] in self?.library.linkOptions(for: $0, from: id) ?? [] }
    open.tagOptions = { [weak self] in self?.library.tagOptions(for: $0) ?? [] }
    open.createLinked = { [weak self] title in
      guard let self else { return "" }
      let note = addNote(titled: title, in: library.note(id)?.notebookIDs.first)
      say("Created “\(title)”")
      return note.id
    }
  }
  func follow(_ link: NoteTextView.Link, from source: String, inNewTab: Bool) {
    switch link {
    case .pdf(let link): followPDF(link, from: source)
    case .address(let url): NSWorkspace.shared.open(url)
    case .tag(let tag):
      show(.notes)
      scope = .all
      noteFilter = NoteFilter()
      noteFilter.tag = tag
    case .task(let id):
      if let task = library.task(id) { reveal(task) } else { say("That task was deleted") }
    case .note(let id):
      guard let note = library.note(id) else { return say("That note was deleted") }
      if note.isTrashed {
        say("“\(note.displayTitle)” is in the Trash", action: "Restore") { [weak self] in
          self?.library.updateNote(id) { $0.isTrashed = false }
          self?.open(id, inNewTab: inNewTab)
        }
      } else if noteWindows[source] != nil, !tabs.contains(id) {
        // From a window of its own the next note gets one as well.
        openInWindow(id)
      } else if id != source {
        open(id, inNewTab: inNewTab, followedFrom: source == noteID && !inNewTab ? source : nil)
      }
    }
  }
  func copyTaskLink(_ id: String, to board: NSPasteboard = .general) {
    board.clearContents()
    say(board.setString(Node.link(toTask: id), forType: .string) ? "Link copied. Paste it in a note." : "Couldn’t copy task link")
  }
  func copyLink(to id: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(Node.link(toNote: id), forType: .string)
    say("Link copied. Paste it in a note.")
  }

  // MARK: Finding

  func findInNote(replacing: Bool = false) { writingNote?.find(replacing: replacing) }
  func moveMatch(_ direction: Int) {
    guard let note = writingNote else { return }
    if let finder = note.finder, !finder.query.isEmpty { finder.move(direction) } else { note.find() }
  }

  // MARK: Beside

  var besideNote: OpenNote? { if case .beside(let id) = notePane { openNote(id) } else { nil } }
  /// The note that the menus work on: the one typed in last.
  var writingNote: OpenNote? {
    if let keyNoteID { return openNote(keyNoteID) }
    if pdfs.reader != nil { return readingPDF == nil ? pdfNote : nil }
    if let beside = besideNote, beside.id == focusedNoteID { return beside }
    return note
  }

  // MARK: Copies and versions

  func duplicate(_ id: String) {
    settle()
    guard let note = library.note(id) else { return }
    let opens = noteID == id
    Task {
      do {
        guard let content = try await storage?.content(of: id) ?? note.content else { return }
        var copy = Note(title: (note.title.isEmpty ? "Untitled note" : note.title) + " copy", notebookIDs: note.notebookIDs, content: content.duplicated())
        (copy.tags, copy.status) = (note.tags, note.status)
        library.add(copy)
        if opens { open(copy.id) } else { say("Created “\(copy.title)”") }
      } catch { say("“\(note.displayTitle)” could not be copied. \(error.localizedDescription)") }
    }
  }
  /// Puts an earlier version in place of what is in the note. The note as it was is kept as a version too.
  func restore(_ version: NoteVersion, _ content: Node, in open: OpenNote) async {
    do {
      open.settle()
      let title = open.title
      try await storage?.keepVersion(of: open.id)
      try open.replace(title: version.title, content: content)
      say("Version restored") { [weak open] in
        open?.view.undo(nil)
        open?.view.setTitle(title)
      }
    } catch { say("The version could not be restored. \(error.localizedDescription)") }
  }

  // MARK: Notebooks

  func save(_ notebook: Notebook) {
    let name = notebook.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, let current = library.notebook(notebook.id), current.rootID == nil else { return }
    editedNotebook = nil
    library.updateNotebook(notebook.id) { ($0.name, $0.tint) = (name, notebook.tint) }
  }
  /// Without anything in it, it is deleted right away.
  func askToDeleteNotebook(_ id: String) {
    settle()
    guard let notebook = library.notebook(id) else { return }
    if library.children(of: id).isEmpty, library.notes(inNotebooks: [id]).isEmpty { deleteNotebook(id, .init()) } else { notebookBeingDeleted = notebook }
  }
  func contents(of notebook: Notebook) -> String {
    let inside = library.notebooks(removedBy: .init(includesChildren: true), of: notebook.id)
    let notes = library.notes(inNotebooks: inside).count, books = inside.count - 1
    let count = "It has \(notes) \(notes == 1 ? "note" : "notes")" + (books == 0 ? "." : " and \(books) \(books == 1 ? "notebook" : "notebooks") inside.")
    return count + (books == 0 ? "" : " When you keep the notes, the notebooks inside move up.") + " Notes that go to the Trash can be restored."
  }
  func deleteNotebook(_ id: String, _ deletion: Library.NotebookDeletion) {
    guard let notebook = library.notebook(id) else { return }
    notebookBeingDeleted = nil
    dismissOverlay()
    settle()
    if deletion.trashesNotes {
      library.notes(inNotebooks: library.notebooks(removedBy: deletion, of: id)).forEach { forget($0.id) }
    }
    Task {
      do {
        if let storage { try await storage.deleteNotebook(id, deletion) } else { library.deleteNotebook(id, deletion) }
        if case .notebook(let shown) = scope, library.notebook(shown) == nil { scope = notebook.parentID.map { .notebook($0) } ?? .all }
        say("Deleted “\(notebook.name)”" + (deletion.trashesNotes ? ". Its notes are in the Trash" : ""))
      } catch { say("“\(notebook.name)” could not be deleted. \(error.localizedDescription)") }
    }
  }
}
