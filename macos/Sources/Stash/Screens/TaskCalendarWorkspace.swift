import AppKit
import StashModel
import SwiftUI

extension AppModel {
  var supportsCalendarSplit: Bool {
    switch area {
    case .tasks: filterID != nil || taskList != .completed
    case .projects: projectID != nil
    default: false
    }
  }
  var showsCalendarSplit: Bool { supportsCalendarSplit && preferences.calendar.split.isOpen }
}

struct CalendarSplitToggle: View {
  let app: AppModel
  var body: some View {
    if app.supportsCalendarSplit {
      let open = app.showsCalendarSplit
      IconButton(title: open ? "Hide calendar" : "Show calendar", symbol: "calendar-days", isOn: open) {
        app.preferences.calendar.split.isOpen.toggle()
      }
      .accessibilityAddTraits(open ? .isSelected : [])
    }
  }
}

/// Keep the list and its draft mounted while showing, hiding or resizing the calendar.
struct TaskCalendarWorkspace<Content: View>: View {
  let app: AppModel
  let drag: TaskDrag
  @ViewBuilder let content: Content
  @GestureState private var resizingBy: CGFloat = 0
  @FocusState private var dividerFocused: Bool

  static func paneWidth(_ requested: CGFloat, available: CGFloat) -> CGFloat {
    max(320, min(840, requested, available - 320 - 8))
  }

  var body: some View {
    let open = app.showsCalendarSplit
    let selected = app.library.task(app.selectedTaskID)
    GeometryReader { proxy in
      let pin = !open || proxy.size.width >= 1320
      let available = proxy.size.width - (pin && selected != nil ? TaskPanel.width : 0)
      let saved = Self.paneWidth(CGFloat(app.preferences.calendar.split.width), available: available)
      let width = Self.paneWidth(saved - resizingBy, available: available)
      HStack(spacing: 0) {
        content
          .dragsTasks(drag)
          .frame(maxWidth: .infinity)
          .simultaneousGesture(TapGesture().onEnded { app.splitCalendar.hasKeyboardFocus = false })
        if open {
          divider(saved, available: available)
          CalendarScreen(app: app, split: true)
            .frame(width: width)
        }
        if pin, selected != nil { Color.clear.frame(width: TaskPanel.width) }
      }
      .overlay(alignment: .trailing) {
        if let selected {
          ZStack(alignment: .trailing) {
            if !pin {
              Color.clear.contentShape(.rect).onTapGesture { app.selectedTaskID = nil }.accessibilityHidden(true)
            }
            TaskPanel(app: app, task: selected).id(selected.id).frame(width: TaskPanel.width)
              .background(Color.paper.shadow(.drop(color: .black.opacity(pin ? 0 : 0.12), radius: 16)))
              .overlay(alignment: .leading) { Color.line.frame(width: 1) }
          }
        }
      }
      .onChange(of: open, initial: true) { drag.connect(open ? app : nil) }
      .onDisappear { drag.connect(nil) }
    }
  }

  private func divider(_ saved: CGFloat, available: CGFloat) -> some View {
    func save(_ width: CGFloat) {
      app.preferences.calendar.split.width = Int(Self.paneWidth(width, available: available).rounded())
    }
    return Hoverable { hovered in
      Rectangle().fill(hovered || resizingBy != 0 || dividerFocused ? Color.accent : .line)
        .frame(width: hovered || resizingBy != 0 ? 2 : 1)
        .frame(width: 8).contentShape(.rect)
    }
    .pointerStyle(.frameResize(position: .trailing))
    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
      .updating($resizingBy) { value, delta, _ in delta = value.translation.width }
      .onEnded { save(saved - $0.translation.width) })
    .onTapGesture(count: 2) { save(460) }
    .focusable().focused($dividerFocused)
    .onChange(of: dividerFocused) { if dividerFocused { app.splitCalendar.hasKeyboardFocus = false } }
    .onKeyPress(.leftArrow) { save(saved + 20); return .handled }
    .onKeyPress(.rightArrow) { save(saved - 20); return .handled }
    .onKeyPress(.home) { save(320); return .handled }
    .onKeyPress(.end) { save(840); return .handled }
    .accessibilityLabel("Resize calendar").accessibilityValue("\(Int(saved)) points")
    .accessibilityAdjustableAction { save(saved + ($0 == .increment ? 20 : -20)) }
    .help("Drag to resize the calendar. Double-click to reset.")
  }
}
