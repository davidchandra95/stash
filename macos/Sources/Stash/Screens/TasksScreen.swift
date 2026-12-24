import StashEditor
import StashModel
import SwiftUI

struct TasksScreen: View {
  let app: AppModel
  @State private var drag = TaskDrag()
  @State private var isNarrow = false

  var body: some View {
    let list = app.taskList
    let filter = app.filter(app.filterID)
    let sections = filter.map { app.library.sections($0, today: app.today) } ?? app.library.sections(list, today: app.today)
    HStack(spacing: 0) {
      StashScrollView {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 8) {
            PageTitle("Tasks")
            Spacer(minLength: 0)
            if let filter { FilterButtons(app: app, filter: filter) }
          }
          .frame(height: 39)
          TaskTabs(app: app).padding(.vertical, 18)
          if let filter {
            Text(app.library.summary(of: filter)).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).padding(.bottom, 14)
            if filter.status != .done {
              // A changed filter starts new tasks differently.
              AddTaskField(app, "Add a task to “\(filter.name)”", .init(filter, app)).id(filter).zIndex(1)
            }
          } else if list != .completed {
            AddTaskField(
              app, "Add a task, like “call the plumber 3pm”",
              .init(isToday: list == .today, priority: list == .high ? .high : .none)
            )
            .id(list)
            .zIndex(1)
          }
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(sections) { section in
              SectionHeading(title: section.title, count: section.tasks.count).padding(.top, 28).padding(.bottom, 6)
              ForEach(section.tasks) { task in
                TaskRow(app: app, task: task, showsDate: filter != nil || showsDate(list, section), isCompact: isNarrow, drag: section.order == .fixed ? nil : drag)
                Divider().overlay(Color.line)
              }
            }
          }
          .taskRows(drag, sections)
          .onGeometryChange(for: Bool.self) { $0.size.width < 480 } action: { isNarrow = $0 }
          if let filter {
            if sections.isEmpty { EmptyMessage(title: "No tasks match", message: "“\(filter.name)” updates by itself as tasks change.") }
          } else if !sections.contains(where: { $0.title != "Done" }) {
            empty(list)
          }
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 60)
        .frame(maxWidth: 994)
        .frame(maxWidth: .infinity)
      }
      .dragsTasks(drag)
      if let task = app.library.task(app.selectedTaskID) {
        Divider().overlay(Color.line)
        TaskPanel(app: app, task: task).id(task.id).frame(width: TaskPanel.width)
      }
    }
  }
  /// The heading already says the day in some lists.
  private func showsDate(_ list: TaskList, _ section: TaskSection) -> Bool {
    section.title == "Overdue" || [.inbox, .high, .completed].contains(list)
  }
  private func empty(_ list: TaskList) -> some View {
    switch list {
    case .today: EmptyMessage(title: "That’s today done", message: "Anything you add above lands here.")
    case .next7: EmptyMessage(title: "A clear week", message: "Tasks with a date show up here.")
    case .inbox: EmptyMessage(title: "Inbox is clear", message: "Tasks without a project wait here.")
    case .high: EmptyMessage(title: "Nothing urgent", message: "Type p1 in a task to put it here.")
    case .completed: EmptyMessage(title: "Nothing completed yet", message: "Tasks you finish are kept here.")
    }
  }
}

/// The lists, and then the filters.
private struct TaskTabs: View {
  let app: AppModel
  @State private var rowWidth: CGFloat?
  @State private var position = ScrollPosition()

  var body: some View {
    HStack(spacing: 8) {
      tabs.frame(maxWidth: rowWidth)
      Button { app.newFilter() } label: { PillLabel("Filter", "plus") }
        .buttonStyle(PillStyle()).focusable(false).fixedSize()
        .creationAnchor(.newFilter).help("New filter").accessibilityLabel("New filter")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var tabs: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(TaskList.allCases) { list in
          pill(list.label, app.library.count(list, today: app.today), isOn: open == nil && app.taskList == list) {
            app.taskList = list
            app.selectedTaskID = nil
          }
        }
        Rectangle().fill(Color.line).frame(width: 1, height: 24).padding(.horizontal, 4)
        ForEach(app.preferences.filters) { filter in
          pill(filter.name, app.library.count(filter, today: app.today), symbol: "funnel", isOn: open == filter.id) { app.openFilter(filter.id) }
            .contextMenu { FilterItems(app: app, filter: filter) }
            .creationAnchor(.filterTab(filter.id)).id(filter.id)
        }
      }
      .scrollTargetLayout()
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
    }
    .scrollIndicators(.never)
    .scrollPosition($position)
    .task(id: open) {
      guard let open else { return }
      // The new tab and its count reach their final width after the form fades out.
      try? await Task.sleep(for: .milliseconds(200))
      guard !Task.isCancelled else { return }
      if open == app.preferences.filters.last?.id { position.scrollTo(edge: .trailing) }
      else { position.scrollTo(id: open, anchor: .center) }
    }
  }
  private var open: String? { app.filter(app.filterID)?.id }
  private func pill(_ title: String, _ count: Int, symbol: String? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if let symbol { Icon(symbol, size: 15) }
        Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220, alignment: .leading).fixedSize()
        if count > 0, app.preferences.showsCounts { Text("\(count)").monospacedDigit().opacity(0.65) }
      }
    }
    .buttonStyle(PillStyle(isOn: isOn))
    .help(title)
    .focusable(false)
  }
}

/// What a right-click on a task offers.
struct TaskItems: View {
  let app: AppModel
  let task: TaskItem
  var body: some View {
    Button(task.isDone ? "Mark Not Done" : "Mark Done") { app.toggle(task) }
    Menu("Status") { NativeChoices(items: MenuChoice.stages(task.stage) { app.move(task, to: $0) }) }
    Menu("Priority") { NativeChoices(items: MenuChoice.priorities(task.priority) { priority in app.library.updateTask(task.id) { $0.priority = priority } }) }
    Menu("Due") {
      Button("Today") { app.library.updateTask(task.id) { $0.due = app.today } }
      Button("Tomorrow") { app.library.updateTask(task.id) { $0.due = app.today.adding(days: 1) } }
      Button("No Date") { app.library.updateTask(task.id) { $0.schedule = Schedule() } }
    }
    Divider()
    Button("Delete", role: .destructive) { app.deleteTask(task.id) }
  }
}

struct Checkbox: View {
  let isDone: Bool
  /// Colors the ring.
  var priority = Priority.none
  var body: some View {
    Hoverable { isHovered in
      let color = priority == .none ? Color.secondaryInk : priority.color
      ZStack {
        Circle().fill(isDone ? Color(nsColor: Theme.done) : priority == .none ? .clear : color.opacity(0.13))
        Circle().strokeBorder(isDone ? Color.clear : isHovered && priority == .none ? .ink : color, lineWidth: 2)
        Icon("check", size: 13, stroke: 3)
          .foregroundStyle(isDone ? Color.white : priority == .none ? .ink : color)
          .opacity(isDone || isHovered ? 1 : 0)
      }
      .frame(width: 20, height: 20)
      .frame(width: 36, height: 40)
      .contentShape(.rect)
    }
  }
}
