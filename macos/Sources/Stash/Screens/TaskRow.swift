import StashModel
import SwiftUI

/// A task in a list. Everything it shows can be changed right there.
struct TaskRow: View {
  let app: AppModel
  let task: TaskItem
  var showsDate = false
  var showsProject = true
  /// In a narrow column a row leaves out the steps, tags and most buttons.
  var isCompact = false
  /// Set where tasks can be put in order.
  var drag: TaskDrag?

  private enum Choice { case dateButton, date, tags }
  @State private var isHovered = false
  /// What is being chosen. The buttons stay while it is open.
  @State private var choice: Choice?
  private static let gutter: CGFloat = 24

  var body: some View {
    if let edit = app.taskEdit, edit.id == task.id {
      TaskEditor(app: app, composer: edit.composer).id(ObjectIdentifier(edit.composer)).padding(.vertical, 8).zIndex(1)
    } else {
      row
    }
  }
  private var row: some View {
    let isMoving = drag?.task?.id == task.id
    let isActive = isHovered && drag?.task == nil || choice != nil
    return HStack(spacing: 4) {
      Button { app.toggle(task) } label: { Checkbox(isDone: task.isDone, priority: task.priority) }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel(task.isDone ? "Mark “\(task.title)” not done" : "Mark “\(task.title)” done")
      Button { app.selectTask(task.id) } label: {
        Text(task.title).font(.system(size: 15, weight: .medium)).strikethrough(task.isDone).lineLimit(1)
          .foregroundStyle(task.isDone ? Color.secondaryInk : .ink)
          .frame(minWidth: 60, maxWidth: .infinity, minHeight: app.preferences.isCompact ? 38 : 48, alignment: .leading)
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(task.title + (task.priority == .none ? "" : ", \(task.priority.label) priority"))
      if isActive { buttons }
      properties.layoutPriority(1)
    }
    .padding(.trailing, 8)
    .opacity(isMoving ? 0 : 1)
    .background(isMoving || app.selectedTaskID == task.id ? Color.fill : .clear, in: .rect(cornerRadius: 10))
    .contentShape(.rect)
    .onTapGesture { app.selectTask(task.id) }
    .contextMenu {
      TaskItems(app: app, task: task)
      if let drag {
        Divider()
        Button("Move Up") { app.place(task, by: -1, in: drag.sections) }
        Button("Move Down") { app.place(task, by: 1, in: drag.sections) }
      }
    }
    // The handle sits outside the column, but still counts as part of the row.
    .padding(.leading, drag == nil ? 0 : Self.gutter)
    .overlay(alignment: .leading) { if let drag { handle(drag, isVisible: isActive) } }
    .contentShape(.rect)
    .onHover { isHovered in
      self.isHovered = isHovered
      if isHovered { app.hoveredTaskID = task.id } else if app.hoveredTaskID == task.id { app.hoveredTaskID = nil }
    }
    .padding(.leading, drag == nil ? -8 : -8 - Self.gutter)
    .onDisappear {
      if app.hoveredTaskID == task.id { app.hoveredTaskID = nil }
      drag?.frames[task.id] = nil
    }
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TaskDrag.rows)) } action: { drag?.frames[task.id] = $0 }
  }

  private func handle(_ drag: TaskDrag, isVisible: Bool) -> some View {
    Grid(horizontalSpacing: 3, verticalSpacing: 3) {
      ForEach(0..<3, id: \.self) { _ in
        GridRow { ForEach(0..<2, id: \.self) { _ in Circle().fill(Color.secondaryInk).frame(width: 3, height: 3) } }
      }
    }
    // Only the dots fade: a view that is all clear can't be pressed.
    .opacity(isVisible ? 1 : 0)
    .frame(width: Self.gutter, height: 40)
    .overlay {
      TaskGrip { handle, event in
        app.finishEdit()
        // Not animated: the lazy list then goes on showing the old order.
        drag.press(task, handle, event) { task, target in app.place(task, in: target.section, at: target.index) }
      }
    }
    .help("Drag to move")
    .accessibilityHidden(true)
  }

  // MARK: Quick changes

  private func isChoosing(_ choice: Choice) -> Binding<Bool> {
    Binding(get: { self.choice == choice }) { self.choice = $0 ? choice : self.choice == choice ? nil : self.choice }
  }
  private var schedule: some View {
    SchedulePicker(task.schedule) { app.setSchedule($0, of: task) }
  }
  private var buttons: some View {
    HStack(spacing: 0) {
      Button { app.editTask(task.id) } label: { RowSymbol("pencil") }
        .buttonStyle(.plain).help("Edit task (⌘E)").accessibilityLabel("Edit task")
      if !isCompact {
        Button { choice = .dateButton } label: { RowSymbol("calendar") }
          .buttonStyle(.plain).help("Set date").accessibilityLabel("Set date")
          .popover(isPresented: isChoosing(.dateButton), arrowEdge: .bottom) { schedule }
        Menu { PriorityItems { app.setPriority($0, of: task.id) } } label: { RowSymbol("flag") }
          .quietMenu().help("Set priority").accessibilityLabel("Set priority")
      }
    }
    .focusable(false)
  }
  @ViewBuilder private var properties: some View {
    HStack(spacing: 0) {
      if !isCompact, !task.steps.isEmpty {
        Text("\(task.steps.count(where: \.isDone))/\(task.steps.count)").foregroundStyle(Color.secondaryInk).padding(.horizontal, 6)
          .accessibilityLabel("\(task.steps.count(where: \.isDone)) of \(task.steps.count) steps done")
      }
      if when != nil || task.repeats != nil {
        Button { choice = .date } label: {
          Property {
            HStack(spacing: 5) {
              if task.repeats != nil { Image(systemName: "repeat").font(.system(size: 11, weight: .semibold)) }
              if let when { Text(when).lineLimit(1) }
            }
            .foregroundStyle(task.isOverdue(app.today) ? Color.late : .secondaryInk)
          }
        }
        .buttonStyle(.plain).help(task.repeats?.label ?? "Change date")
        .accessibilityLabel("Date, \(task.when(app.today))\(task.repeats.map { ", " + $0.label } ?? "")")
        .popover(isPresented: isChoosing(.date), arrowEdge: .bottom) { schedule }
      }
      if !isCompact, !task.tags.isEmpty {
        Button { choice = .tags } label: {
          Property { Text(task.tags.map { "#\($0)" }.joined(separator: " ")).foregroundStyle(Color.secondaryInk).lineLimit(1) }
        }
        .buttonStyle(.plain).help("Change tags").accessibilityLabel("Tags, \(task.tags.joined(separator: ", "))")
        .popover(isPresented: isChoosing(.tags), arrowEdge: .bottom) {
          TagPicker(library: app.library, tags: task.tags) { app.setTag($0, $1, of: task.id) }
        }
      }
      if showsProject, let project = app.library.project(task.projectID) {
        Menu { ProjectChoices(library: app.library) { app.setProject($0, of: task.id) } } label: {
          Hoverable { isHovered in
            Badge(title: project.name, tint: project.tint, maxWidth: isCompact ? 96 : 150).opacity(isHovered ? 0.75 : 1)
          }
        }
        .quietMenu().padding(.leading, 6).help("Change project").accessibilityLabel("Project, \(project.name)")
      }
    }
    .font(.system(size: 14))
    .monospacedDigit()
    .focusable(false)
  }
  private var when: String? {
    if showsDate { return task.due == nil ? nil : task.when(app.today) }
    return task.time?.label
  }
}

