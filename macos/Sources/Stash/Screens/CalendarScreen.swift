import StashEditor
import StashModel
import SwiftUI

struct CalendarScreen: View {
  let app: AppModel
  var split = false
  @State private var width: CGFloat = 1240
  @State private var keys: KeyMonitor?
  @State private var showsFullMonth = true

  var body: some View {
    let calendar = split ? app.splitCalendar : app.calendar
    let days = calendar.days
    let tasks = CalendarLayout.entries(app.library.tasks, days: days, showsDone: calendar.options.showsDone, in: calendar.clock)
    let selected = split ? nil : app.library.task(app.selectedTaskID)
    let wide = !split && width >= 1060
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        CalendarHeader(app: app)
        VStack(alignment: .leading, spacing: 0) {
          if [.month, .weeks, .agenda, .year].contains(calendar.view) {
            CalendarInfo(app: app, hidden: [])
          }
          switch calendar.view {
          case .month, .weeks:
            CalendarColumns(minimumWidth: 600) { MonthGrid(app: app, days: days, tasks: tasks) }
          case .day, .week, .days: HourGrid(app: app, days: days, tasks: tasks)
          case .agenda: CalendarAgenda(app: app, days: days, tasks: tasks)
          case .year: CalendarYear(app: app, tasks: tasks)
          }
        }
        .tabReveal(on: calendar.view)
      }
      .frame(maxWidth: .infinity)
      if wide, selected != nil {
        Color.clear.frame(width: TaskPanel.width)
      } else if wide, calendar.view != .agenda, calendar.view != .year, days.count <= 7 || calendar.view != .days {
        Tray(app: app, days: days, showsFullMonth: $showsFullMonth)
          .frame(width: TaskPanel.width)
          .overlay(alignment: .leading) { Color.line.frame(width: 1) }
      }
    }
    .overlay(alignment: .trailing) {
      // Keep one inspector alive across window resizes, including its in-progress edits.
      if let selected {
        ZStack(alignment: .trailing) {
          if !wide {
            Color.clear.contentShape(.rect).onTapGesture { app.selectedTaskID = nil }.accessibilityHidden(true)
          }
          TaskPanel(app: app, task: selected).id(selected.id).frame(width: TaskPanel.width)
            .background(Color.paper.shadow(.drop(color: .black.opacity(wide ? 0 : 0.12), radius: 16)))
            .overlay(alignment: .leading) { Color.line.frame(width: 1) }
        }
      }
    }
    .overlay(alignment: .topLeading) { DragLabel(app: app) }
    .coordinateSpace(.named(CalendarDrag.space))
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { calendar.drag.frame = $0 }
    .onChange(of: app.preferences.newTasks.length, initial: true) { calendar.drag.defaultLength = app.preferences.newTasks.length }
    .onChange(of: calendar.view, initial: true) {
      calendar.slot = nil
      calendar.drag.keepGeometry(for: calendar.view)
    }
    .onChange(of: days) { calendar.slot = nil }
    .onChange(of: calendar.options.hours) { calendar.slot = nil }
    .onChange(of: calendar.options.displayZone) { calendar.slot = nil }
    .onChange(of: calendar.date) { calendar.slot = nil }
    .environment(calendar)
    .onAppear {
      calendar.refreshClock()
      keys = KeyMonitor(app.useCalendarKey)
    }
    .simultaneousGesture(TapGesture().onEnded { calendar.hasKeyboardFocus = true })
    .onDisappear {
      keys = nil
      calendar.hasKeyboardFocus = false
      calendar.slot = nil
      calendar.drag.cancel()
      _ = calendar.drag.finish()
      if !split || !app.showsCalendarSplit { calendar.drag.keepGeometry(for: nil) }
    }
  }
}

private struct CalendarHeader: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  @State private var showsOptions = false
  @State private var showsDate = false
  @State private var compact = false

  var body: some View {
    Group {
      if calendar.isSplit {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 4) {
            dateButton
            Spacer(minLength: 0)
            IconButton(title: "New task on this date", symbol: "plus") {
              calendar.slot = .init(day: calendar.date, minute: nil, fromHeader: true)
            }
            options
          }
          HStack(spacing: 2) {
            CalendarViewPicker(calendar: calendar, compact: true)
            Spacer(minLength: 0)
            earlier
            today
            later
          }
        }
        .padding(.horizontal, 14).padding(.top, 12)
      } else {
        HStack(spacing: 12) {
          dateButton
          Spacer(minLength: 0)
          CalendarViewPicker(calendar: calendar, compact: compact)
          today
          HStack(spacing: 0) { earlier; later; options }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 740 } action: { compact = $0 }
        .padding(.leading, 24).padding(.trailing, 20).padding(.top, 16)
      }
    }
    .modifier(SlotPopover(app: app, slot: .init(day: calendar.date, minute: nil, fromHeader: true)))
    .padding(.bottom, 10)
  }

  private var dateButton: some View {
    Button { showsDate = true } label: {
      HStack(spacing: 5) {
        Text(calendar.title).font(.interface(size: calendar.isSplit ? 21 : 28, weight: .heavy)).tracking(-0.6)
          .lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
        Icon("chevron-down", size: 15).foregroundStyle(Color.secondaryInk)
      }.contentShape(.rect)
    }
    .buttonStyle(.stashPlain).help("Go to date")
    .accessibilityLabel("Go to date, " + calendar.title)
    .popover(isPresented: $showsDate, arrowEdge: .bottom) {
      DayChooser(selected: calendar.date, today: calendar.today) {
        calendar.reveal($0)
        showsDate = false
      }
      .foregroundStyle(Color.ink).frame(width: 292).padding(16).background(Color.raised).dropdownPresentation()
    }
  }

  private var today: some View {
    Button("Today") { calendar.reveal(calendar.today) }.buttonStyle(BlockButtonStyle()).focusable(false).fixedSize()
  }
  private var earlier: some View { IconButton(title: "Earlier", symbol: "chevron-left") { calendar.move(by: -1) } }
  private var later: some View { IconButton(title: "Later", symbol: "chevron-right") { calendar.move(by: 1) } }
  private var options: some View {
    IconButton(title: "View options", symbol: "ellipsis") { showsOptions = true }
      .popover(isPresented: $showsOptions, arrowEdge: .bottom) { CalendarOptions(calendar: calendar) }
  }
}

