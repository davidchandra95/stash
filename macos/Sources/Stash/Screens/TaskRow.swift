import StashModel
import SwiftUI

/// A task in a list. Everything it shows can be changed right there.
struct TaskRow: View {
  let app: AppModel
  let task: TaskItem
  var showsDate = false
  var showsProject = true
  /// In a narrow column a row leaves out the subtasks, tags and most buttons.
  var isCompact = false
  var isTight = false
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
      Button { app.toggle(task) } label: { Checkbox(isDone: task.isDone, isCancelled: task.isCancelled, priority: task.priority) }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel(task.isDone ? "Mark “\(task.title)” not done" : "Mark “\(task.title)” done")
      Button { app.selectTask(task.id) } label: {
        Text(task.title).font(.system(size: 15, weight: .medium)).strikethrough(!task.isOpen).lineLimit(1)
          .foregroundStyle(task.isOpen ? Color.ink : .secondaryInk)
          .frame(minWidth: 60, maxWidth: .infinity, minHeight: app.preferences.isCompact ? 38 : 48, alignment: .leading)
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .help(task.title)
      .accessibilityLabel(task.title + (task.isCancelled ? ", \(task.stage.label)" : task.priority == .none ? "" : ", \(task.priority.label) priority"))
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
      if let drag, !drag.sections.contains(where: { $0.order == .fixed && $0.tasks.contains { $0.id == task.id } }) {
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
    SchedulePicker(app.calendar.clock.schedule(of: task), today: app.calendar.today) { app.setSchedule($0, of: task) }
  }
  private var buttons: some View {
    HStack(spacing: 0) {
      Button { app.editTask(task.id) } label: { RowSymbol("pencil") }
        .buttonStyle(.plain).help("Edit task (⌘E)").accessibilityLabel("Edit task")
      if !isCompact {
        Button { choice = .dateButton } label: { RowSymbol("calendar-days") }
          .buttonStyle(.plain).help("Set date").accessibilityLabel("Set date")
          .popover(isPresented: isChoosing(.dateButton), arrowEdge: .bottom) { schedule }
        Dropdown { MenuChoice.priorities(task.priority) { app.setPriority($0, of: task.id) } } label: { RowSymbol("flag") }
          .fixedSize().help("Set priority").accessibilityLabel("Set priority")
      }
    }
    .focusable(false)
  }
  @ViewBuilder private var properties: some View {
    HStack(spacing: 0) {
      if task.isCancelled, !showsProject {
        Text(task.stage.label).foregroundStyle(Color.secondaryInk).fixedSize().padding(.horizontal, 6)
      }
      if !isCompact, !task.steps.isEmpty {
        Text("\(task.steps.count(where: \.isDone))/\(task.steps.count)").foregroundStyle(Color.secondaryInk).padding(.horizontal, 6)
          .accessibilityLabel("\(task.steps.count(where: \.isDone)) of \(task.steps.count) subtasks done")
      }
      if (when != nil || task.repeats != nil) && !(isTight && task.isCancelled) {
        Button { choice = .date } label: {
          Property {
            HStack(spacing: 5) {
              if task.repeats != nil { Icon("repeat", size: 14) }
              if let when { Text(when).lineLimit(1) }
            }
            .foregroundStyle(task.isOpen && (app.calendar.clock.due(of: task) ?? app.calendar.today) < app.calendar.today ? Color.late : .secondaryInk)
          }
        }
        .buttonStyle(.plain).help(dateLabel)
        .accessibilityLabel("Date, \(dateLabel)")
        .popover(isPresented: isChoosing(.date), arrowEdge: .bottom) { schedule }
      }
      if !isCompact, !task.tags.isEmpty {
        let tags = task.tags.map { "#\($0)" }.joined(separator: " ")
        Button { choice = .tags } label: {
          Property { Text(tags).foregroundStyle(Color.secondaryInk).lineLimit(1).truncationMode(.middle) }
            .frame(maxWidth: 132)
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain).help(tags).accessibilityLabel("Tags, \(task.tags.joined(separator: ", "))")
        .popover(isPresented: isChoosing(.tags), arrowEdge: .bottom) {
          TagPicker(library: app.library, tags: task.tags) { app.setTag($0, $1, of: task.id) }
        }
      }
      if showsProject, !isTight, let project = app.library.project(task.projectID) {
        Dropdown(width: 248) { MenuChoice.projects(app.library, task.projectID) { app.setProject($0, of: task.id) } } label: {
          Hoverable { isHovered in
            Badge(title: project.name, tint: project.tint, maxWidth: isCompact ? 96 : 150).opacity(isHovered ? 0.75 : 1)
          }
        }
        .fixedSize().padding(.leading, 6).help(project.name).accessibilityLabel("Project, \(project.name)")
      }
    }
    .font(.system(size: 14))
    .monospacedDigit()
    .focusable(false)
  }
  private var when: String? {
    let shown = app.calendar.clock.schedule(of: task)
    if !showsDate { return shown.time?.label }
    if isTight, let day = shown.day {
      if day == app.calendar.today, let time = shown.time { return time.label }
      return day.name(today: app.calendar.today)
    }
    return shown.label(app.calendar.today)
  }
  private var dateLabel: String {
    let shown = app.calendar.clock.schedule(of: task)
    return [shown.label(app.calendar.today), task.repeats?.label].compactMap { $0 }.joined(separator: ", ")
  }
}

private struct RowSymbol: View {
  let name: String
  init(_ name: String) { self.name = name }
  var body: some View {
    Hoverable { isHovered in
      Icon(name, size: 17)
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

/// Changes a task in its place in the list.
private struct TaskEditor: View {
  let app: AppModel
  let composer: Composer

  var body: some View {
    ComposerBox(
      composer: composer, library: app.library, placeholder: "Task name", action: ("Save", "check"),
      submit: { if !composer.draft.isEmpty { app.finishEdit() } }, cancel: cancel
    )
    .background { ComposerFrame() }
    .onExitCommand(perform: cancel)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Edit task")
  }
  private func cancel() { app.finishEdit(saving: false) }
}
