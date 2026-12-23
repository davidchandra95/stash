import os
import StashDocument
import StashModel
import SwiftUI

/// Everything about the selected task, one line for each thing. A click on a line changes it.
struct TaskPanel: View {
  static let width: CGFloat = 356
  let app: AppModel
  let task: TaskItem
  @State private var newStep = ""
  @State private var choice: Choice?
  @State private var mentions: [String] = []

  private enum Choice { case date, repeats, reminders, tags }

  private func bind<Value>(_ key: WritableKeyPath<TaskItem, Value>) -> Binding<Value> {
    Binding(get: { (app.library.task(task.id) ?? task)[keyPath: key] }) { value in
      app.library.updateTask(task.id) { $0[keyPath: key] = value }
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 2) {
          Button { app.toggle(task) } label: { Label(task.isDone ? "Mark not done" : "Mark done", icon: "check") }.buttonStyle(BlockButtonStyle())
          Spacer()
          IconButton(title: "Delete task", symbol: "trash") { app.deleteTask(task.id) }
          IconButton(title: "Close", symbol: "x") { app.selectedTaskID = nil }
        }
        TextField("Title", text: bind(\.title), axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 22, weight: .bold)).tracking(-0.4).padding(.top, 16)
        TextField("Description", text: bind(\.details), prompt: Text("Description").foregroundStyle(Color.secondaryInk), axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 15)).lineSpacing(2).lineLimit(1...12).padding(.top, 8).padding(.bottom, 14)
        properties
        steps.padding(.top, 26)
        if !mentions.isEmpty { mentionList.padding(.top, 28) }
      }
      .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 28)
    }
    .task { mentions = await app.notesMentioning(task) }
    .onExitCommand { app.selectedTaskID = nil }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Task details")
  }

  // MARK: Properties

  @ViewBuilder private var properties: some View {
    let project = app.library.project(task.projectID)
    Menu { ProjectChoices(library: app.library) { app.setProject($0, of: task.id) } } label: {
      PropertyLine(title: "Project", symbol: "target", value: project?.name ?? "Inbox") {
        if let project { RoundedRectangle(cornerRadius: 3).fill(project.tint.waves[0]).frame(width: 10, height: 10) } else { Icon("inbox", size: 16) }
      }
    }
    .lineMenu("Project, \(project?.name ?? "Inbox")")
    line("Date", "calendar-days", task.due == nil ? nil : task.when(app.today), color: task.isOverdue(app.today) ? .late : .ink, .date) {
      SchedulePicker(task.schedule, choose: setSchedule)
    }
    line("Repeat", "repeat", task.repeats?.label, .repeats) { SchedulePicker(task.schedule, page: .repeats, choose: setSchedule) }
    let minutes = task.moment == nil ? [] : task.reminderMinutes(app.preferences.reminders)
    line("Reminder", "bell", minutes.isEmpty ? nil : Reminders.summary(minutes, isTimed: task.isTimed), .reminders) {
      // Reminders count back from a date, so without one that comes first.
      if task.moment == nil {
        SchedulePicker(task.schedule, choose: setSchedule)
      } else {
        ReminderPicker(task: task) { reminders in app.library.updateTask(task.id) { $0.reminders = reminders } }
      }
    }
    .help(task.moment == nil ? "Needs a date first" : "")
    Menu { PriorityItems { app.setPriority($0, of: task.id) } } label: {
      PropertyLine(title: "Priority", symbol: "flag", value: task.priority == .none ? nil : task.priority.label, color: task.priority.color) {
        if task.priority != .none { Icon("flag.fill", size: 16) }
      }
    }
    .lineMenu("Priority, \(task.priority.label)")
    Menu {
      ForEach(TaskStage.allCases) { stage in Button(stage.label) { app.move(task, to: stage) } }
    } label: {
      PropertyLine(title: "Status", symbol: "circle-play", value: task.stage.label) {}
    }
    .lineMenu("Status, \(task.stage.label)")
    line("Tags", "hash", task.tags.isEmpty ? nil : task.tags.map { "#\($0)" }.joined(separator: " "), .tags) {
      TagPicker(library: app.library, tags: task.tags) { app.setTag($0, $1, of: task.id) }
    }
  }
  private func setSchedule(_ schedule: Schedule) { app.library.updateTask(task.id) { $0.schedule = schedule } }

  /// A line whose value is chosen in a popover.
  private func line(
    _ title: String, _ symbol: String, _ value: String?, color: Color = .ink, _ choice: Choice, @ViewBuilder _ picker: @escaping () -> some View
  ) -> some View {
    Button { self.choice = choice } label: { PropertyLine(title: title, symbol: symbol, value: value, color: color) {} }
      .buttonStyle(.plain).focusable(false)
      .accessibilityLabel("\(title), \(value ?? "none")")
      .popover(isPresented: Binding(get: { self.choice == choice }) { if !$0, self.choice == choice { self.choice = nil } }, arrowEdge: .leading) { picker() }
  }

  // MARK: Subtasks

  private var steps: some View {
    VStack(alignment: .leading, spacing: 0) {
      SectionHeading(title: "Subtasks").padding(.bottom, 4)
      ForEach(task.steps) { step in
        Button { toggle(step) } label: {
          HStack(spacing: 8) {
            Text(step.title).font(.system(size: 15)).strikethrough(step.isDone).foregroundStyle(step.isDone ? Color.secondaryInk : .ink)
              .multilineTextAlignment(.leading).padding(.vertical, 12)
            Spacer(minLength: 0)
            Checkbox(isDone: step.isDone).padding(.trailing, -8)
          }
          .contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel(step.isDone ? "Mark “\(step.title)” not done" : "Mark “\(step.title)” done")
        Divider().overlay(Color.line)
      }
      HStack(spacing: 12) {
        Icon("plus").foregroundStyle(Color.secondaryInk).accessibilityHidden(true)
        TextField("Add a subtask", text: $newStep, prompt: Text("Add a subtask").foregroundStyle(Color.secondaryInk)).textFieldStyle(.plain).font(.system(size: 15)).frame(height: 44)
          .onSubmit {
            let title = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return }
            app.library.updateTask(task.id) { $0.steps.append(TaskItem.Step(title: title)) }
            newStep = ""
          }
      }
    }
  }
  private func toggle(_ step: TaskItem.Step) {
    app.library.updateTask(task.id) { task in
      if let index = task.steps.firstIndex(where: { $0.id == step.id }) { task.steps[index].isDone.toggle() }
    }
  }

  // MARK: Notes

  private var mentionList: some View {
    VStack(alignment: .leading, spacing: 0) {
      SectionHeading(title: "Mentioned in").padding(.bottom, 6)
      ForEach(mentions.compactMap(app.library.note)) { note in
        let notebook = app.library.notebook(of: note)
        Button { app.open(note.id) } label: {
          HStack(spacing: 12) {
            Thumbnail(tint: notebook?.tint ?? .grey, seed: note.id)
            VStack(alignment: .leading, spacing: 2) {
              Text(note.displayTitle).font(.system(size: 15, weight: .semibold))
              Text(note.text.isEmpty ? "No text yet" : note.text).font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let notebook { Badge(title: notebook.name, tint: notebook.tint, maxWidth: 110) }
          }
          .padding(.horizontal, 10).frame(height: 60)
        }
        .buttonStyle(RowButtonStyle()).focusable(false)
      }
      .padding(.horizontal, -10)
    }
  }
}

