import StashEditor
import StashModel
import SwiftUI

private extension TaskSection {
  var headingStage: TaskStage? {
    guard let task = tasks.first, !task.isOpen, title == task.stage.label else { return nil }
    return task.stage
  }
}

private struct TaskSelection: Equatable {
  let list: TaskList
  let filter: String?
}

struct TasksScreen: View {
  let app: AppModel
  @State private var drag = TaskDrag()
  @State private var rowWidth: CGFloat = 600

  var body: some View {
    let list = app.taskList
    let filter = app.filter(app.filterID)
    let dates = app.taskDates, today = app.calendar.today
    let sections = filter.map { app.library.sections($0, today: today, dates: dates) }
      ?? app.library.sections(list, today: today, dates: dates)
    TaskCalendarWorkspace(app: app, drag: drag) {
      StashScrollView {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: Spacing.pageActions) {
            PageTitle("Tasks")
            Spacer(minLength: 0)
            if let filter { FilterButtons(app: app, filter: filter) }
            CalendarSplitToggle(app: app)
          }
          .frame(height: 39)
          TaskTabs(app: app, dates: dates, compact: rowWidth < 440).padding(.vertical, 18)
          VStack(alignment: .leading, spacing: 0) {
            if let filter {
              Text(app.library.summary(of: filter)).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk).padding(.bottom, 14)
              if filter.status != .done {
                // A changed filter starts new tasks differently.
                AddTaskField(app, rowWidth < 440 ? "Add a task" : "Add a task to “\(filter.name)”", .init(filter, app)).id(filter).zIndex(1)
              }
            } else if list != .completed {
              AddTaskField(
                app, rowWidth < 310 ? "Add a task" : "Add a task, like “call the plumber 3pm”",
                .init(isToday: list == .today, priority: list == .high ? .high : .none)
              )
              .id(list)
              .zIndex(1)
            }
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(sections) { section in
                SectionHeading(title: section.title, count: section.tasks.count, taskStage: section.headingStage).padding(.top, 28).padding(.bottom, 6)
                ForEach(section.tasks) { task in
                  TaskRow(app: app, task: task, showsDate: filter != nil || showsDate(list, section), isCompact: rowWidth < 480, isTight: rowWidth < 340, drag: section.order == .fixed && !(app.showsCalendarSplit && task.isOpen) ? nil : drag)
                  Divider().overlay(Color.line)
                }
              }
            }
            .taskRows(drag, sections)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
            if let filter {
              if sections.isEmpty { EmptyMessage(title: "No tasks match", message: "“\(filter.name)” updates by itself as tasks change.") }
            } else if !sections.contains(where: { $0.title != "Done" }) {
              empty(list)
            }
          }
          .tabReveal(on: TaskSelection(list: list, filter: filter?.id))
        }
        .pageFrame(.list)
        .frame(maxWidth: .infinity)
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
  let dates: TaskDates
  let compact: Bool
  @State private var rowWidth: CGFloat?
  @State private var position = ScrollPosition()

  var body: some View {
    HStack(spacing: Spacing.filters) {
      if compact { switcher } else { tabs.frame(maxWidth: rowWidth) }
      Button { app.newFilter() } label: { PillLabel("Filter", "plus") }
        .buttonStyle(PillStyle()).focusable(false).fixedSize()
        .creationAnchor(.newFilter).help("New filter").accessibilityLabel("New filter")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var switcher: some View {
    let filter = app.filter(open)
    let title = filter?.name ?? app.taskList.label
    let count = filter.map { app.library.count($0, today: app.calendar.today, dates: dates) }
      ?? app.library.count(app.taskList, today: app.calendar.today, dates: dates)
    return Dropdown(width: 260) {
      let lists = TaskList.allCases.map { list in
        MenuChoice(list.label, icon(list), selected: filter == nil && app.taskList == list) {
          app.taskList = list
          app.selectedTaskID = nil
        }
      }
      let filters = app.preferences.filters.map { item in
        MenuChoice(item.name, "funnel", selected: item.id == open) { app.openFilter(item.id) }
      }
      return filters.isEmpty ? lists : lists + [.divider] + filters
    } label: {
      MenuPill(title: app.preferences.showsCounts && count > 0 ? "\(title)  \(count)" : title, isOn: true)
        .truncationMode(.middle)
    }
    .help(title).accessibilityLabel("Task list, \(title)")
  }
  private func icon(_ list: TaskList) -> String {
    switch list {
    case .today: "sun"
    case .next7: "calendar-days"
    case .inbox: "inbox"
    case .high: "flag"
    case .completed: "circle-check"
    }
  }
  private var tabs: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Spacing.filters) {
        ForEach(TaskList.allCases) { list in
          pill(list.label, app.library.count(list, today: app.calendar.today, dates: dates), isOn: open == nil && app.taskList == list) {
            app.taskList = list
            app.selectedTaskID = nil
          }
        }
        Rectangle().fill(Color.line).frame(width: 1, height: 24).padding(.horizontal, 4)
        ForEach(app.preferences.filters) { filter in
          pill(filter.name, app.library.count(filter, today: app.calendar.today, dates: dates), symbol: "funnel", isOn: open == filter.id) { app.openFilter(filter.id) }
            .contextMenu { FilterItems(app: app, filter: filter) }
            .creationAnchor(.filterTab(filter.id)).id(filter.id)
        }
      }
      .slidingCapsule(selection: TaskSelection(list: app.taskList, filter: open))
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
      HStack(spacing: Spacing.pillLabel) {
        if let symbol { Icon(symbol, size: IconSize.pill) }
        Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220, alignment: .leading).fixedSize()
        if count > 0, app.preferences.showsCounts { Text("\(count)").monospacedDigit().opacity(0.65) }
      }
    }
    .buttonStyle(PillStyle(isOn: isOn, isTab: true))
    .help(title)
    .focusable(false)
  }
}

/// What a right-click on a task offers.
struct TaskItems: View {
  let app: AppModel
  let task: TaskItem
  var body: some View {
    if task.isCancelled { Button("Reopen") { app.move(task, to: .toDo) } }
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

struct SubtaskCheck: View {
  let isDone: Bool
  var body: some View {
    Hoverable { isHovered in
      ZStack {
        Circle().fill(isDone ? Color(nsColor: Theme.done) : .clear)
        Circle().strokeBorder(isDone ? Color.clear : isHovered ? .ink : .secondaryInk, lineWidth: 2)
        Icon("check", size: 13, stroke: 3)
          .foregroundStyle(isDone ? Color.white : .ink)
          .opacity(isDone || isHovered ? 1 : 0)
      }
      .frame(width: 20, height: 20)
      .frame(width: 36, height: 40)
      .contentShape(.rect)
    }
  }
}
