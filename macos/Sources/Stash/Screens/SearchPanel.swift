import StashModel
import StashStorage
import SwiftUI

/// Finds notes, projects, tasks, habits and PDFs, and jumps to any part of the app.
struct SearchPanel: View {
  let app: AppModel
  @State private var text = ""
  @State private var highlighted = 0
  @State private var focus: FieldFocus = .none

  private struct Row: Identifiable {
    let id: String
    let group: String
    let title: String
    var detail = ""
    var symbol = ""
    var taskStage: TaskStage?
    var tint: Tint?
    var badge: (title: String, tint: Tint)?
    let run: () -> Void
  }
  private var rows: [Row] {
    let query = text.trimmingCharacters(in: .whitespaces)
    let bodies = app.overlay == .bodySearch
    let found = bodies ? nil : app.library.search(query, limit: query.isEmpty ? 5 : 6)
    let notes = (found?.notes ?? app.library.searchBodies(query)).map { note in
      let notebook = app.library.notebook(of: note)
      return Row(
        id: "note-\(note.id)", group: query.isEmpty ? "Recent" : "Notes", title: note.displayTitle, tint: notebook?.tint ?? .grey,
        badge: notebook.map { ($0.name, $0.tint) }
      ) { app.open(note.id) }
    }
    guard let found else { return notes }
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    let pdfs = app.pdfs.library.documents.lazy.filter { pdf in
      !words.isEmpty && words.allSatisfy { pdf.name.localizedStandardContains($0) }
    }.prefix(6).map { pdf in
      Row(id: "pdf-\(pdf.id)", group: "PDFs", title: pdf.name,
          detail: pdf.unavailable ? "Unavailable" : "", symbol: "file-type") { app.openPDF(pdf) }
    }
    let tasks = found.tasks.map { task in
      Row(
        id: "task-\(task.id)", group: "Tasks", title: task.title, detail: task.isOpen ? task.when(app.today) : "",
        taskStage: task.stage,
        badge: app.library.project(task.projectID).map { ($0.name, $0.tint) }
      ) { app.reveal(task) }
    }
    let projects = found.projects.map { project in
      Row(id: "proj-\(project.id)", group: "Projects", title: project.name, tint: project.tint, badge: (project.status.label, project.status.tint)) {
        app.openProject(project.id)
      }
    }
    let habits = found.habits.map { habit in
      Row(id: "habt-\(habit.id)", group: "Habits", title: habit.name, detail: habit.isArchived ? "Archived" : habit.frequency.label, symbol: "flame") {
        app.openHabit(habit.id)
      }
    }
    let actions =
      [
        Row(id: "new-note", group: "Actions", title: "New note", detail: app.keyLabel(.newNote), symbol: "notebook-pen") { app.newNote() },
        Row(id: "new-task", group: "Actions", title: "New task", detail: app.keyLabel(.newTask), symbol: "circle-check") { app.present(.quickAdd) },
        Row(id: "new-project", group: "Actions", title: "New project", symbol: "target") { app.newProject() },
        Row(id: "new-habit", group: "Actions", title: "New habit", symbol: "flame") { app.newHabit() },
        Row(id: "new-notebook", group: "Actions", title: "New notebook", symbol: "notebook") { app.newNotebook() },
      ]
      + (app.storage != nil && !app.pdfs.importing ? [
        Row(id: "import-pdf", group: "Actions", title: "Import PDF…", detail: "⌘O", symbol: "file-type") { app.choosePDF() }
      ] : [])
      + Area.allCases.enumerated().map { index, area in
        Row(id: area.id.rawValue, group: "Actions", title: "Go to \(area.title)", detail: "⌘\(index + 1)", symbol: area.symbol) {
          app.show(area)
        }
      }
      + [
        Row(id: "activity", group: "Actions", title: "Go to Activity", symbol: "chart-no-axes-column") {
          app.show(.habits)
          app.showsActivity = true
        }
      ]
    let matching = actions.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
    // "Go to tasks" is an action, unless a note is called that.
    let isAction = !query.isEmpty && pdfs.isEmpty && !found.notes.contains { $0.title.localizedStandardContains(query) }
    let results = notes + projects + tasks + habits + Array(pdfs)
    return isAction ? matching + results : results + matching
  }

  var body: some View {
    let rows = rows
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Icon("search", size: 20).foregroundStyle(Color.secondaryInk)
        InputField(text: $text, placeholder: app.overlay == .bodySearch ? "Search in note bodies" : "Search notes, projects, tasks, habits, PDFs and actions", size: 18, takesFocus: true, onFocus: { focus = $0 }) { key, _ in
          switch key {
          case .up where !rows.isEmpty: highlighted = (highlighted + rows.count - 1) % rows.count
          case .down where !rows.isEmpty: highlighted = (highlighted + 1) % rows.count
          case .submit: if rows.indices.contains(highlighted) { run(rows[highlighted]) }
          case .escape: app.dismissOverlay()
          default: return false
          }
          return true
        }
      }
      .padding(.horizontal, 18)
      .frame(height: 60)
      .overlay(FieldOutline(focus: focus, radius: 12).padding(5))
      Divider()
      ScrollViewReader { scroller in
        StashScrollView(rowInset: 8) {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
              if index == 0 || rows[index - 1].group != row.group {
                Text(row.group).font(.interface(size: 13, weight: .semibold)).foregroundStyle(Color.secondaryInk)
                  .padding(.horizontal, 12).padding(.top, index == 0 ? 8 : 14).padding(.bottom, 4)
              }
              Button { run(row) } label: { label(row) }
                .buttonStyle(RowButtonStyle(isSelected: index == highlighted))
                .focusable(false)
                .id(row.id)
            }
            if rows.isEmpty { EmptyMessage(title: "Nothing found", message: "Try another word.") }
          }
          .padding(.vertical, 8)
        }
        .onChange(of: highlighted) { if rows.indices.contains(highlighted) { scroller.scrollTo(rows[highlighted].id) } }
      }
      .frame(maxHeight: 440)
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: 620)
    .floating(radius: 16)
    .onChange(of: text) { highlighted = 0 }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Search everything")
  }
  private func label(_ row: Row) -> some View {
    HStack(spacing: 12) {
      if let stage = row.taskStage {
        TaskStageMark(stage: stage).frame(width: 26).accessibilityHidden(stage == .done || stage == .cancelled)
      } else if let tint = row.tint {
        Thumbnail(tint: tint, seed: String(row.id.dropFirst(5)), size: 26)
      } else {
        Icon(row.symbol).foregroundStyle(Color.secondaryInk).frame(width: 26)
      }
      Text(row.title).font(InterfaceType.listTitle).lineLimit(1)
      Spacer(minLength: 8)
      if let stage = row.taskStage, stage == .cancelled || stage == .done { TaskStageBadge(stage: stage) }
      if !row.detail.isEmpty { Text(row.detail).font(InterfaceType.supporting).foregroundStyle(Color.secondaryInk).monospacedDigit().fixedSize() }
      if let badge = row.badge { Badge(title: badge.title, tint: badge.tint) }
    }
    .padding(.horizontal, 12)
    .frame(height: 42)
  }
  private func run(_ row: Row) {
    app.dismissOverlay()
    row.run()
  }
}
