import StashEditor
import StashModel
import SwiftUI

struct TasksScreen: View {
  let app: AppModel
  @State private var drag = TaskDrag()
  @State private var isNarrow = false

  var body: some View {
    let list = app.taskList
    let sections = app.library.sections(list, today: app.today)
    HStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          PageTitle("Tasks")
          ScrollView(.horizontal) {
            HStack(spacing: 8) {
              ForEach(TaskList.allCases) { list in
                let count = app.library.count(list, today: app.today)
                Button {
                  app.taskList = list
                  app.selectedTaskID = nil
                } label: {
                  HStack(spacing: 6) {
                    Text(list.label)
                    if count > 0, app.preferences.showsCounts { Text("\(count)").monospacedDigit().opacity(0.65) }
                  }
                }
                .buttonStyle(PillStyle(isOn: app.taskList == list))
                .focusable(false)
              }
            }
          }
          .scrollIndicators(.never)
          .padding(.vertical, 18)
          if list != .completed {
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
                TaskRow(app: app, task: task, showsDate: showsDate(list, section), isCompact: isNarrow, drag: section.order == .fixed ? nil : drag)
                Divider().overlay(Color.line)
              }
            }
          }
          .taskRows(drag, sections)
          .onGeometryChange(for: Bool.self) { $0.size.width < 480 } action: { isNarrow = $0 }
          if !sections.contains(where: { $0.title != "Done" }) { empty(list) }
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

/// What a right-click on a task offers.
struct TaskItems: View {
  let app: AppModel
  let task: TaskItem
  var body: some View {
    Button(task.isDone ? "Mark Not Done" : "Mark Done") { app.toggle(task) }
    Menu("Status") {
      ForEach(TaskStage.allCases) { stage in Button(stage.label) { app.move(task, to: stage) } }
    }
    Menu("Priority") { PriorityItems { priority in app.library.updateTask(task.id) { $0.priority = priority } } }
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
