import StashModel
import SwiftUI

struct HomeScreen: View {
  let app: AppModel
  @State private var width: CGFloat = 1120

  var body: some View {
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text("What’s on your mind?").font(.interface(size: 46, weight: .heavy)).tracking(-1.2)
          .accessibilityAddTraits(.isHeader)
          .padding(.bottom, 20)
        AskBox(app: app).zIndex(1)
        QuickAccess(app: app).padding(.top, 14)
        Group {
          if width >= 900 {
            HStack(alignment: .top, spacing: 48) {
              recent
              today.frame(width: (width - 48) / 2.65)
            }
          } else {
            VStack(alignment: .leading, spacing: 40) {
              today
              recent
            }
          }
        }
        .padding(.top, 44)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
      .padding(.horizontal, Spacing.pageInset)
      .padding(.top, 48)
      .padding(.bottom, 60)
      .frame(maxWidth: 1184)
      .frame(maxWidth: .infinity)
    }
  }

  private var recent: some View {
    let notes = Array(app.library.recentNotes.prefix(4))
    return VStack(alignment: .leading, spacing: 0) {
      HStack {
        SectionHeading(title: "Pick up where you left off")
        Spacer()
        Button("All notes") { app.show(.notes) }.buttonStyle(PillStyle()).focusable(false)
      }
      .padding(.bottom, 14)
      if let first = notes.first {
        LeadCover(app: app, note: first).padding(.bottom, 10)
        ForEach(notes.dropFirst()) { NoteRow(app: app, note: $0, isPlain: true) }
      } else {
        EmptyMessage(title: "No notes yet", message: "Write your first one above.")
      }
    }
  }
  private var today: some View {
    let sections = app.library.sections(.today, today: app.calendar.today, dates: app.taskDates)
    let overdue = sections.first { $0.title == "Overdue" }?.tasks.count ?? 0
    let tasks = sections.filter { $0.title != "Overdue" }.flatMap(\.tasks)
    return VStack(alignment: .leading, spacing: 0) {
      HStack {
        SectionHeading(title: Day.format(app.today, "EEEE d MMMM"))
        Spacer()
        if overdue > 0 {
          Button {
            app.taskList = .today
            app.show(.tasks)
          } label: {
            Text("\(overdue) overdue").foregroundStyle(Color.late)
          }
          .buttonStyle(PillStyle())
          .focusable(false)
        }
      }
      .frame(minHeight: 32)
      .padding(.bottom, 14)
      AddTaskField(app, "Add something for today", .init(isToday: true)).zIndex(1).padding(.bottom, 6)
      ForEach(tasks) { task in
        TaskRow(app: app, task: task, isCompact: true)
        Divider().overlay(Color.line)
      }
      if tasks.isEmpty {
        Text("Nothing planned. Enjoy it.").font(.interface(size: 15)).foregroundStyle(Color.secondaryInk).padding(.vertical, 14)
      }
      TodaysHabits(app: app).padding(.top, 32)
    }
  }
}

/// One field to write a note, add a task or find something.
private struct AskBox: View {
  let app: AppModel
  @State private var text = ""
  @State private var highlighted = 0
  @State private var focus: FieldFocus = .none

