import StashModel
import SwiftUI

/// What the menu bar icon shows.
struct MenuBarView: View {
  enum Page { case today, notes }
  let app: AppModel
  @State var page = Page.today
  @Environment(\.accessibilityReduceMotion) private var reducesMotion

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(page == .today ? "Today" : "Notes").font(.interface(size: 22, weight: .heavy)).tracking(-0.4).accessibilityAddTraits(.isHeader)
        if page == .today { Text(Day.format(app.today, "EEEE d MMMM")).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk) }
        Spacer()
      }
      .overlay(alignment: .trailing) {
        IconButton(title: "Open Stash", symbol: "app-window") {
          if page == .today { app.taskList = .today }
          app.show(page == .today ? .tasks : .notes)
          app.showMain()
        }
      }
      .padding(.leading, 18).padding(.trailing, 10).padding(.top, 14).padding(.bottom, 10)
      Group {
        switch page {
        case .today: AddTaskField(app, "Add something for today", .init(isToday: true), isRaised: true)
        case .notes: NoteField(app: app)
        }
      }
      .padding(.horizontal, 14).zIndex(1)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          switch page {
          case .today: TodayRows(app: app)
          case .notes: NoteRows(app: app)
          }
        }
        .padding(.horizontal, DropdownList.inset).padding(.bottom, DropdownList.inset)
      }
      .scrollIndicators(.never)
      .id(page)
      .tabReveal(on: page)
      Divider().overlay(Color.line)
      HStack {
        Tabs("Show", selection: $page, [.today: "Today", .notes: "Notes"], isRaised: true)
        Spacer()
        IconButton(title: "Settings", symbol: "settings-2") {
          app.showMain()
          app.showSettings()
        }
      }
      .padding(.leading, 14).padding(.trailing, 10).frame(height: 54)
    }
    .overlay(alignment: .bottom) { Messages(app: app, place: .menuBar).padding(.horizontal, 12).padding(.bottom, 64) }
    .messageMotion(app, isOff: !app.preferences.hasMotion || reducesMotion)
    .environment(\.showsCounts, app.preferences.showsCounts)
    .environment(\.calendarFirstWeekday, app.calendar.options.firstWeekday)
    .font(.interface(size: NSFont.systemFontSize))
    .environment(app.reminders)
    .foregroundStyle(Color.ink)
    .tint(.accent)
    .background(Color.raised)
    .clipShape(.rect(cornerRadius: 14))
    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.raisedLine).allowsHitTesting(false) }
  }
}

private struct Heading: View {
  let title: String
  var count: String?
  var isLate = false
  @Environment(\.showsCounts) private var showsCounts
  var body: some View {
    HStack(spacing: 6) {
      Text(title).foregroundStyle(isLate ? Color.late : .ink)
      if showsCounts, let count { Text(count).foregroundStyle(Color.secondaryInk).monospacedDigit() }
    }
    .font(.interface(size: 13, weight: .semibold))
    .padding(.horizontal, DropdownList.rowInset).padding(.top, 16).padding(.bottom, 4)
    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
  }
}

private struct TodayRows: View {
  let app: AppModel
  var body: some View {
    let sections = app.library.sections(.today, today: app.calendar.today, dates: app.taskDates).filter { $0.title != "Done" }
    let habits = app.library.habits(on: app.today)
    if sections.isEmpty, habits.isEmpty { EmptyMessage(title: "Nothing planned", message: "Enjoy it.") }
    ForEach(sections, id: \.title) { section in
      let isLate = section.title == "Overdue"
      Heading(title: section.title, count: "\(section.tasks.count)", isLate: isLate)
      ForEach(section.tasks) { task in
        HStack(spacing: 0) {
          Button { app.toggle(task) } label: { TaskCheck(task: task, hitHeight: DropdownList.rowHeight) }
            .buttonStyle(.stashPlain).focusable(false).accessibilityLabel("Complete \(task.title)")
          row(task.title, { app.reveal(task) }) {
            if let project = app.library.project(task.projectID) {
              Circle().fill(project.tint.waves[0]).frame(width: 8, height: 8).help(project.name).accessibilityLabel(project.name)
            }
            if let when = isLate ? app.calendar.clock.due(of: task)?.name(today: app.calendar.today) : app.calendar.clock.schedule(of: task).time?.text {
              Text(when).font(.interface(size: 13)).foregroundStyle(isLate ? Color.late : .secondaryInk).monospacedDigit().fixedSize()
            }
          }
        }
      }
    }
    if !habits.isEmpty {
      Heading(title: "Habits", count: "\(habits.count { app.library.checkIns[$0.id]?[app.today]?.isDone == true }) of \(habits.count)")
      ForEach(habits) { habit in
        HStack(spacing: 0) {
          HabitDay(app: app, habit: habit, day: app.today, isSmall: true, hitHeight: DropdownList.rowHeight).frame(width: 36)
          row(habit.name, { app.openHabit(habit.id) }) {}
        }
      }
    }
  }
  private func row(_ title: String, _ action: @escaping () -> Void, @ViewBuilder _ details: () -> some View) -> some View {
    Button(action: action) {
      MenuRowLabel {
        Text(title).font(DropdownList.rowFont).lineLimit(1)
        Spacer(minLength: 4)
        details()
      }
    }
    .buttonStyle(.menuRow()).focusable(false)
  }
}

private struct NoteRows: View {
  let app: AppModel
  var body: some View {
    let recent = app.library.recentNotes
    let kept = Array(recent.filter { $0.isPinned || $0.isQuickAccess }.prefix(6)), keptIDs = Set(kept.map(\.id))
    let others = Array(recent.lazy.filter { !keptIDs.contains($0.id) }.prefix(12))
    if recent.isEmpty { EmptyMessage(title: "No notes yet", message: "Write your first one above.") }
    section("Pinned and Quick Access", kept)
    section("Recent", others)
  }
  @ViewBuilder private func section(_ title: String, _ notes: [Note]) -> some View {
    if !notes.isEmpty { Heading(title: title) }
    ForEach(notes) { note in
      Button { app.open(note.id) } label: {
        MenuRowLabel {
          Thumbnail(tint: app.tint(of: note), seed: note.id, size: 24)
          Text(note.displayTitle).font(DropdownList.rowFont).lineLimit(1)
          Spacer(minLength: 4)
          Text(note.updated.ago()).font(InterfaceType.supporting).foregroundStyle(Color.secondaryInk).monospacedDigit().fixedSize()
        }
      }
      .buttonStyle(.menuRow()).focusable(false)
    }
  }
}

/// Keeps a thought as a note without opening it.
private struct NoteField: View {
  let app: AppModel
  @State private var text = ""
  @State private var focus: FieldFocus = .none
  var body: some View {
    InputField(text: $text, placeholder: "Write a quick note", size: 16, onFocus: { focus = $0 }) { key, _ in
      switch key {
      case .submit:
        app.keepNote(titled: text)
        text = ""
      case .escape where !text.isEmpty: text = ""
      default: return false
      }
      return true
    }
    .padding(.horizontal, 14).padding(.vertical, 12)
    .background { ComposerFrame(focus: focus, isOpen: focus != .none, isRaised: true) }
  }
}
