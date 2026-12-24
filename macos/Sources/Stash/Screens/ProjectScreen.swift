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
          VStack(alignment: .leading, spacing: 0) {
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
          }
          .tabReveal(on: app.showsBoard)
          notes
        }
        .padding(.leading, Spacing.pageInset)
        .padding(.trailing, app.showsCalendarSplit ? 16 : Spacing.pageInset)
        .padding(.top, 20)
        .padding(.bottom, 60)
        .frame(maxWidth: 1164)
        .frame(maxWidth: .infinity)
      }
    }
  }
  private var band: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(project.name).font(.interface(size: 36, weight: .heavy)).tracking(-0.9).lineLimit(2).accessibilityAddTraits(.isHeader)
      if !project.details.isEmpty { Text(project.details).font(.interface(size: 16)).lineLimit(3).frame(maxWidth: 480, alignment: .leading) }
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
    statusPicker
    if let health = summary.health { Badge(title: health.label, tint: health.tint) }
    if let dates = project.dates(today: app.today) { Text(dates).font(InterfaceType.projectProgress).padding(.leading, 4).fixedSize() }
    ProgressBar(ratio: summary.ratio, tint: project.tint).frame(minWidth: 80).padding(.horizontal, 8)
    Text("\(summary.done) of \(summary.total)").font(InterfaceType.projectProgress).monospacedDigit().fixedSize()
  }
  private var statusPicker: some View {
    Dropdown {
      MenuChoice.projectStatuses(project.status) { status in app.library.updateProject(project.id) { $0.status = status } }
    } label: {
      Hoverable { hovered in
        Badge(title: project.status.label, tint: project.status.tint, showsChevron: true)
          .overlay(Capsule().strokeBorder(hovered ? Color.selectionOutline : .clear))
          .frame(height: 32).contentShape(.rect)
      }
    }
    .fixedSize().accessibilityLabel("Status, \(project.status.label)")
  }

  private func compactFacts(_ summary: ProjectSummary) -> some View {
    return VStack(alignment: .leading, spacing: 8) {
      HStack {
        Button { app.closeProject() } label: { Label("Projects", icon: "arrow-left") }.buttonStyle(BlockButtonStyle()).focusable(false)
        statusPicker
      }
      HStack {
        if let health = summary.health { Badge(title: health.label, tint: health.tint) }
        ProgressBar(ratio: summary.ratio, tint: project.tint)
        Text("\(summary.done) of \(summary.total)").font(InterfaceType.projectProgress).monospacedDigit().fixedSize()
      }
      if let dates = project.dates(today: app.today) { Text(dates).font(InterfaceType.projectProgress).lineLimit(1) }
    }
  }
  @ViewBuilder private var controls: some View {
    @Bindable var app = app
    Tabs("Layout", selection: $app.showsBoard, [false: "List", true: "Board"])
    CalendarSplitToggle(app: app)
    IconButton(title: "Edit project", symbol: "pencil") { app.editProject(project.id) }
      .creationAnchor(.editProject(project.id))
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
        Text("Nothing in this notebook yet.").font(.interface(size: 15)).foregroundStyle(Color.secondaryInk)
      } else {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 208, maximum: 320), spacing: 20, alignment: .top)], spacing: 26) {
          ForEach(notes.prefix(8)) { NoteCard(app: app, note: $0) }
        }
      }
    } else {
      HStack(spacing: 12) {
        Text("Give this project a notebook to see its notes here.").font(.interface(size: 15)).foregroundStyle(Color.secondaryInk)
        Button("Choose") { app.editProject(project.id, from: .chooseNotebook) }.buttonStyle(PillStyle()).focusable(false)
          .creationAnchor(.chooseNotebook)
      }
      .padding(.top, 40)
    }
  }
}
