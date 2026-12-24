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
        TaskPanel(app: app, task: task).id(task.id).frame(width: 340)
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
        Circle().strokeBorder(isDone ? Color.clear : isHovered && priority == .none ? .ink : color, lineWidth: priority == .none ? 1.6 : 2)
        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy))
          .foregroundStyle(isDone ? Color.white : priority == .none ? .ink : color)
          .opacity(isDone || isHovered ? 1 : 0)
      }
      .frame(width: 20, height: 20)
      .frame(width: 36, height: 40)
      .contentShape(.rect)
    }
  }
}

/// Everything about the selected task.
struct TaskPanel: View {
  let app: AppModel
  let task: TaskItem
  @State private var newStep = ""
  @State private var showsDate = false
  @State private var showsTags = false
  @State private var showsReminders = false

  private func bind<Value>(_ key: WritableKeyPath<TaskItem, Value>) -> Binding<Value> {
    Binding(get: { (app.library.task(task.id) ?? task)[keyPath: key] }) { value in
      app.library.updateTask(task.id) { $0[keyPath: key] = value }
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 2) {
          Button(task.isDone ? "Mark not done" : "Mark done") { app.toggle(task) }.buttonStyle(BlockButtonStyle())
          Spacer()
          IconButton(title: "Delete task", symbol: "trash") { app.deleteTask(task.id) }
          IconButton(title: "Close", symbol: "xmark") { app.selectedTaskID = nil }
        }
        TextField("Title", text: bind(\.title), axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 22, weight: .bold)).padding(.vertical, 16)
        row("Project") {
          Menu {
            Button("Inbox") { app.library.updateTask(task.id) { $0.projectID = nil; $0.notebookID = nil } }
            Divider()
            ForEach(app.library.projects) { project in
              Button(project.name) { app.library.updateTask(task.id) { $0.projectID = project.id } }
            }
          } label: {
            MenuPill(title: app.library.project(task.projectID)?.name ?? "Inbox")
          }
          .quietMenu()
        }
        row("Date") {
          Button { showsDate = true } label: { 
            HStack(spacing: 6) {
              if task.repeats != nil { Image(systemName: "repeat").font(.system(size: 11, weight: .semibold)) }
              Text(task.when(app.today)).lineLimit(1).minimumScaleFactor(0.85)
            }
          }
            .help(task.repeats?.label ?? "Change date")
            .buttonStyle(PillStyle())
            .popover(isPresented: $showsDate, arrowEdge: .leading) {
              SchedulePicker(task.schedule) { schedule in app.library.updateTask(task.id) { $0.schedule = schedule } }
            }
        }
        if task.moment != nil {
          row("Reminders") {
            Button(Reminders.summary(task.reminderMinutes(app.preferences.reminders), isTimed: task.isTimed)) { showsReminders = true }
              .buttonStyle(PillStyle())
              .popover(isPresented: $showsReminders, arrowEdge: .leading) {
                ReminderPicker(task: task) { reminders in app.library.updateTask(task.id) { $0.reminders = reminders } }
              }
          }
        }
        row("Status") {
          Menu {
            ForEach(TaskStage.allCases) { stage in Button(stage.label) { app.move(task, to: stage) } }
          } label: {
            MenuPill(title: task.stage.label)
          }
          .quietMenu()
        }
        row("Priority") {
          Menu {
            PriorityItems { priority in app.library.updateTask(task.id) { $0.priority = priority } }
          } label: {
            MenuPill(title: task.priority.label)
          }
          .quietMenu()
        }
        row("Tags") {
          Button { showsTags = true } label: {
            Text(task.tags.isEmpty ? "None" : task.tags.map { "#\($0)" }.joined(separator: " ")).lineLimit(1)
          }
          .buttonStyle(PillStyle())
          .popover(isPresented: $showsTags, arrowEdge: .leading) { TagPicker(library: app.library, tags: task.tags) { app.setTag($0, $1, of: task.id) } }
        }
        TextField("Description", text: bind(\.details), axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(3...12)
          .padding(12).background(Color.fill, in: .rect(cornerRadius: 10)).padding(.top, 14)
        SectionHeading(title: "Steps").padding(.top, 24).padding(.bottom, 4)
        ForEach(task.steps) { step in
          HStack(spacing: 4) {
            Button { toggle(step) } label: { Checkbox(isDone: step.isDone) }.buttonStyle(.plain)
              .accessibilityLabel(step.isDone ? "Mark “\(step.title)” not done" : "Mark “\(step.title)” done")
            Text(step.title).font(.system(size: 14)).strikethrough(step.isDone).foregroundStyle(step.isDone ? Color.secondaryInk : .ink)
          }
          .padding(.leading, -8)
        }
        TextField("Add a step", text: $newStep).textFieldStyle(.plain).font(.system(size: 14)).padding(.vertical, 10)
          .onSubmit {
            let title = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return }
            app.library.updateTask(task.id) { $0.steps.append(TaskItem.Step(title: title)) }
            newStep = ""
          }
      }
      .padding(18)
    }
    .onExitCommand { app.selectedTaskID = nil }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Task details")
  }
  private func toggle(_ step: TaskItem.Step) {
    app.library.updateTask(task.id) { task in
      if let index = task.steps.firstIndex(where: { $0.id == step.id }) { task.steps[index].isDone.toggle() }
    }
  }
  private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    HStack {
      Text(title).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 78, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
    .frame(minHeight: 40)
  }
}