struct CalendarOptions: View {
  @Bindable var calendar: CalendarModel
  var body: some View {
    VStack(spacing: 8) {
      row("Week starts on") { WeekStartTabs(options: $calendar.options) }
      row("Hour height") { Tabs("Hour height", selection: $calendar.options.hourHeight, [40: "S", 54: "M", 72: "L"], isRaised: true) }
      row("Visible hours") { CalendarHoursPicker(hours: $calendar.options.hours, raised: true) }
      row("Display time zone") { CalendarZonePicker(zone: $calendar.options.displayZone, raised: true) }
      row("Completed tasks") { Toggle("Completed tasks", isOn: $calendar.options.showsDone).toggleStyle(SwitchStyle()) }
      if calendar.isSplit {
        Divider().overlay(Color.line)
        Button { calendar.options.split.isOpen = false } label: {
          MenuRowLabel {
            Icon("calendar-days", size: IconSize.compact)
            Text("Hide calendar").font(DropdownList.rowFont)
            Spacer()
          }
        }
        .buttonStyle(.menuRow()).focusable(false)
      }
    }
    .font(.interface(size: 14))
    .foregroundStyle(Color.ink)
    .padding(16)
    .frame(width: 352)
    .background(Color.raised).dropdownPresentation()
  }
  private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    HStack {
      Text(title).accessibilityHidden(true)
      Spacer()
      content()
    }
    .frame(minHeight: 36)
  }
}

struct WeekStartTabs: View {
  @Binding var options: Preferences.Calendar
  var body: some View { Tabs("Week starts on", selection: $options.firstWeekday, [1: "Monday", 0: "Sunday"], isRaised: true) }
}
struct HourHeightTabs: View {
  @Binding var options: Preferences.Calendar
  var body: some View { Tabs("Hour height", selection: $options.hourHeight, [40: "Small", 54: "Medium", 72: "Large"], isRaised: true) }
}

/// Follows the pointer with the task's name, where no block shows it.
private struct DragLabel: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  var body: some View {
    let drag = calendar.drag
    if let task = drag.task, !drag.isResizing {
      let isOnHours = if case .time = drag.drop { true } else { false }
      if !isOnHours {
        let label = drag.preview.map { preview in
          let work = preview.calendarWork != task.calendarWork ? calendar.clock.span(of: preview)?.label(calendar.today) : nil
          return "\(task.title), \(work ?? preview.when(calendar.today))"
        }
        Text(label ?? task.title)
          .font(.interface(size: 14, weight: .semibold)).lineLimit(1).foregroundStyle(Color.paper)
          .padding(.horizontal, 14).frame(height: 36)
          .background(Color.ink, in: .rect(cornerRadius: 10))
          .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
          .frame(maxWidth: 320, alignment: .leading)
          .fixedSize()
          .offset(x: drag.pointer.x + 12, y: drag.pointer.y + 10)
          .allowsHitTesting(false)
      }
    }
  }
}

extension AppModel {
  func tint(of task: TaskItem) -> Tint { library.project(task.projectID)?.tint ?? .grey }
}

// MARK: Day and week

/// Keep multiple days readable in the side pane. The toolbar stays in place.
private struct CalendarColumns<Content: View>: View {
  let minimumWidth: CGFloat
  var pinnedWidth: CGFloat = 0
  @ViewBuilder let content: Content
  @Environment(CalendarModel.self) private var calendar
  @State private var position = ScrollPosition()
  @State private var offset: CGFloat = 0

  var body: some View {
    if calendar.isSplit {
      GeometryReader { proxy in
        let drag = calendar.drag
        let width = proxy.size.width
        StashScrollView(.horizontal) {
          content.frame(width: max(minimumWidth, width))
        }
        .scrollPosition($position)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.minX } action: { _, x in offset = x }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.columnsInSight = $0 }
        .onChange(of: max(0, minimumWidth - width), initial: true) { _, limit in
          drag.pinnedWidth = pinnedWidth
          drag.scrollAcross = { [position = $position, offset = $offset] step in
            let next = max(0, min(limit, offset.wrappedValue + step))
            if next != offset.wrappedValue { position.wrappedValue.scrollTo(x: next) }
          }
        }
        .onChange(of: calendar.days, initial: true) { reveal(width) }
        .onChange(of: calendar.revealRequest) { reveal(width) }
      }
    } else { content }
  }

  private func reveal(_ width: CGFloat) {
    let days = calendar.days
    guard let index = days.firstIndex(of: calendar.date), minimumWidth > width else {
      position.scrollTo(edge: .leading)
      return
    }
    let columns = [.month, .weeks].contains(calendar.view) ? 7 : days.count
    let columnWidth = (minimumWidth - max(8, pinnedWidth)) / CGFloat(columns)
    let visible = max(1, Int((width - pinnedWidth) / columnWidth))
    let leading = CGFloat(max(0, index % columns - visible / 2)) * columnWidth
    position.scrollTo(x: min(minimumWidth - width, leading.rounded()))
  }
}

