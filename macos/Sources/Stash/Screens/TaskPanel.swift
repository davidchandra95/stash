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
  @State private var mentions: [String]?
  @State private var mentionsFailed = false

  private enum Choice { case date, repeats, reminders, tags }

  private func bind<Value>(_ key: WritableKeyPath<TaskItem, Value>) -> Binding<Value> {
    Binding(get: { (app.library.task(task.id) ?? task)[keyPath: key] }) { value in
      app.library.updateTask(task.id) { $0[keyPath: key] = value }
    }
  }
  var body: some View {
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Button {
            if task.isCancelled { app.move(task, to: .toDo) } else { app.toggle(task) }
          } label: {
            Label(task.isOpen ? "Mark done" : "Reopen", icon: task.isOpen ? "check" : "undo-2")
          }
          .buttonStyle(BlockButtonStyle())
          Spacer(minLength: 0)
          IconButton(title: "Copy task link", symbol: "link") { app.copyTaskLink(task.id) }
          IconButton(title: "Delete task", symbol: "trash") { app.deleteTask(task.id) }
          IconButton(title: "Close task details", symbol: "x") { app.selectedTaskID = nil }
        }
        TextField("Title", text: bind(\.title), axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 22, weight: .bold)).tracking(-0.4)
          .padding(.top, 16)
        TaskDescription(text: bind(\.details))
          .overlay(alignment: .topLeading) {
            if task.details.isEmpty {
              Text("Add a description").font(.system(size: 15)).foregroundStyle(Color.secondaryInk)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
          }
          .padding(.top, 4).padding(.bottom, 18)
        properties
        steps.padding(.top, 26)
        mentionList.padding(.top, 28)
      }
      .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 28)
    }
    .task(id: app.library.notes) {
      do {
        let ids = try await app.notesMentioning(task)
        try Task.checkCancellation()
        mentions = ids
        mentionsFailed = false
      } catch {
        if !Task.isCancelled { mentionsFailed = true }
      }
    }
    .onExitCommand { app.selectedTaskID = nil }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Task details")
  }

  // MARK: Properties

  @ViewBuilder private var properties: some View {
    let project = app.library.project(task.projectID)
    let clock = app.calendar.clock, today = app.calendar.today
    let schedule = clock.schedule(of: task)
    let late = task.isOpen && (clock.due(of: task) ?? today) < today
    Dropdown(width: 248) { MenuChoice.projects(app.library, task.projectID) { app.setProject($0, of: task.id) } } label: {
      PropertyLine(title: "Project", symbol: "target", value: project?.name ?? "Inbox") {
        if let project { RoundedRectangle(cornerRadius: 3).fill(project.tint.waves[0]).frame(width: 10, height: 10) } else { Icon("inbox", size: 16) }
      }
    }
    .accessibilityLabel("Project, \(project?.name ?? "Inbox")")
    line(task.work?.linked == false ? "Deadline" : "Date", "calendar-days", schedule.label(today), color: late ? .late : .ink, .date) {
      SchedulePicker(schedule, today: today, choose: setSchedule)
    }
    .help(schedule.time == nil ? "Change date" : "Change date and time in \(clock.zone.identifier)")
    if let work = task.work, !work.linked || schedule.time == nil {
      let span = clock.span(work)
      Dropdown(width: 210) {
        let show = MenuChoice("Show on calendar", "calendar-days") {
          if app.showsCalendarSplit {
            app.selectedTaskID = nil
            app.splitCalendar.openDay(span.first)
          } else {
            app.show(.calendar)
            app.calendar.openDay(span.first)
          }
        }
        let remove = MenuChoice("Remove work time", "x") {
          var after = task
          after.unschedule(in: clock)
          app.reschedule(task, after)
        }
        return task.isCancelled ? [remove] : [show, remove]
      } label: {
        PropertyLine(title: "Work", symbol: "clock", value: span.label(today)) { EmptyView() }
      }
      .accessibilityLabel("Work, \(span.label(today))")
      .help(span.label(today) + (span.from == nil ? "" : " · \(clock.zone.identifier)"))
    }
    line("Repeat", "repeat", task.repeats?.label, .repeats) { SchedulePicker(schedule, page: .repeats, today: today, choose: setSchedule) }
    let minutes = task.moment == nil ? [] : task.reminderMinutes(app.preferences.reminders)
    let paused = task.isCancelled && !minutes.isEmpty
    let reminder = minutes.isEmpty ? nil : Reminders.summary(minutes, isTimed: task.isTimed)
    line("Reminder", "bell", paused ? "Paused" : reminder, .reminders) {
      // Reminders count back from a date, so without one that comes first.
      if task.moment == nil {
        SchedulePicker(schedule, today: today, choose: setSchedule)
      } else {
        ReminderPicker(task: task) { reminders in app.library.updateTask(task.id) { $0.reminders = reminders } }
      }
    }
    .help(paused ? "Reminders resume when you reopen this task." : task.moment == nil ? "Needs a date first" : "")
    Dropdown { MenuChoice.priorities(task.priority) { app.setPriority($0, of: task.id) } } label: {
      PropertyLine(title: "Priority", symbol: "flag", value: task.priority == .none ? nil : task.priority.label, color: task.priority.color) {
        if task.priority != .none { Icon("flag.fill", size: 16) }
      }
    }
    .accessibilityLabel("Priority, \(task.priority.label)")
    TaskStatusRow(app: app, task: task)
    line("Tags", "hash", task.tags.isEmpty ? nil : task.tags.map { "#\($0)" }.joined(separator: " "), .tags) {
      TagPicker(library: app.library, tags: task.tags) { app.setTag($0, $1, of: task.id) }
    }
  }
  private func setSchedule(_ schedule: Schedule) {
    app.setSchedule(schedule, of: task)
  }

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
      if mentionsFailed {
        Text("Couldn’t load mentions.").foregroundStyle(Color.secondaryInk)
      } else if let mentions {
        if mentions.isEmpty {
          Text("No notes yet.").font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
        }
        ForEach(mentions.compactMap(app.library.note)) { note in
          Button { app.open(note.id) } label: {
            HStack(spacing: 10) {
              Thumbnail(tint: app.tint(of: note), seed: note.id, size: 24)
              Text(note.displayTitle).font(.system(size: 15, weight: .medium)).lineLimit(1)
              Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 42)
          }
          .buttonStyle(RowButtonStyle()).help(note.displayTitle)
          .padding(.horizontal, -10)
        }
      }
    }
  }
}