private struct RowSymbol: View {
  let name: String
  init(_ name: String) { self.name = name }
  var body: some View {
    Hoverable { isHovered in
      Image(systemName: name).font(.system(size: 14, weight: .medium))
        .foregroundStyle(isHovered ? Color.ink : .secondaryInk)
        .frame(width: 30, height: 30)
        .background(isHovered ? Color.strongFill : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
    }
  }
}
/// Something about a task that can be clicked.
private struct Property<Content: View>: View {
  @ViewBuilder let content: Content
  var body: some View {
    Hoverable { isHovered in
      content.padding(.horizontal, 6).frame(height: 28)
        .background(isHovered ? Color.strongFill : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
    }
  }
}

struct ProjectChoices: View {
  let library: Library
  let choose: (String?) -> Void
  var body: some View {
    Button("Inbox", systemImage: "tray") { choose(nil) }
    Divider()
    ForEach(library.projects) { project in Button(project.name) { choose(project.id) } }
  }
}

/// Changes a task in its place in the list.
private struct TaskEditor: View {
  let app: AppModel
  let composer: Composer

  var body: some View {
    ComposerBox(
      composer: composer, library: app.library, placeholder: "Task name", action: ("Save", "checkmark"),
      submit: { if !composer.draft.isEmpty { app.finishEdit() } }, cancel: cancel
    )
    .background { ComposerFrame() }
    .onExitCommand(perform: cancel)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Edit task")
  }
  private func cancel() { app.finishEdit(saving: false) }
}