private struct CalendarInfo: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let hidden: [TimeBlock]

  var body: some View {
    if !calendar.clock.isLocal || !hidden.isEmpty {
      HStack(spacing: 8) {
        if !calendar.clock.isLocal {
          let zone = calendar.options.displayZone ?? calendar.clock.zone.identifier
          Label(calendar.isSplit ? CalendarZonePicker.city(zone) : "Times in \(zone)", icon: "clock")
            .lineLimit(1).truncationMode(.middle).foregroundStyle(Color.secondaryInk).help(zone)
        }
        Spacer(minLength: 0)
        if !hidden.isEmpty {
          Dropdown(width: 320) {
            hidden.map { block in
              let day = Day.format(block.day, "EEE d MMM")
              return MenuChoice("\(day) · \(block.timeLabel) · \(block.task.title)", "clock",
                                tint: app.tint(of: block.task).waves[0]) {
                app.selectTask(block.task.id)
              }
            } + [.divider, MenuChoice("Show all hours", "calendar-days") { calendar.options.hours = .full }]
          } label: {
            HStack(spacing: 4) {
              Text("\(hidden.count) outside visible hours")
              Icon("chevron-down", size: 13)
            }.foregroundStyle(Color.accent).frame(height: 26).contentShape(.rect)
          }.fixedSize().accessibilityLabel("\(hidden.count) tasks outside visible hours")
        }
      }
      .font(.interface(size: 13, weight: .medium))
      .padding(.horizontal, calendar.isSplit ? 14 : 24).padding(.bottom, 5)
    }
  }
}

private let hourLabelWidth: CGFloat = 52

private struct HourGrid: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let days: [Day]
  let tasks: [Day: [TaskItem]]
  @State private var position = ScrollPosition()
  /// Room a scroll bar takes, so the row above lines up.
  @State private var barWidth: CGFloat = 0

  var body: some View {
    let hour = CGFloat(calendar.options.hourHeight)
    let hours = calendar.options.hours
    let columns = Dictionary(uniqueKeysWithValues: days.map { day in
      (day, CalendarLayout.blocks(tasks[day] ?? [], on: day, minimumMinutes: minimumBlockMinutes(hour), in: calendar.clock, during: hours))
    })
    let hidden = hours == .full ? [] : days.flatMap { columns[$0] ?? [] }.filter { !hours.isVisible($0) }
    VStack(spacing: 0) {
      CalendarInfo(app: app, hidden: hidden)
      CalendarColumns(minimumWidth: CGFloat(days.count) * 88 + 76, pinnedWidth: hourLabelWidth + 8) {
        grid(hour, hours: hours, columns: columns)
      }
    }
  }

  private func grid(_ hour: CGFloat, hours: CalendarHours, columns: [Day: [TimeBlock]]) -> some View {
    let drag = calendar.drag
    return VStack(spacing: 0) {
      AllDayStrip(app: app, days: days, bars: CalendarLayout.allDayBars(tasks, days: days, in: calendar.clock))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.allDayArea = $0 }
        .padding(.leading, hourLabelWidth).padding(.trailing, barWidth)
        .overlay(alignment: .leading) {
          if calendar.isSplit { Color.clear.frame(width: hourLabelWidth).modifier(PinnedHourColumn()) }
        }
      Divider().overlay(Color.line)
      StashScrollView {
        TimelineView(.everyMinute) { context in
          let now = calendar.clock.time(context.date).minutes
          HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
              ForEach(hours.first..<hours.last, id: \.self) { index in
                Text(index == 0 ? "" : "\(index):00").font(.interface(size: 12)).monospacedDigit().foregroundStyle(Color.secondaryInk)
                  .padding(.trailing, 10).offset(y: index == hours.first ? 2 : -8)
                  .frame(width: hourLabelWidth, height: hour, alignment: .topTrailing)
              }
            }
            .accessibilityHidden(true)
            .modifier(PinnedHourColumn())
            .zIndex(3)
            HStack(spacing: 0) {
              ForEach(days, id: \.self) { day in
                DayColumn(app: app, day: day, blocks: (columns[day] ?? []).filter(hours.isVisible), hour: hour, now: now)
              }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.hoursArea = $0 }
          }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth in
          barWidth = max(0, drag.hoursInSight.width - contentWidth)
        }
      }
      .scrollPosition($position)
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.hoursInSight = $0 }
    }
    .padding(.leading, calendar.isSplit ? 8 : 24)
    .onAppear {
      drag.scrollTo = { [position = $position] in position.wrappedValue.scrollTo(y: $0) }
    }
    .onChange(of: calendar.revealRequest, initial: true) { reveal(hour, hours) }
    .onChange(of: hours) { reveal(hour, hours) }
    .onChange(of: calendar.clock) { reveal(hour, hours) }
    .onChange(of: days, initial: true) { drag.days = days }
    .onChange(of: hour, initial: true) { old, new in
      // Changing density should keep the time at the top of the window in view.
      if old != new, !drag.hoursArea.isNull, !drag.hoursInSight.isNull {
        let top = drag.hoursInSight.minY - drag.hoursArea.minY
        position.scrollTo(y: max(0, top * new / old))
      }
      drag.hourHeight = new
    }
  }
  private func reveal(_ hour: CGFloat, _ hours: CalendarHours) {
    let now = CGFloat(calendar.clock.time(Date()).minutes / 60)
    let first = days.contains(calendar.today) ? now - 2.5 : 7.5
    position.scrollTo(y: max(0, min(CGFloat(hours.count - 1), first - CGFloat(hours.first))) * hour)
  }
}

/// Keep wall-clock labels in sight as a narrow calendar scrolls horizontally.
private struct PinnedHourColumn: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(alignment: .trailing) { Color.paper.frame(width: hourLabelWidth + 8) }
      .visualEffect { effect, proxy in
        effect.offset(x: max(0, 8 - proxy.frame(in: .named(CalendarDrag.space)).minX))
      }
  }
}

