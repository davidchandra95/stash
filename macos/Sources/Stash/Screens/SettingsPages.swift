import StashEditor
import StashModel
import SwiftUI

/// One setting in the list of its page, or among the results of a search.
struct Setting: View, Identifiable {
  let title: String
  let details: String
  private let control: AnyView
  var id: String { title }
  init(_ title: String, _ details: String = "", @ViewBuilder _ control: () -> some View) {
    (self.title, self.details, self.control) = (title, details, AnyView(control()))
  }
  var body: some View { SettingRow(title: title, details: details) { control } }
}

/// Only what works in this app is here. What the current app has beyond that stays in the library untouched.
@MainActor
struct SettingsList {
  let app: AppModel
  private var preferences: Preferences { app.preferences }

  func settings(_ page: SettingsPage) -> [Setting] {
    switch page {
    case .appearance: appearance
    case .writing: writing
    case .defaults: defaults
    case .notifications: notifications
    case .calendar: calendarSettings
    case .sync:
      [Setting("Sync", "Your own server, and syncing automatically") {
        Button("Open") { app.showSettings(.sync) }.buttonStyle(BlockButtonStyle(isRaised: true))
      }]
    case .shortcuts: shortcuts
    }
  }
  private func bind<Value>(_ key: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
    Binding(get: { app.preferences[keyPath: key] }, set: { app.preferences[keyPath: key] = $0 })
  }
  private func toggle(_ title: String, _ key: WritableKeyPath<Preferences, Bool>, _ details: String = "") -> Setting {
    Setting(title, details) { Toggle(title, isOn: bind(key)).toggleStyle(SwitchStyle()) }
  }
  private func tabs<Value: Hashable>(
    _ title: String, _ key: WritableKeyPath<Preferences, Value>, _ choices: KeyValuePairs<Value, String>, _ details: String = ""
  ) -> Setting {
    Setting(title, details) { Tabs(title, selection: bind(key), choices, isRaised: true) }
  }
  private func menu(_ title: String, _ items: [MenuChoice], _ details: String = "") -> Setting {
    Setting(title, details) {
      let current = items.first(where: \.selected)?.title ?? "None"
      Dropdown(width: 248) { items } label: { MenuPill(title: current, isRaised: true) }
        .fixedSize().accessibilityLabel("\(title), \(current)")
    }
  }

  private func timeChoices(
    _ key: WritableKeyPath<Preferences, Int?>, _ values: [(Int?, String)], icon: String
  ) -> [MenuChoice] {
    values.map { value, title in
      MenuChoice(title, icon, selected: preferences[keyPath: key] == value) { bind(key).wrappedValue = value }
    }
  }

