import StashModel
import SwiftUI

extension Date {
  /// "Today, 9:30".
  fileprivate func reminderTime(_ today: Day = .today) -> String {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
    return "\(Day(self).name(today: today)), \(Clock(hour: parts.hour!, minute: parts.minute!)!.label)"
  }
}

/// In the top bar. A dot says that something reminded since the list was last open.
struct BellButton: View {
  let app: AppModel
  @State private var isOpen = false
  var body: some View {
    let newest = app.reminders.recent.first?.date
    let isNew = newest.map { $0 > app.preferences.remindersSeen ?? .distantPast } ?? false
    IconButton(title: isNew ? "Reminders, something new" : "Reminders", symbol: "bell", isOn: isOpen) { isOpen.toggle() }
      .overlay(alignment: .topTrailing) {
        if isNew { Circle().fill(Color.late).frame(width: 8, height: 8).padding(2).background(Color.paper, in: .circle).padding(4).allowsHitTesting(false).accessibilityHidden(true) }
      }
      .onChange(of: app.overlay) { isOpen = false }
      .popover(isPresented: $isOpen, arrowEdge: .bottom) {
        ReminderList(app: app) {
          isOpen = false
          app.openReminder($0)
        }
        .onChange(of: newest, initial: true) { if isNew { app.preferences.remindersSeen = newest } }
      }
  }
}

struct ReminderList: View {
  let app: AppModel
  let open: (String) -> Void
  var body: some View {
    let center = app.reminders
    VStack(alignment: .leading, spacing: 0) {
      heading("Reminders")
      if center.recent.isEmpty, center.later.isEmpty {
        Text("Tasks with a date remind you here and with a notification.").settingsNote().padding(.horizontal, 10).padding(.bottom, 10)
      } else {
        StashScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(center.recent) { row($0.reminder, isPast: true) }
            if center.recent.isEmpty { Text("Nothing in the last 7 days.").settingsNote().padding(.horizontal, 10).padding(.bottom, 10) }
            if !center.later.isEmpty {
              heading("Later today")
              ForEach(center.later) { row($0, isPast: false) }
            }
          }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
      }
      PermissionNote(center: center).padding(10)
    }
    .foregroundStyle(Color.ink)
    .padding(7)
    .frame(width: 400)
    .background(Color.raised).dropdownPresentation()
    .task { await center.refresh() }
  }
  private func heading(_ title: String) -> some View {
    Text(title).font(.interface(size: 14, weight: .semibold)).foregroundStyle(Color.secondaryInk).padding(.horizontal, 10).padding(.vertical, 6)
      .accessibilityAddTraits(.isHeader)
  }
  private func row(_ reminder: PendingReminder, isPast: Bool) -> some View {
    let task = app.library.task(reminder.taskID), snooze = app.reminders.snoozed.first { $0.taskID == reminder.taskID }
    let isLate = isPast && task?.isOverdue(app.today) == true
    return HStack(spacing: 8) {
      Button { open(reminder.taskID) } label: {
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 1) {
            Text(reminder.title).font(InterfaceType.listTitle).lineLimit(1)
            Text(snooze.map { "Snoozed until \($0.date.reminderTime(app.today).lowercasedDay)" } ?? reminder.date.reminderTime(app.today) + (!isPast && reminder.isAhead ? " · \(reminder.message)" : ""))
              .font(.interface(size: 13)).foregroundStyle(isLate && snooze == nil ? Color.late : .secondaryInk).monospacedDigit().lineLimit(1)
          }
          Spacer(minLength: 0)
          if let project = app.library.project(task?.projectID) { Badge(title: project.name, tint: project.tint, maxWidth: 96) }
        }
        .padding(.horizontal, 10).frame(height: 50)
      }
      .buttonStyle(RowButtonStyle(radius: 9, isRaised: true)).focusable(false)
      if isPast, app.reminders.status == .allowed {
        Dropdown(width: 230) {
          var items = ReminderCenter.snoozes.map { minutes, title in
            MenuChoice("For \(title)", "clock") { Task { await app.reminders.snooze(reminder, minutes: minutes) } }
          }
          if let snooze {
            items.append(.divider)
            items.append(MenuChoice("Cancel Snooze", "bell-off") { Task { await app.reminders.cancel(snooze) } })
          }
          return items
        } label: {
          Text("Snooze").font(.interface(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 26)
            .background(Color.raisedFill, in: .capsule).contentShape(.capsule)
        }
        .fixedSize().padding(.trailing, 6).accessibilityLabel("Snooze “\(reminder.title)”")
      }
    }
  }
}
extension String {
  /// For the middle of a sentence. Weekdays and months keep their capital.
  fileprivate var lowercasedDay: String {
    ["Today", "Tomorrow", "Yesterday"].contains { hasPrefix($0) } ? prefix(1).lowercased() + dropFirst() : self
  }
}