/// Dates stay fixed while crowded all-day rows scroll together. Each span uses
/// the same column width as the hours below, including across a week boundary.
private struct AllDayStrip: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let days: [Day]
  let bars: [CalendarLayout.AllDayBar]

  var body: some View {
    let compact = days.count > 7
    let rows = (bars.map(\.row).max() ?? -1) + 1
    let height = CGFloat(max(1, rows)) * 26
    GeometryReader { proxy in
      let width = proxy.size.width / CGFloat(days.count)
      VStack(spacing: 3) {
        HStack(spacing: 0) {
          ForEach(days, id: \.self) { day in
            heading(day, compact: compact)
              .frame(width: width, alignment: compact ? .center : .leading)
              .background { AllDayTarget(app: app, day: day, drop: .allDay(day)) }
              .modifier(SlotPopover(app: app, slot: .init(day: day, minute: nil)))
          }
        }
        ScrollView {
          ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
              ForEach(days, id: \.self) { day in
                AllDayTarget(app: app, day: day, drop: .allDay(day)).frame(width: width, height: height)
              }
            }
            ForEach(bars) { bar in
              DayChip(app: app, task: bar.task, day: days[bar.column], spanEnd: days[bar.column + bar.span - 1])
                .frame(width: max(0, width * CGFloat(bar.span) - 12))
                .offset(x: CGFloat(bar.column) * width + 6, y: CGFloat(bar.row) * 26)
            }
          }
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, 118))
        .id(days.first)
      }
    }
    .frame(height: (compact ? 60 : 37) + min(height, 118) + 5)
  }

  private func heading(_ day: Day, compact: Bool) -> some View {
    let isToday = day == calendar.today
    let layout = compact ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 6))
    return Button { calendar.openDay(day) } label: {
      layout {
        Text(Day.format(day, compact ? "EEEEE" : "EEE")).font(.interface(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk)
        Text("\(day.day)").font(.interface(size: 19, weight: .bold)).monospacedDigit().foregroundStyle(isToday ? Color.paper : .ink)
          .frame(minWidth: 32, minHeight: 30).background(isToday ? Color.ink : .clear, in: .capsule)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.stashPlain).focusable(false)
    .padding(.leading, compact ? 0 : 6).padding(.top, 4)
    .accessibilityLabel(Day.format(day, "EEEE d MMMM") + (isToday ? ", today" : ""))
  }
}

private struct AllDayTarget: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let day: Day
  let drop: CalendarDrop
  var body: some View {
    let drag = calendar.drag
    let range = drag.selection?.range ?? calendar.slot?.range ?? drag.landingWork
    let selected = drag.drop == drop || (range?.start == nil && range?.covers(day) == true)
    Color.clear.overlay {
      if selected {
        RoundedRectangle(cornerRadius: 8).fill(Color.accent.opacity(0.12)).strokeBorder(Color.selectionOutline, lineWidth: 1)
      }
    }
    .contentShape(.rect)
    .onTapGesture { calendar.slot = .init(day: day, minute: nil) }
    .modifier(CalendarSelectionGesture(calendar: calendar, day: day))
  }
}

/// A task on one line: without a time, or in a month.
private struct DayChip: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let task: TaskItem
  let day: Day
  var spanEnd: Day?
  var body: some View {
    let tint = app.tint(of: task), isOn = app.selectedTaskID == task.id
    // Only a missed date is red. A missed time is just past.
    let time = calendar.clock.span(of: task)?.time(on: day)
    let isLate = time == nil && day == task.due && task.isOverdue(calendar.today)
    let detail = calendar.clock.label(task, on: day, today: calendar.today)
    HStack(spacing: 5) {
      if let time { Text(time.label).fontWeight(.regular).monospacedDigit() }
      if let work = task.work, !calendar.clock.span(work).covers(day) { Icon("flag", size: 12) }
      Text(task.title).strikethrough(task.isDone).truncationMode(.tail)
      Spacer(minLength: 0)
    }
    .font(.interface(size: 13, weight: .semibold)).lineLimit(1)
    .foregroundStyle(isOn ? .white : isLate ? Color.late : tint.blockInk)
    .padding(.horizontal, 8)
    .frame(height: 23)
    .background(isOn ? tint.waves[1] : isLate ? Color.late.opacity(0.13) : tint.blockFill, in: .rect(cornerRadius: 7))
    .opacity(task.isDone || time != nil && day < calendar.today ? 0.55 : 1)
    .modifier(DragDimming(app: app, id: task.id))
    .contentShape(.rect)
    .onTapGesture { app.selectTask(task.id) }
    .modifier(CalendarDraggable(app: app, task: task) { value in
      let drag = calendar.drag
      let grabbed = spanEnd == nil ? nil : drag.column(at: value.startLocation.x, in: drag.allDayArea)
      return .chip(grabbed ?? day)
    })
    .overlay(alignment: .leading) {
      if let work = task.work, work.start == nil, work.first == day { edge(.start) }
    }
    .overlay(alignment: .trailing) {
      if let work = task.work, work.start == nil, work.last == (spanEnd ?? day) { edge(.end) }
    }
    .contextMenu { TaskItems(app: app, task: task) }
    .help("\(task.title), \(detail)")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(task.title), \(isLate ? "overdue, " : "")\(detail)\(task.isDone ? ", done" : "")")
    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { app.selectTask(task.id) }
  }
  private func edge(_ edge: CalendarWork.Edge) -> some View {
    Color.clear.frame(width: 6).contentShape(.rect)
      .modifier(CalendarDraggable(app: app, task: task, pointer: .frameResize(position: edge == .start ? .leading : .trailing)) { _ in .resize(edge) })
      .onTapGesture { app.selectTask(task.id) }
  }
}
private struct DragDimming: ViewModifier {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let id: String
  func body(content: Content) -> some View { content.opacity(calendar.drag.task?.id == id ? 0.35 : 1) }
}