  private var appearance: [Setting] {
    [
      tabs("Theme", \.mode, [.system: "Auto", .light: "Light", .dark: "Dark", .paper: "Paper"],
        "Auto follows light or dark mode. Paper has its own font and accent."),
      Setting("Accent color", "Links, the current time and text selection") { AccentPicker(accent: bind(\.activeAccent)) },
      tabs("List spacing", \.isCompact, [true: "Compact", false: "Roomy"], "Rows of tasks and notes"),
      tabs("Open Stash on", \.startsWithLastNote, [false: "Home", true: "Last note"]),
      toggle("Show counts", \.showsCounts, "Beside headings and task lists"),
      toggle("Motion", \.hasMotion, "Animate tabs, pages and popovers. Follows Reduce Motion on your Mac."),
      toggle("Menu bar icon", \.showsMenuBarIcon, "Today’s tasks, habits and quick notes from the menu bar. Stash stays there when you close its window."),
    ]
  }
  private var writing: [Setting] {
    [
      tabs("Note font", \.activeNoteFont, [.sans: "Sans", .serif: "Serif", .mono: "Mono"]),
      tabs("Text size", \.textSize, [.small: "Small", .medium: "Medium", .large: "Large"]),
      tabs("Writing width", \.writingWidth, [.narrow: "Narrow", .normal: "Normal", .wide: "Wide"]),
      tabs("Line spacing", \.lineSpacing, [.tight: "Tight", .normal: "Normal", .airy: "Airy"]),
      toggle("Markdown shortcuts", \.usesMarkdownShortcuts, "Type # or - and a space"),
      toggle("Check spelling", \.checksSpelling),
      toggle("Always show the toolbar", \.alwaysShowsToolbar, "Otherwise it fades while you type"),
      toggle("Typewriter scrolling", \.isTypewriter, "Keep the line you’re writing in the middle"),
    ]
  }
  private var defaults: [Setting] {
    let lengths = Set([30, 60, 90] + [preferences.newTasks.length].compactMap(\.self)).sorted()
    let durations: [(Int?, String)] = [(nil, "None")] + lengths.map {
      ($0, $0 % 60 == 0 ? "\($0 / 60) hr" : $0 == 90 ? "1.5 hr" : "\($0) min")
    }
    return [
      Setting("Default notebook", "For new notes, unless you’re in another one") {
        let current = app.library.notebook(preferences.noteNotebookID)?.name ?? "None"
        NotebookDropdown {
          NotebookOptions(app.library, current: preferences.noteNotebookID) { app.preferences.noteNotebookID = $0 }
        } label: { MenuPill(title: current, isRaised: true) }
        .fixedSize().accessibilityLabel("Default notebook, \(current)")
      },
      menu("Default note status", MenuChoice.statuses(preferences.noteStatus, none: "None") { app.preferences.noteStatus = $0 }),
      menu("Default task length", timeChoices(\.newTasks.length, durations, icon: "clock"), "For new tasks with a time but no end"),
      menu("Default priority", MenuChoice.priorities(preferences.newTasks.priority) { app.preferences.newTasks.priority = $0 }, "For new tasks"),
    ]
  }
  private var notifications: [Setting] {
    func choices(_ isTimed: Bool, _ current: Int?) -> [(value: Int?, title: String)] {
      [(nil, "None")] + Reminders.choices(isTimed: isTimed, with: current.map { [$0] } ?? []).map { ($0, Reminders.label($0, isTimed: isTimed)) }
    }
    let center = app.reminders
    let status: (text: String, details: String) =
      switch center.status {
      case .allowed: ("On", "Tasks remind you, also while Stash is closed. Each one can be snoozed.")
      case .notAsked: ("Off", "Turn on notifications to be reminded, also while Stash is closed.")
      case .blocked: ("Blocked", "Notifications from Stash are blocked in System Settings.")
      case .unavailable: ("Not available", "This version of Stash can’t send notifications.")
      }
    return [
      Setting("Reminders on this Mac", center.problem ?? status.details) {
        HStack(spacing: 12) {
          if center.status != .notAsked { Text(status.text).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk).fixedSize() }
          PermissionButton(center: center)
        }
      },
      menu("Reminder for timed tasks", timeChoices(\.reminders.timed, choices(true, preferences.reminders.timed), icon: "bell"), "Unless a task has its own"),
      menu("Reminder for all-day tasks", timeChoices(\.reminders.allDay, choices(false, preferences.reminders.allDay), icon: "bell"), "Unless a task has its own"),
    ]
  }
  private var calendarSettings: [Setting] {
    [
      Setting("Week starts on") { WeekStartTabs(options: bind(\.calendar)) },
      Setting("Hour height") { HourHeightTabs(options: bind(\.calendar)) },
      Setting("Visible hours") { CalendarHoursPicker(hours: bind(\.calendar.hours)) },
      Setting("Display time zone", "Tasks use this clock. Reminders keep their original time.") { CalendarZonePicker(zone: bind(\.calendar.displayZone)) },
      toggle("Show completed tasks", \.calendar.showsDone),
      toggle("Calendar beside task lists", \.calendar.split.isOpen),
    ]
  }
  private var shortcuts: [Setting] {
    let commands = MacCommand.allCases.map { command in
      Setting(command.definition.name) { ShortcutSetting(app: app, command: command) }
    }
    let fixed: KeyValuePairs = [
      "Go to an area, from left to right": "⌘1 to ⌘6", "Edit the task under the pointer": "⌘E",
      "Day, Week, Month, Year and Agenda": "D, W, M, Y, A or 1 to 5",
      "Previous or next calendar range": "←, →",
      "Today in Calendar": "T", "New task in Calendar": "N",
      "Import PDF": "⌘O", "Find and replace": "⌥⌘F", "Next and previous match": "⌘G, ⇧⌘G",
      "Link to a note": "[[", "Open a note in a new tab": "⌘-click",
      "Open a note beside the open one": "⌥-click", "Undo, redo": "⌘Z, ⇧⌘Z", "Close or cancel": "Esc",
    ]
    return commands + fixed.map { title, keys in
      Setting(title) {
        Text(keys).font(.interface(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
          .padding(.horizontal, 8).frame(height: 24).background(Color.raisedFill, in: .rect(cornerRadius: 6))
      }
    }
  }
}

private struct AccentPicker: View {
  @Binding var accent: Preferences.Accent
  var body: some View {
    HStack(spacing: 0) {
      ForEach(Preferences.Accent.allCases, id: \.self) { accent in
        let isOn = self.accent == accent
        Button { self.accent = accent } label: {
          Circle().fill(Color(nsColor: accent.color)).frame(width: 26, height: 26)
            .padding(2.5)
            .overlay(Circle().strokeBorder(isOn ? Color.selectionOutline : .clear, lineWidth: 1).padding(-0.5))
            .padding(.horizontal, 3).contentShape(.rect)
        }
        .buttonStyle(.stashPlain).focusable(false)
        .help(accent.rawValue.capitalized)
        .accessibilityLabel(accent.rawValue.capitalized)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }
  }
}
