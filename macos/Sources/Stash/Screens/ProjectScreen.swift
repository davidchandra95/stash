import StashModel
import SwiftUI

/// One project: its tasks as a list or board, and the notes of its notebook.
struct ProjectScreen: View {
  let app: AppModel
  let project: Project
  @State private var drag = TaskDrag()
  @State private var isNarrow = false

  var body: some View {
    let tasks = app.library.tasks(in: project.id)
    HStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          band
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { facts(tasks); controls }
            VStack(alignment: .leading, spacing: 12) {
              HStack(spacing: 8) { facts(tasks) }
              HStack(spacing: 8) { controls }
            }
          }
          .padding(.vertical, 18)
          AddTaskField(app, "Add a task to this project", .init(projectID: project.id)).id(project.id).zIndex(1)
          if app.showsBoard {
            Board(app: app, tasks: tasks).padding(.top, 18)
          } else {
            LazyVStack(spacing: 0) {
              ForEach(tasks) { task in
                TaskRow(app: app, task: task, showsDate: true, showsProject: false, isCompact: isNarrow, drag: task.isDone ? nil : drag)
                Divider().overlay(Color.line)
              }
            }
            .taskRows(drag, [TaskSection(title: "Open", tasks: tasks.filter { !$0.isDone }, order: .byHand)])
            .onGeometryChange(for: Bool.self) { $0.size.width < 480 } action: { isNarrow = $0 }
            .padding(.top, 8)
          }
          if tasks.isEmpty, !app.showsBoard { EmptyMessage(title: "No tasks yet", message: "Add the first step above.") }
          notes
        }
        .padding(.horizontal, 32)
        .padding(.top, 20)
        .padding(.bottom, 60)
        .frame(maxWidth: 1164)
        .frame(maxWidth: .infinity)
      }
      .dragsTasks(drag)
      if let task = app.library.task(app.selectedTaskID) {
        Divider().overlay(Color.line)
        TaskPanel(app: app, task: task).id(task.id).frame(width: 340)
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
  @ViewBuilder private func facts(_ tasks: [TaskItem]) -> some View {
    let summary = ProjectSummary(project, done: tasks.count(where: \.isDone), total: tasks.count, today: app.today)
    Button { app.closeProject() } label: { Label("Projects", systemImage: "arrow.left") }.buttonStyle(BlockButtonStyle()).focusable(false)
    Menu { ProjectStatusItems(app: app, project: project) } label: { Badge(title: project.status.label, tint: project.status.tint) }
      .quietMenu()
      .accessibilityLabel("Status, \(project.status.label)")
    if let health = summary.health { Badge(title: health.label, tint: health.tint) }
    if let dates = project.dates(today: app.today) { Text(dates).padding(.leading, 4).fixedSize() }
    ProgressBar(ratio: summary.ratio, tint: project.tint).frame(minWidth: 80).padding(.horizontal, 8)
    Text("\(summary.done) of \(summary.total)").monospacedDigit().fixedSize()
  }
  @ViewBuilder private var controls: some View {
    @Bindable var app = app
    Tabs("Layout", selection: $app.showsBoard, [false: "List", true: "Board"])
    IconButton(title: "Edit project", symbol: "slider.horizontal.3") { app.editProject(project.id) }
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

/// A card on its way to another column. Only the card and the columns' outlines read it.
@MainActor @Observable
final class BoardDrag {
  private(set) var id: String?
  private(set) var stage: TaskStage?
  private(set) var offset = CGSize.zero
  /// The column it would move to.
  private(set) var target: TaskStage?
  @ObservationIgnored var size = CGSize.zero
  @ObservationIgnored private var isCancelled = false
  @ObservationIgnored private var escape: EscapeKey?

  func move(_ task: TaskItem, to point: CGPoint, by offset: CGSize) {
    guard !isCancelled else { return }
    if id == nil {
      (id, stage) = (task.id, task.stage)
      escape = EscapeKey { [weak self] in self?.cancel() }
    }
    self.offset = offset
    let stages = TaskStage.allCases, isInside = CGRect(origin: .zero, size: size).contains(point)
    let over = isInside ? stages[min(stages.count - 1, Int(point.x / size.width * CGFloat(stages.count)))] : nil
    let target = over == stage ? nil : over
    if target != self.target { self.target = target }
  }
  /// Returns the column to move to, if any.
  func finish() -> TaskStage? {
    defer { stop(); isCancelled = false }
    return target
  }
  func cancel() {
    guard id != nil else { return }
    stop()
    isCancelled = true
  }
  private func stop() { (id, stage, offset, target, escape) = (nil, nil, .zero, nil, nil) }
}

private struct Board: View {
  let app: AppModel
  let tasks: [TaskItem]
  @State private var drag = BoardDrag()

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      ForEach(TaskStage.allCases) { stage in
        let own = tasks.filter { $0.stage == stage }
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 8) {
            Text(stage.label).font(.system(size: 15, weight: .bold))
            if app.preferences.showsCounts { Text("\(own.count)").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk).monospacedDigit() }
          }
          .padding(.horizontal, 4).padding(.bottom, 4)
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isHeader)
          LazyVStack(spacing: 8) {
            ForEach(own) { task in BoardCard(app: app, task: task).modifier(BoardDraggable(app: app, drag: drag, task: task)) }
          }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
        .background(Color.fill, in: .rect(cornerRadius: 16))
        .overlay {
          RoundedRectangle(cornerRadius: 16).strokeBorder(drag.target == stage ? Color.accent : .clear, lineWidth: 2).allowsHitTesting(false)
        }
        // The card stays above the columns it passes.
        .zIndex(drag.stage == stage ? 1 : 0)
      }
    }
    .coordinateSpace(.named("board"))
    .onGeometryChange(for: CGSize.self) { $0.size } action: { drag.size = $0 }
    .onDisappear {
      drag.cancel()
      _ = drag.finish()
    }
  }
}