private func minimumBlockMinutes(_ hour: CGFloat) -> Int { Int((20 / hour * 60).rounded(.up)) }

private extension CalendarHours {
  func top(_ block: TimeBlock, at height: CGFloat) -> CGFloat {
    CGFloat(bounds(block, minimumMinutes: minimumBlockMinutes(height)).lowerBound - start) / 60 * height
  }
  func height(_ block: TimeBlock, at height: CGFloat) -> CGFloat {
    let minutes = bounds(block, minimumMinutes: minimumBlockMinutes(height)).count
    return max(1, CGFloat(minutes) / 60 * height - 1)
  }
}

private struct DayColumn: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let day: Day
  let blocks: [TimeBlock]
  let hour: CGFloat
  let now: Int
  @State private var hovered: String?

  var body: some View {
    let hours = calendar.options.hours
    GeometryReader { proxy in
      let width = proxy.size.width
      ZStack(alignment: .topLeading) {
        Canvas { context, size in
          var lines = Path()
          for index in 0..<hours.count { lines.addRect(CGRect(x: 0, y: CGFloat(index) * hour, width: size.width, height: 1)) }
          lines.addRect(CGRect(x: 0, y: 0, width: 1, height: size.height))
          context.fill(lines, with: .color(.line))
        }
        .contentShape(.rect)
        .onTapGesture { point in calendar.slot = .init(day: day, minute: hours.cell(hours.start + Int(point.y / hour * 60), step: 30)) }
        .modifier(CalendarSelectionGesture(calendar: calendar, day: day, timed: true))
        .accessibilityElement()
        .accessibilityLabel("Add a task on \(Day.format(day, "EEEE d MMMM"))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
          // The first hour in sight, so the box has something to point at.
          let first = calendar.drag.minute(at: calendar.drag.hoursInSight.minY + 12)
          calendar.slot = .init(day: day, minute: hours.cell(max(9 * 60, Int((first / 60).rounded(.up)) * 60), step: 30))
        }
        ForEach(blocks) { block in
          let lane = (width - 3) / CGFloat(block.lanes)
          let x = CGFloat(block.lane) * lane
          let height = hours.height(block, at: hour)
          let expanded = hovered == block.id && block.lanes > 1 && calendar.drag.task == nil
          BlockView(app: app, block: block, hour: hour, width: lane - 2, isPast: block.isPast(calendar.today, minute: now))
            .frame(width: max(0, lane - 2), height: height)
            .onHover { over in
              if over && block.lanes > 1 { hovered = block.id }
              else if hovered == block.id { hovered = nil }
            }
            .overlay(alignment: .leading) {
              // Enlarge the label only. The pointer can still reach every neighboring lane.
              if expanded {
                let tint = app.tint(of: block.task)
                BlockLabel(block: block, height: height, width: width - 5)
                  .foregroundStyle(tint.blockInk)
                  .frame(width: max(0, width - 5), height: height)
                  .background(tint.blockFill).clipShape(.rect(cornerRadius: 9))
                  .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                  .offset(x: -x).allowsHitTesting(false).accessibilityHidden(true)
              }
            }
            .offset(x: 2 + x, y: hours.top(block, at: hour))
            .zIndex(expanded ? 1 : 0)
        }
        if day == calendar.today, hours.contains(now) {
          Rectangle().fill(Color.accent).frame(height: 2)
            .overlay(alignment: .leading) { Circle().fill(Color.accent).frame(width: 10, height: 10).offset(x: -5) }
            .offset(y: CGFloat(now - hours.start) / 60 * hour - 1)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        LandingBlock(app: app, day: day, hour: hour, width: width)
          .zIndex(2)
        SelectionBand(app: app, day: day, hour: hour, width: width)
          .zIndex(2)
      }
    }
    .frame(height: hour * CGFloat(hours.count))
  }
}

private struct SelectionBand: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let day: Day
  let hour: CGFloat
  let width: CGFloat

  var body: some View {
    if let slot = calendar.drag.selection ?? calendar.slot, let minute = slot.minute {
      if let range = slot.range, calendar.clock.span(range).covers(day), case .timed(let start, let end?, _) = range.period {
        let from = day == calendar.clock.day(start) ? calendar.clock.time(start).minutes : calendar.options.hours.start
        let until = day == calendar.clock.day(end) ? calendar.clock.time(end).minutes : calendar.options.hours.end
        band(from: from, until: until)
      } else if slot.day == day, slot.range == nil {
        band(from: minute, until: minute + 30)
      }
      if slot.day == day, calendar.slot != nil {
        Color.clear.frame(width: max(0, width - 5), height: hour / 4)
          .modifier(SlotPopover(app: app, slot: slot))
          .offset(x: 2, y: CGFloat(minute - calendar.options.hours.start) / 60 * hour).allowsHitTesting(false)
      }
    }
  }

  private func band(from: Int, until: Int) -> some View {
    let height = CGFloat(until - from) / 60 * hour
    return RoundedRectangle(cornerRadius: min(9, height / 3))
      .fill(Color.accent.opacity(0.14)).strokeBorder(Color.selectionOutline, lineWidth: 1)
      .frame(width: max(0, width - 5), height: max(2, height - 1))
      .offset(x: 2, y: CGFloat(from - calendar.options.hours.start) / 60 * hour)
      .allowsHitTesting(false)
  }
}