  private struct Choice: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let run: () -> Void
  }
  private var choices: [Choice] {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return [] }
    var draft = TaskDraft(priority: app.preferences.newTasks.priority, length: app.preferences.newTasks.length, today: app.today)
    draft.setText(query)
    let task = Choice(id: "task", title: draft.title, detail: "Add task, \(draft.when ?? "Inbox")", symbol: "circle-check") {
      app.add(draft.task())
    }
    let note = Choice(id: "note", title: query, detail: "Write a note", symbol: "notebook-pen") {
      app.newNote(titled: query)
    }
    // Words like "tomorrow" or "p1" mean it is a task.
    let isTask = draft.words.contains { $0.kind != .tag }
    return (isTask ? [task, note] : [note, task])
      + app.library.search(query, limit: 4).notes.map { found in
        Choice(id: found.id, title: found.displayTitle, detail: "Open note", symbol: "file-text") { app.open(found.id) }
      }
  }

  var body: some View {
    let choices = choices
    HStack(spacing: 10) {
      InputField(
        text: $text, placeholder: "Write a note, add a task, or search", size: 18, onFocus: { focus = $0 }
      ) { key, _ in
        switch key {
        case .up where !choices.isEmpty: highlighted = (highlighted + choices.count - 1) % choices.count
        case .down where !choices.isEmpty: highlighted = (highlighted + 1) % choices.count
        case .submit: run(choices)
        case .escape where !text.isEmpty: text = ""
        default: return false
        }
        return true
      }
      Button { run(choices) } label: {
        Icon("arrow-right")
          .foregroundStyle(Color.paper)
          .frame(width: 46, height: 46)
          .background(Color.ink, in: .rect(cornerRadius: 13))
      }
      .buttonStyle(.stashPlain)
      .help("Continue")
      .accessibilityLabel("Continue")
    }
    .padding(.leading, 20)
    .padding(.trailing, 8)
    .frame(height: 62)
    .background(focus != .none ? Color.raised : .fill, in: .rect(cornerRadius: 18))
    .overlay(FieldOutline(focus: focus, radius: 18))
    .overlay(alignment: .top) {
      if focus != .none, !choices.isEmpty { list(choices).offset(y: 70) }
    }
    .onChange(of: text) { highlighted = 0 }
  }
  private func list(_ choices: [Choice]) -> some View {
    VStack(spacing: 0) {
      ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
        Button { run(choices, index) } label: {
          HStack(spacing: 12) {
            Icon(choice.symbol).foregroundStyle(Color.secondaryInk).frame(width: 20)
            Text(choice.title).font(InterfaceType.listTitle).lineLimit(1)
            Spacer()
            Text(choice.detail).font(InterfaceType.supporting).foregroundStyle(Color.secondaryInk).fixedSize()
          }
          .padding(.horizontal, 12)
          .frame(height: 42)
        }
        .buttonStyle(RowButtonStyle(isSelected: index == highlighted))
        .focusable(false)
      }
    }
    .padding(6)
    .floating(radius: 16)
  }
  private func run(_ choices: [Choice], _ index: Int? = nil) {
    guard !choices.isEmpty else { return }
    let choice = choices[min(index ?? highlighted, choices.count - 1)]
    text = ""
    choice.run()
  }
}

private struct QuickAccess: View {
  let app: AppModel
  var body: some View {
    let notes = app.library.notes(in: .quickAccess)
    if !notes.isEmpty {
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(notes) { note in
            Button { app.open(note.id) } label: {
              HStack(spacing: 8) {
                Thumbnail(tint: app.tint(of: note), seed: note.id, size: 22)
                Text(note.displayTitle)
              }
            }
            .buttonStyle(PillStyle(leading: 6))
            .focusable(false)
          }
        }
      }
      .scrollIndicators(.never)
      .accessibilityLabel("Quick Access")
    }
  }
}

private struct LeadCover: View {
  let app: AppModel
  let note: Note
  var body: some View {
    let tint = app.tint(of: note)
    Button { app.open(note.id) } label: {
      ZStack(alignment: .topLeading) {
        Cover(tint: tint, seed: note.id)
        VStack(alignment: .leading, spacing: 8) {
          Text(note.displayTitle).font(.interface(size: 31, weight: .heavy)).tracking(-0.6).lineLimit(2)
          Text(app.library.preview(of: note)).font(.interface(size: 15, weight: .medium)).lineLimit(2).lineSpacing(3).frame(maxWidth: 460, alignment: .leading)
        }
        .foregroundStyle(tint.coverInk)
        .multilineTextAlignment(.leading)
        .padding(22)
        Text([app.library.notebook(of: note)?.name, note.updated.ago().lowercasedStart].compactMap { $0 }.joined(separator: ", "))
          .font(.interface(size: 14, weight: .semibold))
          .foregroundStyle(.white)
          .padding(18)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
      }
      .frame(height: 252)
      .clipShape(.rect(cornerRadius: 18))
      .contentShape(.rect(cornerRadius: 18))
    }
    .buttonStyle(.stashPlain)
    .contextMenu { NoteItems(app: app, note: note) }
    .accessibilityLabel(note.displayTitle)
  }
}
extension String {
  /// "10 min ago" and "21 Dec" stay as they are; "Yesterday" becomes "yesterday".
  var lowercasedStart: String { ["Yesterday", "Just now"].contains(self) ? lowercased() : self }
}