private struct BoardDraggable: ViewModifier {
  let app: AppModel
  let drag: BoardDrag
  let task: TaskItem
  @GestureState private var isDragging = false

  func body(content: Content) -> some View {
    let isMoving = drag.id == task.id
    content
      .shadow(color: .black.opacity(isMoving ? 0.25 : 0), radius: 14, y: 6)
      .offset(isMoving ? drag.offset : .zero)
      .zIndex(isMoving ? 1 : 0)
      .gesture(
        DragGesture(minimumDistance: 4, coordinateSpace: .named("board"))
          .updating($isDragging) { _, isDragging, _ in isDragging = true }
          .onChanged { drag.move(task, to: $0.location, by: $0.translation) }
          .onEnded { _ in if let stage = drag.finish() { app.move(task, to: stage) } }
      )
      .onChange(of: isDragging) { if !isDragging { _ = drag.finish() } }
  }
}

private struct BoardCard: View {
  let app: AppModel
  let task: TaskItem
  var body: some View {
    HStack(alignment: .top, spacing: 2) {
      Button { app.toggle(task) } label: { Checkbox(isDone: task.isDone, priority: task.priority) }
        .buttonStyle(.plain).focusable(false).padding(.vertical, -9).padding(.leading, -8)
        .accessibilityLabel(task.isDone ? "Mark “\(task.title)” not done" : "Mark “\(task.title)” done")
      VStack(alignment: .leading, spacing: 7) {
        Text(task.title).font(.system(size: 14, weight: .medium)).strikethrough(task.isDone).lineLimit(3)
          .foregroundStyle(task.isDone ? Color.secondaryInk : .ink)
        if task.due != nil || task.priority == .high {
          HStack(spacing: 7) {
            if task.priority == .high, !task.isDone {
              Image(systemName: "flag.fill").font(.system(size: 11)).foregroundStyle(task.priority.color).accessibilityLabel("High priority")
            }
            if task.due != nil {
              Text(task.when(app.today)).font(.system(size: 13)).monospacedDigit()
                .foregroundStyle(task.isOverdue(app.today) ? Color.late : .secondaryInk)
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(12)
    .background(Color.card, in: .rect(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(app.selectedTaskID == task.id ? Color.ink : .clear, lineWidth: 1.5))
    .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
    .contentShape(.rect(cornerRadius: 12))
    .onTapGesture { app.selectTask(task.id) }
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { app.selectTask(task.id) }
    .contextMenu { TaskItems(app: app, task: task) }
  }
}

/// Names a new project or changes one.
struct ProjectForm: View {
  let app: AppModel
  @State private var project: Project
  private let isNew: Bool

  init(app: AppModel, project: Project) {
    self.app = app
    _project = State(initialValue: project)
    isNew = app.library.project(project.id) == nil
  }
  private var isBackwards: Bool { if let start = project.start, let end = project.end { end < start } else { false } }
  private var canSave: Bool { !project.name.allSatisfy(\.isWhitespace) && !isBackwards }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(isNew ? "New project" : "Edit project").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondaryInk)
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
        Menu {
          ForEach(ProjectStatus.allCases) { status in Button(status.label) { project.status = status } }
        } label: {
          MenuPill(title: project.status.label, isRaised: true)
        }
        .quietMenu()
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
        Menu {
          Button("None") { project.notebookID = nil }
          Divider()
          ForEach(app.library.notebooksInOrder, id: \.notebook.id) { entry in
            Button(String(repeating: "    ", count: entry.depth) + entry.notebook.name) { project.notebookID = entry.notebook.id }
          }
        } label: {
          MenuPill(title: app.library.notebook(project.notebookID)?.name ?? "None", isRaised: true)
        }
        .quietMenu()
      }
      row("Color") {
        TintPicker(tint: $project.tint)
      }
      HStack(spacing: 8) {
        Spacer()
        Button("Cancel") { app.dismissOverlay() }.buttonStyle(BlockButtonStyle(isRaised: true)).keyboardShortcut(.cancelAction)
        Button(isNew ? "Create project" : "Save", action: save).buttonStyle(BlockButtonStyle(isPrimary: true))
          .disabled(!canSave).opacity(canSave ? 1 : 0.4)
      }
      .padding(.top, 18)
    }
    .padding(22)
    .frame(maxWidth: 500)
    .floating(radius: 16)
    .onExitCommand { app.dismissOverlay() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(isNew ? "New project" : "Edit project")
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