/// Where the dragged task would land.
private struct LandingBlock: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let day: Day
  let hour: CGFloat
  let width: CGFloat
  var body: some View {
    let hours = calendar.options.hours
    if let task = calendar.drag.landingTime,
      let block = CalendarLayout.blocks([task], on: day, minimumMinutes: minimumBlockMinutes(hour), in: calendar.clock, during: hours).first,
      hours.isVisible(block)
    {
      BlockLabel(block: block, height: hours.height(block, at: hour), width: width - 5)
        .foregroundStyle(app.tint(of: task).blockInk)
        .frame(width: max(0, width - 5), height: hours.height(block, at: hour), alignment: .topLeading)
        .background(app.tint(of: task).blockFill, in: .rect(cornerRadius: 9))
        .clipShape(.rect(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(app.tint(of: task).waves[1], lineWidth: 2))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .offset(x: 2, y: hours.top(block, at: hour))
        .allowsHitTesting(false)
    }
  }
}

/// Prefer the actual time range. In narrow lanes the title takes priority.
private struct BlockLabel: View {
  let block: TimeBlock
  let height: CGFloat
  let width: CGFloat
  var body: some View {
    let isShort = height.rounded() < 40
    let task = block.task
    let title = Text(width < 36 ? String(task.title.prefix(1)) : task.title).fontWeight(.semibold).strikethrough(task.isDone)
    let when = Text(block.timeLabel).monospacedDigit().lineLimit(1)
    Group {
      if isShort {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 6) { title.fixedSize(); when.fixedSize() }
          title
        }
        .lineLimit(1)
      } else {
        VStack(alignment: .leading, spacing: 1) {
          title.lineLimit(width < 80 ? 1 : max(1, Int((height - 28) / 16)))
          ViewThatFits(in: .horizontal) {
            when.fixedSize()
            Text(Clock(minutes: block.start)!.label).monospacedDigit().fixedSize()
            Color.clear.frame(width: 0, height: 0)
          }
        }
      }
    }
    .font(.interface(size: 13))
    .padding(.horizontal, width < 60 ? 3 : width < 90 ? 5 : 8)
    .padding(.top, isShort ? max(0, (min(height, 27) - 17) / 2 - 0.5) : 5)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

private struct BlockView: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let block: TimeBlock
  let hour: CGFloat
  let width: CGFloat
  let isPast: Bool

  var body: some View {
    let task = block.task, tint = app.tint(of: task), isOn = app.selectedTaskID == task.id
    Hoverable { isHovered in
      BlockLabel(block: block, height: calendar.options.hours.height(block, at: hour), width: width)
        .foregroundStyle(isOn ? .white : tint.blockInk)
        .background(isOn ? tint.waves[1] : tint.blockFill, in: .rect(cornerRadius: 9))
        .brightness(isHovered && !isOn ? -0.03 : 0)
        .clipShape(.rect(cornerRadius: 9))
        .opacity(isOn ? 1 : isPast || task.isDone ? 0.55 : 1)
        .background(Color.paper, in: .rect(cornerRadius: 9))
    }
    .modifier(DragDimming(app: app, id: task.id))
    .contentShape(.rect)
    .onTapGesture { app.selectTask(task.id) }
    .modifier(
      CalendarDraggable(app: app, task: task) { value in
        .block(block, grab: calendar.drag.minute(at: value.startLocation.y) - Double(block.start))
      }
    )
    .overlay(alignment: .top) { if block.startsHere, block.start >= calendar.options.hours.start { edge(.start) } }
    .overlay(alignment: .bottom) { if block.endsHere, (block.until ?? block.start) <= calendar.options.hours.end { edge(.end) } }
    .contextMenu { TaskItems(app: app, task: task) }
    .help("\(task.title), \(block.span.label(calendar.today))")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(task.title), \(block.span.label(calendar.today))\(task.isDone ? ", done" : "")")
    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { app.selectTask(task.id) }
    .accessibilityAction(named: "Move 15 minutes earlier") { shift(-15) }
    .accessibilityAction(named: "Move 15 minutes later") { shift(15) }
  }
  private func edge(_ edge: CalendarWork.Edge) -> some View {
    let height = calendar.options.hours.height(block, at: hour)
    return Color.clear.frame(height: min(7, height / 4)).contentShape(.rect)
      .modifier(CalendarDraggable(app: app, task: block.task, pointer: .frameResize(position: edge == .start ? .top : .bottom)) { _ in .resize(edge) })
      .onTapGesture { app.selectTask(block.task.id) }
  }
  private func shift(_ minutes: Int) {
    let origin = CalendarLayout.start(of: block, movedTo: block.day, top: block.start)
    let day = origin.day, start = origin.minute + minutes
    guard let day = start < 0 ? day.adding(days: -1) : start >= 1440 ? day.adding(days: 1) : day else { return }
    app.schedule(block.task, .time(day, minute: (start + 1440) % 1440))
  }
}

// MARK: Adding

private struct SlotPopover: ViewModifier {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let slot: CalendarModel.Slot
  private var presented: Bool {
    guard let current = calendar.slot else { return false }
    return current.day == slot.day && current.minute == slot.minute && current.fromHeader == slot.fromHeader
  }
  func body(content: Content) -> some View {
    content.popover(
      isPresented: Binding(get: { presented }, set: { if !$0, presented { calendar.slot = nil } }),
      arrowEdge: slot.fromHeader ? .bottom : .trailing
    ) { SlotForm(app: app, calendar: calendar, slot: calendar.slot ?? slot) }
  }
}
private struct SlotForm: View {
  let app: AppModel
  @State private var composer: Composer
  let calendar: CalendarModel
  init(app: AppModel, calendar: CalendarModel, slot: CalendarModel.Slot) {
    self.app = app
    self.calendar = calendar
    var defaults = Composer.Defaults()
    if calendar.isSplit {
      if app.area == .projects { defaults.projectID = app.projectID }
      else if let filter = app.filter(app.filterID) { defaults = .init(filter, app) }
      else if app.taskList == .high { defaults.priority = .high }
    }
    defaults.schedule = (slot.day, slot.minute.flatMap { Clock(minutes: $0) })
    defaults.calendarRange = slot.range
    defaults.calendarClock = calendar.clock
    _composer = State(initialValue: app.composer(defaults))
  }
  var body: some View {
    ComposerBox(
      composer: composer, library: app.library, placeholder: "What’s the plan?", floatsLists: false, action: ("Add task", "arrow-up"),
      submit: submit, cancel: { calendar.slot = nil }
    )
    .foregroundStyle(Color.ink)
    .frame(width: 440)
    .background(Color.raised)
  }
  private func submit() {
    guard let task = composer.submit() else { return }
    calendar.slot = nil
    app.add(task)
  }
}

