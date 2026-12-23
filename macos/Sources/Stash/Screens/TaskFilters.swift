import StashModel
import SwiftUI

/// What can be done with a filter, on its page and with a right-click.
struct FilterItems: View {
  let app: AppModel
  let filter: TaskFilter
  var body: some View {
    Button("Edit…", icon: "pencil") { app.editFilter(filter.id) }
    Button("Duplicate", icon: "copy") { app.duplicateFilter(filter.id) }.disabled(app.preferences.filters.count >= TaskFilter.limit)
    Divider()
    Button(role: .destructive) { app.deleteFilter(filter.id) } label: { MenuLabel(title: "Delete", icon: "trash") }
  }
}
struct FilterButtons: View {
  let app: AppModel
  let filter: TaskFilter
  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        Button("Edit filter") { app.editFilter(filter.id) }.buttonStyle(BlockButtonStyle())
        Button("Delete filter") { app.deleteFilter(filter.id) }.buttonStyle(BlockButtonStyle())
      }
      .fixedSize()
      HStack(spacing: 0) {
        IconButton(title: "Edit filter", symbol: "pencil") { app.editFilter(filter.id) }
        IconButton(title: "Delete filter", symbol: "trash") { app.deleteFilter(filter.id) }
      }
    }
    .focusable(false)
  }
}

extension Composer.Defaults {
  /// So that a task added on a filter's page usually lands on it.
  @MainActor init(_ filter: TaskFilter, _ app: AppModel) {
    self.init()
    if filter.projects.count == 1 { projectID = app.library.project(filter.projects[0])?.id }
    tags = Array(filter.tags.prefix(1))
    if !filter.priorities.contains(.none), let highest = filter.priorities.max(by: { $0.rawValue < $1.rawValue }) { priority = highest }
    if !filter.dates.isEmpty, !filter.dates.contains(.none) {
      isToday = filter.dates.contains(.today) || filter.dates.contains(.next7)
      if !isToday, filter.dates.contains(.tomorrow), let tomorrow = app.today.adding(days: 1) { schedule = (tomorrow, nil) }
    }
  }
}

/// Makes or changes a filter.
struct FilterForm: View {
  let app: AppModel
  @State private var filter: TaskFilter
  private let isNew: Bool

  init(app: AppModel, filter: TaskFilter) {
    self.app = app
    _filter = State(initialValue: filter)
    isNew = app.filter(filter.id) == nil
  }
  private var canSave: Bool { !filter.name.allSatisfy(\.isWhitespace) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(isNew ? "New filter" : "Edit filter").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondaryInk)
      InputField(text: $filter.name, placeholder: "Name, like “Work this week”", size: 24, weight: .bold, takesFocus: true) { key, _ in
        switch key {
        case .submit: save()
        case .escape: app.dismissOverlay()
        default: return false
        }
        return true
      }
      .onChange(of: filter.name) { if filter.name.count > TaskFilter.maxName { filter.name = String(filter.name.prefix(TaskFilter.maxName)) } }
      .padding(.top, 6).padding(.bottom, 14)
      Divider().overlay(Color.line)
      // With many projects or tags the choices scroll, and the buttons stay in sight.
      ViewThatFits(in: .vertical) {
        choices
        StashScrollView { choices }
      }
      HStack(spacing: 8) {
        let count = app.library.tasks.count { filter.matches($0, today: app.today) }
        Text(count == 1 ? "1 task matches now" : "\(count) tasks match now").font(.system(size: 14)).foregroundStyle(Color.secondaryInk).monospacedDigit()
        Spacer()
        Button("Cancel") { app.dismissOverlay() }.buttonStyle(BlockButtonStyle(isRaised: true)).keyboardShortcut(.cancelAction)
        Button(isNew ? "Save filter" : "Save", action: save).buttonStyle(BlockButtonStyle(isPrimary: true))
          .disabled(!canSave).opacity(canSave ? 1 : 0.4)
      }
      .padding(.top, 18)
    }
    .padding(22)
    .frame(maxWidth: 560)
    .floating(radius: 16)
    .onExitCommand { app.dismissOverlay() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(isNew ? "New filter" : "Edit filter")
  }

  private var choices: some View {
    VStack(alignment: .leading, spacing: 12) {
      row("Priority", Priority.allCases.reversed().map { ($0, $0.label) }, \.priorities)
      row("Due", TaskFilter.Due.allCases.map { ($0, $0.label) }, \.dates)
      line("Show") {
        Tabs("Show", selection: $filter.status, [.open: "Open", .done: "Completed", .all: "All"], isRaised: true)
      }
      // The rows that can get long come last.
      row("Project", projects, \.projects)
      // Tags and projects that are gone stay in sight while they are chosen, so they can be taken out.
      let tags = Set(app.library.tasks.flatMap(\.tags) + filter.tags).sorted()
      if !tags.isEmpty { row("Tag", tags.map { ($0, "#" + $0) }, \.tags) }
    }
    .padding(.top, 16)
  }
  private var projects: [(String, String)] {
    let all = app.library.projects
    return [(TaskFilter.inbox, "Inbox")] + all.map { ($0.id, $0.name) }
      + filter.projects.filter { id in id != TaskFilter.inbox && !all.contains { $0.id == id } }.map { ($0, "Deleted project") }
  }
  /// Any number of them can be on.
  private func row<Value: Hashable>(_ title: String, _ options: [(Value, String)], _ chosen: WritableKeyPath<TaskFilter, [Value]>) -> some View {
    line(title) {
      Flow(spacing: 6) {
        ForEach(options, id: \.0) { value, label in
          let isOn = filter[keyPath: chosen].contains(value)
          Button(label) {
            if isOn { filter[keyPath: chosen].removeAll { $0 == value } } else { filter[keyPath: chosen].append(value) }
          }
          .buttonStyle(PillStyle(isOn: isOn, isRaised: true)).focusable(false).lineLimit(1)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(title)
    }
  }
  private func line(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Text(title).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 84, height: 32, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
  }
  private func save() {
    guard canSave else { return }
    filter.name = String(filter.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TaskFilter.maxName))
    app.save(filter)
  }
}