/// Why reminders won't appear, and the one thing that helps. Nothing when they will.
struct PermissionNote: View {
  let center: ReminderCenter
  var body: some View {
    if let text {
      HStack(spacing: 12) {
        Text(text).font(center.problem == nil ? InterfaceType.supporting : InterfaceType.message).foregroundStyle(center.problem == nil ? Color.secondaryInk : .late)
          // Around the chips of a new task there is only one line.
          .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        PermissionButton(center: center)
      }
    }
  }
  private var text: String? {
    if let problem = center.problem { return problem }
    switch center.status {
    case .allowed: return nil
    case .notAsked: return "Notifications are off, so nothing appears on your screen yet."
    case .blocked: return "Notifications are blocked in System Settings, so nothing appears on your screen."
    case .unavailable: return "This version of Stash can’t send notifications."
    }
  }
}
struct PermissionButton: View {
  let center: ReminderCenter
  var body: some View {
    switch center.status {
    case .notAsked: Button("Turn on") { Task { await center.turnOn() } }.buttonStyle(BlockButtonStyle(isPrimary: true)).focusable(false).fixedSize()
    case .blocked: Button("Open System Settings") { center.openSystemSettings() }.buttonStyle(BlockButtonStyle(isRaised: true)).focusable(false).fixedSize()
    default: EmptyView()
    }
  }
}

/// Chooses when a task reminds. Several can be on.
struct ReminderPicker: View {
  let task: TaskItem
  let choose: ([Int]) -> Void
  @Environment(ReminderCenter.self) private var center: ReminderCenter?

  var body: some View {
    let chosen = task.reminderMinutes(center?.defaults ?? .init()), isFull = chosen.count >= Reminders.most
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Reminders.choices(isTimed: task.isTimed, with: chosen), id: \.self) { minutes in
        let isOn = chosen.contains(minutes)
        Button { toggle(minutes, chosen) } label: {
          MenuRowLabel {
            Text(Reminders.label(minutes, isTimed: task.isTimed))
            Spacer(minLength: 0)
            if isOn {
              if let date = task.moment?.addingTimeInterval(Double(-60 * minutes)) {
                Text(date < Date() ? "Passed" : date.reminderTime()).font(InterfaceType.supporting).foregroundStyle(Color.secondaryInk).monospacedDigit()
              }
              MenuCheckmark()
            }
          }
          .font(DropdownList.rowFont(selected: isOn))
        }
        .buttonStyle(.menuRow()).focusable(false)
        .disabled(isFull && !isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
      ForEach(center?.snoozed.filter { $0.taskID == task.id } ?? []) { snooze in
        HStack(spacing: 10) {
          Text("Snoozed until \(snooze.date.reminderTime().lowercasedDay)").font(DropdownList.rowFont).monospacedDigit()
          Spacer(minLength: 0)
          SmallClear(title: "Cancel snooze") { Task { await center?.cancel(snooze) } }
        }
        .padding(.leading, DropdownList.rowInset).frame(height: DropdownList.rowHeight)
      }
      if !chosen.isEmpty, let center { PermissionNote(center: center).padding(10) }
    }
    .foregroundStyle(Color.ink)
    .padding(DropdownList.inset)
    .frame(width: 290)
    .background(Color.raised).dropdownPresentation()
  }
  private func toggle(_ minutes: Int, _ chosen: [Int]) {
    if chosen.contains(minutes) { return choose(chosen.filter { $0 != minutes }) }
    choose((chosen + [minutes]).sorted())
    if let center, center.status == .notAsked { Task { await center.turnOn() } }
  }
}