// MARK: Month

private struct MonthGrid: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let days: [Day]
  let tasks: [Day: [TaskItem]]
  @State private var position = ScrollPosition()

  /// Leave room for three tasks and a link to the rest in busy weeks.
  /// Empty weeks share spare height without forcing the busy row to shrink.
  private func heights(in available: CGFloat) -> [CGFloat] {
    let minimums = stride(from: 0, to: days.count, by: 7).map { start -> CGFloat in
      let busiest = days.dropFirst(start).prefix(7).map { tasks[$0]?.count ?? 0 }.max() ?? 0
      return max(104, 40 + 26 * CGFloat(min(4, busiest)))
    }
    let spare = max(0, available - minimums.reduce(0, +))
    return minimums.map { $0 + spare / CGFloat(minimums.count) }
  }

  var body: some View {
    let drag = calendar.drag
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        ForEach(days.prefix(7), id: \.self) { day in
          Text(Day.format(day, "EEE")).font(.interface(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk)
            .padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .frame(height: 28)
      .accessibilityHidden(true)
      Divider().overlay(Color.line)
      GeometryReader { proxy in
        let heights = heights(in: proxy.size.height)
        StashScrollView {
          VStack(spacing: 0) {
            ForEach(heights.indices, id: \.self) { row in
              HStack(spacing: 0) {
                ForEach(days.dropFirst(row * 7).prefix(7), id: \.self) { day in
                  MonthCell(app: app, day: day, isOutside: calendar.view == .month && day.month != calendar.date.month, tasks: tasks[day] ?? [], height: heights[row])
                }
              }
            }
          }
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.monthArea = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($position)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.monthInSight = $0 }
        .onChange(of: heights, initial: true) { drag.weekHeights = heights }
        .onChange(of: calendar.revealRequest, initial: true) {
          guard let index = days.firstIndex(of: calendar.date) else { return }
          let bottom = heights.prefix(index / 7 + 1).reduce(0, +)
          position.scrollTo(y: max(0, bottom - proxy.size.height))
        }
      }
    }
    .padding(.leading, calendar.isSplit ? 8 : 24)
    .onAppear { drag.scrollTo = { [position = $position] in position.wrappedValue.scrollTo(y: $0) } }
    .onChange(of: days, initial: true) { drag.days = days }
  }
}

private struct MonthCell: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let day: Day
  let isOutside: Bool
  let tasks: [TaskItem]
  let height: CGFloat

  var body: some View {
    let isToday = day == calendar.today
    let sorted = tasks.sorted {
      (calendar.clock.span(of: $0)?.time(on: day)?.minutes ?? -1, $0.created, $0.id) < (calendar.clock.span(of: $1)?.time(on: day)?.minutes ?? -1, $1.created, $1.id)
    }
    let room = max(1, Int((height - 40) / 26))
    let shown = calendar.view == .month ? min(3, sorted.count) : sorted.count > room ? room - 1 : sorted.count
    VStack(alignment: .leading, spacing: 3) {
      Button { calendar.openDay(day) } label: {
        Hoverable { isHovered in
          Text("\(day.day)").font(.interface(size: 15, weight: .semibold)).monospacedDigit()
            .foregroundStyle(isToday ? Color.paper : isOutside ? .secondaryInk : .ink)
            .frame(minWidth: 28, minHeight: 28)
            .background(isToday ? Color.ink : isHovered ? .fill : .clear, in: .capsule)
            .contentShape(.capsule)
        }
      }
      .buttonStyle(.stashPlain).focusable(false)
      .accessibilityLabel(Day.format(day, "d MMMM") + (isToday ? ", today" : ""))
      ForEach(sorted.prefix(shown)) { DayChip(app: app, task: $0, day: day) }
      if shown < sorted.count {
        Button("\(sorted.count - shown) more") { calendar.openDay(day) }.buttonStyle(.stashPlain).focusable(false)
          .font(.interface(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk).padding(.leading, 8).frame(height: 23)
      }
    }
    .padding(5)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .frame(height: height, alignment: .topLeading)
    .background { AllDayTarget(app: app, day: day, drop: .day(day)) }
    .overlay(alignment: .bottom) { Color.line.frame(height: 1).allowsHitTesting(false) }
    .overlay(alignment: .trailing) { Color.line.frame(width: 1).allowsHitTesting(false) }
    .modifier(SlotPopover(app: app, slot: .init(day: day, minute: nil)))
  }
}

// MARK: Beside the calendar

/// A small month to jump with, and the tasks that still need a time.
private struct Tray: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let days: [Day]
  @Binding var showsFullMonth: Bool

  var body: some View {
    let tasks = app.library.unplanned(today: calendar.today)
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        MiniMonth(shown: days, expanded: $showsFullMonth).padding(.bottom, 18)
        HStack(spacing: 8) {
          SectionHeading(title: "Unscheduled", count: tasks.count, inPanel: true)
          Spacer(minLength: 0)
          TrayAddButton(app: app)
        }
        if tasks.isEmpty {
          Text("Everything has a time.").font(InterfaceType.message).foregroundStyle(Color.secondaryInk).padding(.vertical, 8)
        } else {
          Text(calendar.view == .day ? "Drag a task onto the day." : calendar.view == .week ? "Drag a task onto the week." : "Drag a task onto the calendar.")
            .font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).padding(.bottom, 8)
          LazyVStack(spacing: 0) {
            ForEach(tasks) { task in
              TrayRow(app: app, task: task)
                .overlay(alignment: .bottom) {
                  if task.id != tasks.last?.id { Color.line.frame(height: 1).padding(.leading, 36).allowsHitTesting(false) }
                }
            }
          }
        }
      }
      .padding(16)
    }
  }
}