extension TaskStage {
  var next: TaskStage? {
    switch self {
    case .cancelled: .toDo
    case .toDo: .doing
    case .doing: .done
    case .done: nil
    }
  }
}

private struct PropertyLabel: View {
  let title: String
  let symbol: String

  var body: some View {
    HStack(spacing: 0) {
      Icon(symbol).frame(width: 30, alignment: .leading)
      Text(title).font(.system(size: 15)).frame(width: 88, alignment: .leading)
    }
    .foregroundStyle(Color.secondaryInk)
  }
}

private struct TaskStatusRow: View {
  let app: AppModel
  let task: TaskItem

  private var title: String { task.stage.label }
  private var color: Color {
    switch task.stage {
    case .toDo, .cancelled: Color(nsColor: .adaptive(0x636870, 0x52565f))
    case .doing: Color(hex: 0x0877dc)
    case .done: Self.green
    }
  }
  private static let green = Color(hex: 0x158347)

  var body: some View {
    HStack(spacing: 0) {
      Dropdown { MenuChoice.stages(task.stage) { app.move(task, to: $0) } } label: {
        HStack(spacing: 0) {
          PropertyLabel(title: "Status", symbol: "target")
          Hoverable { hovered in
            Text(title.uppercased()).font(.system(size: 12, weight: .semibold))
              .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 26)
              .background(hovered ? color.opacity(0.86) : color)
              .clipShape(.rect(topLeadingRadius: 6, bottomLeadingRadius: 6,
                               bottomTrailingRadius: task.isDone ? 6 : 0, topTrailingRadius: task.isDone ? 6 : 0))
          }
        }
        .frame(height: 44).contentShape(.rect)
      }
      .accessibilityLabel("Status, \(title)")
      if let next = task.stage.next {
        Button { app.move(task, to: next) } label: {
          Hoverable { hovered in
            Icon("chevron-right", size: 15, stroke: 3).foregroundStyle(.white)
              .frame(width: 26, height: 26)
              .background(hovered ? color.opacity(0.82) : color)
              .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.35)).frame(width: 1) }
              .clipShape(.rect(bottomTrailingRadius: 6, topTrailingRadius: 6))
              .contentShape(.rect)
          }
        }
        .buttonStyle(.plain)
        .help("Move to \(next.label)")
        .accessibilityLabel("Move to \(next.label)")
      }
      Button { app.toggle(task) } label: {
        Hoverable { hovered in
          Icon("check", size: 16, stroke: 3)
            .foregroundStyle(hovered || task.isDone ? Color.white : .secondaryInk)
            .frame(width: 26, height: 26)
            .background(hovered || task.isDone ? Self.green : Color.fill, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
      }
      .buttonStyle(.plain).padding(.leading, 5)
      .help(task.isDone ? "Reopen task" : "Mark done")
      .accessibilityLabel(task.isDone ? "Reopen task" : "Mark done")
      Spacer(minLength: 0)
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
        PropertyLabel(title: title, symbol: symbol)
        HStack(spacing: 8) {
          mark
          Text(value ?? "None").monospacedDigit().lineLimit(2).multilineTextAlignment(.leading)
            .help(value ?? "None")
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
extension AppModel {
  /// Open drafts take precedence over saved links, including a link just removed.
  func notesMentioning(_ task: TaskItem) async throws -> [String] {
    let saved = Set(try await storage?.taskMentions(task.id) ?? [])
    return library.notes.filter { note in
      guard !note.isTrashed else { return false }
      if !note.isLinked, let content = openNote(note.id)?.draft?.content ?? note.content {
        return content.mentionedTasks.contains(task.id)
      }
      return saved.contains(note.id)
    }.sorted { $0.updated > $1.updated }.map(\.id)
  }
}

/// A plain text view gives Return its usual newline behavior. The panel owns scrolling.
struct TaskDescription: NSViewRepresentable {
  @Binding var text: String

  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>
    init(_ text: Binding<String>) { self.text = text }
    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      text.wrappedValue = view.string
      view.invalidateIntrinsicContentSize()
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator($text) }

  func makeNSView(context: Context) -> NSTextView {
    let view = NSTextView()
    view.isRichText = false
    view.drawsBackground = false
    view.font = .systemFont(ofSize: 15)
    view.textColor = NSColor(Color.ink)
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = 0
    view.textContainer?.widthTracksTextView = true
    view.isHorizontallyResizable = false
    view.isVerticallyResizable = true
    view.allowsUndo = true
    view.setAccessibilityLabel("Description")
    view.delegate = context.coordinator
    return view
  }

  func updateNSView(_ view: NSTextView, context: Context) {
    context.coordinator.text = $text
    if view.string != text { view.string = text }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
    guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
    let font = view.font ?? .systemFont(ofSize: 15)
    // Include a final empty line when the insertion point follows Return.
    let measured = (text + "\u{200B}" as NSString).boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
    return CGSize(width: width, height: max(24, ceil(measured.height) + 4))
  }
}
