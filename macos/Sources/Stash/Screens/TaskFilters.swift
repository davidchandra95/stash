import StashModel
import SwiftUI

/// What can be done with a filter, on its page and with a right-click.
struct FilterItems: View {
  let app: AppModel
  let filter: TaskFilter
  var body: some View {
    Button("Edit…", icon: "pencil") { app.editFilter(filter.id, from: .filterTab(filter.id)) }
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
        Button("Edit filter") { app.editFilter(filter.id) }.buttonStyle(BlockButtonStyle()).creationAnchor(.editFilter)
        Button("Delete filter") { app.deleteFilter(filter.id) }.buttonStyle(BlockButtonStyle())
      }
      .fixedSize()
      HStack(spacing: 0) {
        IconButton(title: "Edit filter", symbol: "pencil") { app.editFilter(filter.id) }.creationAnchor(.editFilter)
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
      if !isToday, filter.dates.contains(.tomorrow), let tomorrow = app.calendar.today.adding(days: 1) { schedule = (tomorrow, nil) }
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
    let dates = app.taskDates
    let count = app.library.tasks.count { filter.matches($0, today: app.calendar.today, taskDates: dates) }
    let tags = Set(app.library.tasks.flatMap(\.tags) + filter.tags).sorted()
    CreationForm(app: app, title: "filter", placeholder: "Name, like “Work this week”", name: $filter.name,
                 summary: count == 1 ? "1 match" : "\(count) matches", submitTitle: "Save filter", editing: !isNew, save: save) { _ in
      row("Project", projects, \.projects) { $0 == TaskFilter.inbox ? "inbox" : "target" }
      row("Priority", Priority.allCases.reversed().map { ($0, $0.label) }, \.priorities,
          tint: { $0 == .none ? .ink : $0.color }) { $0 == .none ? "flag" : "flag.fill" }
      row("Due", TaskFilter.Due.allCases.map { ($0, $0.label) }, \.dates, any: "Any time") { _ in "calendar-days" }
      row("Tag", tags.map { ($0, "#" + $0) }, \.tags) { _ in "hash" }
      CreationRow(title: "Show") {
        Dropdown(width: 222) {
          TaskFilter.Status.allCases.map { status in
            MenuChoice(status.title, status.icon, selected: filter.status == status) { filter.status = status }
          }
        } label: { CreationValue(filter.status.title) }
        .accessibilityLabel("Show, \(filter.status.title)")
      }
    }
    .onChange(of: filter.name) {
      if filter.name.count > TaskFilter.maxName { filter.name = String(filter.name.prefix(TaskFilter.maxName)) }
    }
  }

  // Keep missing projects and tags visible until the user removes them.
  private var projects: [(String, String)] {
    let all = app.library.projects
    return [(TaskFilter.inbox, "Inbox")] + all.map { ($0.id, $0.name) }
      + filter.projects.filter { id in id != TaskFilter.inbox && !all.contains { $0.id == id } }.map { ($0, "Deleted project") }
  }
  private func row<Value: Hashable>(_ title: String, _ options: [(Value, String)], _ chosen: WritableKeyPath<TaskFilter, [Value]>,
                                    any: String = "Any", tint: @escaping (Value) -> Color = { _ in .ink },
                                    icon: @escaping (Value) -> String) -> some View {
    let selection = Set(filter[keyPath: chosen])
    let labels = options.filter { selection.contains($0.0) }.map(\.1)
    let summary = labels.isEmpty ? any : labels.joined(separator: ", ")
    let count = "\(labels.count) selected"
    return CreationRow(title: title) {
      Dropdown(width: 254, allowsMultiple: true) {
        [MenuChoice(any, "minus", selected: selection.isEmpty) { filter[keyPath: chosen] = [] }, .divider] +
        options.map { value, label in
          MenuChoice(label, icon(value), tint: tint(value), selected: selection.contains(value)) {
            if filter[keyPath: chosen].contains(value) { filter[keyPath: chosen].removeAll { $0 == value } }
            else { filter[keyPath: chosen].append(value) }
          }
        }
      } label: {
        if labels.count > 1 {
          ViewThatFits(in: .horizontal) {
            CreationValue(summary)
            CreationValue(count).help(summary)
          }
        } else { CreationValue(summary) }
      }
      .disabled(options.isEmpty).opacity(options.isEmpty ? 0.55 : 1)
      .accessibilityLabel("\(title), \(summary)")
    }
  }
  private func save() {
    guard canSave else { return }
    filter.name = String(filter.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TaskFilter.maxName))
    app.save(filter)
  }
}

private extension TaskFilter.Status {
  var title: String {
    switch self { case .open: "Open"; case .done: "Completed"; case .all: "All" }
  }
  var icon: String {
    switch self { case .open: "circle"; case .done: "circle-check"; case .all: "list-checks" }
  }
}