/// An icon, a grey label and what is chosen, lined up with the lines around it.
private struct PropertyLine<Mark: View>: View {
  let title: String
  let symbol: String
  /// Nil shows a grey "None".
  let value: String?
  var color = Color.ink
  @ViewBuilder let mark: Mark
  var body: some View {
    Hoverable { isHovered in
      HStack(spacing: 0) {
        Icon(symbol).foregroundStyle(Color.secondaryInk).frame(width: 30, alignment: .leading)
        Text(title).foregroundStyle(Color.secondaryInk).frame(width: 88, alignment: .leading)
        HStack(spacing: 8) {
          mark
          Text(value ?? "None").monospacedDigit().lineLimit(2).multilineTextAlignment(.leading)
        }
        .foregroundStyle(value == nil ? Color.secondaryInk : color)
        Spacer(minLength: 0)
      }
      .font(.system(size: 15))
      .padding(.horizontal, 10).padding(.vertical, 4)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(isHovered ? Color.fill : .clear, in: .rect(cornerRadius: 10))
      .contentShape(.rect)
    }
    .padding(.horizontal, -10)
    // Or a menu reads out each part as a button of its own.
    .accessibilityElement(children: .combine)
  }
}
extension View {
  /// A menu as wide as its line.
  fileprivate func lineMenu(_ label: String) -> some View {
    menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).focusable(false).accessibilityLabel(label)
  }
}

extension AppModel {
  /// Notes with a link to the task, newest first.
  func notesMentioning(_ task: TaskItem) async -> [String] {
    var found: [String] = []
    for note in library.recentNotes where !note.isLinked {
      // Only a note that has the task's name can have been given a link to it, so the others stay unread.
      if note.content == nil {
        guard let storage, note.text.localizedStandardContains(task.title) else { continue }
        do { try await storage.load(note.id) } catch {
          Logger(subsystem: "local.upnote2.native", category: "app").error("Looking for a task in a note failed: \(String(describing: error), privacy: .private)")
          continue
        }
        if Task.isCancelled { return [] }
      }
      if library.note(note.id)?.content?.mentions(task: task.id) == true { found.append(note.id) }
    }
    return found
  }
}
extension Node {
  fileprivate func mentions(task id: String) -> Bool {
    var isFound = false
    descendants { node, _, _, _ in
      if node.type.name == "taskReference", node.attrs["taskId"]?.string == id { isFound = true }
      return !isFound
    }
    return isFound
  }
}
