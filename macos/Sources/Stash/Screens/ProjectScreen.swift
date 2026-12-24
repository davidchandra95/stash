import StashModel
import SwiftUI

/// One project: its tasks as a list or board, and the notes of its notebook.
struct ProjectScreen: View {
  let app: AppModel
  let project: Project
  @State private var drag = TaskDrag()
  @State private var rowWidth: CGFloat = 600

  var body: some View {
    let tasks = app.library.tasks(in: project.id)
    let summary = ProjectSummary(project, done: tasks.count(where: \.isDone), total: tasks.count { !$0.isCancelled }, today: app.today)
    TaskCalendarWorkspace(app: app, drag: drag) {
      StashScrollView {
        VStack(alignment: .leading, spacing: 0) {
          band
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { facts(summary); controls }
            VStack(alignment: .leading, spacing: 12) {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { facts(summary) }
                compactFacts(summary)
              }
              HStack(spacing: 4) { controls }
            }
          }
          .padding(.vertical, 18)
          AddTaskField(app, "Add a task to this project", .init(projectID: project.id)).id(project.id).zIndex(1)
          if app.showsBoard {
            ProjectBoard(app: app, tasks: tasks, drag: drag).padding(.top, 18)
          } else {
            LazyVStack(spacing: 0) {
              ForEach(tasks) { task in
                TaskRow(app: app, task: task, showsDate: true, showsProject: false, isCompact: rowWidth < 480, isTight: rowWidth < 340, drag: task.isOpen ? drag : nil)
                Divider().overlay(Color.line)
              }
            }
            .taskRows(drag, [TaskSection(title: "Open", tasks: tasks.filter(\.isOpen), order: .byHand)])
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
            .padding(.top, 8)
          }
          if tasks.isEmpty, !app.showsBoard { EmptyMessage(title: "No tasks yet", message: "Add the first step above.") }
          notes
        }
        .padding(.leading, 32)
        .padding(.trailing, app.showsCalendarSplit ? 16 : 32)
        .padding(.top, 20)
        .padding(.bottom, 60)
        .frame(maxWidth: 1164)
        .frame(maxWidth: .infinity)
      }
    }
  }
  private var band: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(project.name).font(.system(size: 36, weight: .heavy)).tracking(-0.9).lineLimit(2).accessibilityAddTraits(.isHeader)
      if !project.details.isEmpty { Text(project.details).font(.system(size: 16)).lineLimit(3).frame(maxWidth: 480, alignment: .leading) }
    }
    .foregroundStyle(project.tint.coverInk)
    .padding(.horizontal, 28)
    .padding(.vertical, 26)
    .frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
    .background { Cover(tint: project.tint, seed: project.id) }
    .clipShape(.rect(cornerRadius: 20))
  }
  @ViewBuilder private func facts(_ summary: ProjectSummary) -> some View {
    Button { app.closeProject() } label: { Label("Projects", icon: "arrow-left") }.buttonStyle(BlockButtonStyle()).focusable(false)
    Dropdown { MenuChoice.projectStatuses(project.status) { status in app.library.updateProject(project.id) { $0.status = status } } } label: { Badge(title: project.status.label, tint: project.status.tint) }
      .fixedSize()
      .accessibilityLabel("Status, \(project.status.label)")
    if let health = summary.health { Badge(title: health.label, tint: health.tint) }
    if let dates = project.dates(today: app.today) { Text(dates).padding(.leading, 4).fixedSize() }
    ProgressBar(ratio: summary.ratio, tint: project.tint).frame(minWidth: 80).padding(.horizontal, 8)
    Text("\(summary.done) of \(summary.total)").monospacedDigit().fixedSize()
  }
  private func compactFacts(_ summary: ProjectSummary) -> some View {
    return VStack(alignment: .leading, spacing: 8) {
      HStack {
        Button { app.closeProject() } label: { Label("Projects", icon: "arrow-left") }.buttonStyle(BlockButtonStyle()).focusable(false)
        Dropdown { MenuChoice.projectStatuses(project.status) { status in app.library.updateProject(project.id) { $0.status = status } } } label: { Badge(title: project.status.label, tint: project.status.tint) }
          .accessibilityLabel("Status, \(project.status.label)")
      }
      HStack {
        if let health = summary.health { Badge(title: health.label, tint: health.tint) }
        ProgressBar(ratio: summary.ratio, tint: project.tint)
        Text("\(summary.done) of \(summary.total)").monospacedDigit().fixedSize()
      }
      if let dates = project.dates(today: app.today) { Text(dates).lineLimit(1) }
    }
  }
  @ViewBuilder private var controls: some View {
    @Bindable var app = app
    Tabs("Layout", selection: $app.showsBoard, [false: "List", true: "Board"])
    CalendarSplitToggle(app: app)
    IconButton(title: "Edit project", symbol: "pencil") { app.editProject(project.id) }
    IconButton(title: "Delete project", symbol: "trash") { app.askToDeleteProject(project.id) }
  }
  @ViewBuilder private var notes: some View {
    if let notebook = app.library.notebook(project.notebookID) {
      let notes = app.library.notes(in: .notebook(notebook.id))
      HStack {
        SectionHeading(title: "Notes in \(notebook.name)", count: notes.count)
        Spacer()
        Button("Open notebook") {
          app.show(.notes)
          app.noteFilter = NoteFilter()
          app.scope = .notebook(notebook.id)
        }
        .buttonStyle(PillStyle()).focusable(false)
      }
      .padding(.top, 40).padding(.bottom, 14)
      if notes.isEmpty {
        Text("Nothing in this notebook yet.").font(.system(size: 15)).foregroundStyle(Color.secondaryInk)
      } else {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 208, maximum: 320), spacing: 20, alignment: .top)], spacing: 26) {
          ForEach(notes.prefix(8)) { NoteCard(app: app, note: $0) }
        }
      }
    } else {
      HStack(spacing: 12) {
        Text("Give this project a notebook to see its notes here.").font(.system(size: 15)).foregroundStyle(Color.secondaryInk)
        Button("Choose") { app.editProject(project.id) }.buttonStyle(PillStyle()).focusable(false)
      }
      .padding(.top, 40)
    }
  }
}