private struct TrayAddButton: View {
  let app: AppModel
  @State private var isOpen = false
  @State private var composer: Composer

  init(app: AppModel) {
    self.app = app
    _composer = State(initialValue: app.composer())
  }

  var body: some View {
    Button { isOpen = true } label: {
      Hoverable { hovered in
        Icon("plus", size: 16).frame(width: 30, height: 30)
          .background(hovered || isOpen ? Color.strongFill : .fill, in: .circle)
          .contentShape(.circle)
      }
    }
    .buttonStyle(.stashPlain)
    .help("Add to Inbox").accessibilityLabel("Add to Inbox")
    .popover(isPresented: $isOpen, arrowEdge: .bottom) {
      ComposerBox(
        composer: composer, library: app.library, placeholder: "Add to Inbox", floatsLists: false,
        action: ("Add task", "arrow-up"), submit: submit, cancel: cancel
      )
      .foregroundStyle(Color.ink)
      .frame(width: 380)
      .background(Color.raised)
      .onExitCommand(perform: cancel)
    }
    .onChange(of: app.preferences.newTasks) { composer.refresh() }
    .onChange(of: app.calendar.clock) { composer.follow(app.calendar.clock) }
  }

  private func submit() {
    guard let task = composer.submit() else { return }
    isOpen = false
    app.add(task)
  }

  private func cancel() {
    composer.reset()
    isOpen = false
  }
}

private struct TrayRow: View {
  @Environment(CalendarModel.self) private var calendar
  @Environment(\.colorScheme) private var scheme
  let app: AppModel
  let task: TaskItem
  var body: some View {
    Hoverable { isHovered in
      HStack(alignment: .top, spacing: 0) {
        Button { app.toggle(task) } label: { TaskCheck(task: task) }.buttonStyle(.stashPlain).focusable(false)
          .accessibilityLabel("Mark “\(task.title)” done")
        VStack(alignment: .leading, spacing: 2) {
          Text(task.title).font(.interface(size: 14, weight: .medium)).lineLimit(2).help(task.title)
          let project = app.library.project(task.projectID)
          if task.due != nil || project != nil {
            HStack(spacing: 8) {
              if task.due != nil {
                Text(task.when(calendar.today)).foregroundStyle(task.isOverdue(calendar.today) ? Color.late : .secondaryInk)
                  .layoutPriority(1)
              }
              if let project {
                HStack(spacing: 5) {
                  Circle().fill(project.tint.waves[scheme == .dark ? 0 : 1]).frame(width: 7, height: 7)
                  Text(project.name).help(project.name)
                }
              }
            }
            .font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10).padding(.bottom, 8).padding(.trailing, 4)
      }
      .frame(maxWidth: .infinity, minHeight: 42)
      .background(isHovered ? Color.fill : .clear, in: .rect(cornerRadius: CornerRadius.listRow))
    }
    .modifier(DragDimming(app: app, id: task.id))
    .contentShape(.rect)
    .onTapGesture { app.selectTask(task.id) }
    .modifier(CalendarDraggable(app: app, task: task) { _ in .tray })
    .contextMenu { TaskItems(app: app, task: task) }
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: "Show details") { app.selectTask(task.id) }
  }
}

private struct MiniMonth: View {
  @Environment(CalendarModel.self) private var calendar
  let shown: [Day]
  @Binding var expanded: Bool

  var body: some View {
    let month = calendar.view == .month ? calendar.date : shown[0]
    let start = expanded ? month.firstOfMonth : calendar.date
    let days = start.startOfWeek(calendar.options.firstWeekday).following(expanded ? 42 : 7)
    VStack(alignment: .leading, spacing: 8) {
      Button { expanded.toggle() } label: {
        HStack(spacing: 6) {
          Text(Day.format(month, "MMMM yyyy")).font(.interface(size: 16, weight: .bold))
          Icon(expanded ? "chevron-down" : "chevron-right", size: 14).foregroundStyle(Color.secondaryInk)
        }
        .frame(height: 24).contentShape(.rect)
      }
      .buttonStyle(.stashPlain)
      .accessibilityAddTraits(.isHeader)
      .accessibilityValue(expanded ? "Expanded" : "Collapsed")
      .help(expanded ? "Show only the selected week" : "Show the full month")
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
        ForEach(days.prefix(7), id: \.weekday) { day in
          Text(Day.format(day, "EEEEE")).font(InterfaceType.weekday).foregroundStyle(Color.secondaryInk).frame(height: 24).accessibilityHidden(true)
        }
        ForEach(days, id: \.self) { day in
          let isToday = day == calendar.today, isShown = [.week, .days].contains(calendar.view) && shown.contains(day)
          Button { if [.week, .days].contains(calendar.view) { calendar.date = day } else { calendar.openDay(day) } } label: {
            Hoverable { isHovered in
              Text("\(day.day)").font(InterfaceType.calendarDay(emphasized: isToday)).monospacedDigit()
                .foregroundStyle(isToday ? Color.paper : day.month == month.month ? .ink : .secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background { if isToday { Circle().fill(Color.ink) } else if isHovered { Circle().fill(Color.strongFill) } }
                .background(isShown ? Color.fill : .clear)
                .contentShape(.rect)
            }
          }
          .buttonStyle(.stashPlain).focusable(false)
          .accessibilityLabel(Day.format(day, "d MMMM"))
        }
      }
    }
  }
}