/// Edits an existing project.
struct ProjectForm: View {
  let app: AppModel
  @State private var project: Project

  init(app: AppModel, project: Project) {
    self.app = app
    _project = State(initialValue: project)
  }
  private var isBackwards: Bool { if let start = project.start, let end = project.end { end < start } else { false } }
  private var canSave: Bool { !project.name.allSatisfy(\.isWhitespace) && !isBackwards }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Edit project").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondaryInk)
      // A SwiftUI field left the cursor in the page behind when the window was on screen.
      InputField(text: $project.name, placeholder: "Project name", size: 24, weight: .bold, takesFocus: true) { key, _ in
        switch key {
        case .submit: save()
        case .escape: app.dismissOverlay()
        default: return false
        }
        return true
      }
      .padding(.top, 6)
      TextField("Description", text: $project.details, axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 15)).lineLimit(1...5).padding(.top, 8).padding(.bottom, 14)
      Divider().overlay(Color.line)
      row("Status") {
        Dropdown {
          MenuChoice.projectStatuses(project.status) { project.status = $0 }
        } label: {
          MenuPill(title: project.status.label, isRaised: true)
        }
        .fixedSize()
      }
      .padding(.top, 10)
      row("Dates") {
        DayPill(title: "Start", day: $project.start, isRaised: true)
        Text("to").font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
        DayPill(title: "End", day: $project.end, isRaised: true)
      }
      if isBackwards {
        Text("The end has to be on or after the start.").font(.system(size: 13)).foregroundStyle(Color.late).padding(.leading, 92)
      }
      row("Notebook") {
        NotebookDropdown {
          NotebookOptions(app.library, current: project.notebookID) { project.notebookID = $0 }
        } label: {
          MenuPill(title: app.library.notebook(project.notebookID)?.name ?? "None", isRaised: true)
        }
        .fixedSize()
      }
      row("Color") {
        TintPicker(tint: $project.tint)
      }
      HStack(spacing: 8) {
        Spacer()
        Button("Cancel") { app.dismissOverlay() }.buttonStyle(BlockButtonStyle(isRaised: true)).keyboardShortcut(.cancelAction)
        Button("Save", action: save).buttonStyle(BlockButtonStyle(isPrimary: true))
          .disabled(!canSave).opacity(canSave ? 1 : 0.4)
      }
      .padding(.top, 18)
    }
    .padding(22)
    .frame(maxWidth: 500)
    .floating(radius: 16)
    .onExitCommand { app.dismissOverlay() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Edit project")
  }
  private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    HStack(spacing: 8) {
      Text(title).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 84, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
    .frame(minHeight: 42)
  }
  private func save() {
    guard canSave else { return }
    project.name = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
    app.save(project)
  }
}
