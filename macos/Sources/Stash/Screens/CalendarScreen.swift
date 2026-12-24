import StashEditor
import StashModel
import SwiftUI

struct CalendarScreen: View {
  let app: AppModel
  @State private var width: CGFloat = 1240
  @State private var keys: KeyMonitor?

  var body: some View {
    let calendar = app.calendar
    let days = calendar.days
    let tasks = CalendarLayout.entries(app.library.tasks, days: days, showsDone: calendar.options.showsDone)
    let selected = app.library.task(app.selectedTaskID)
    let wide = width >= 1060
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        CalendarHeader(app: app)
        switch calendar.view {
        case .month, .weeks: MonthGrid(app: app, days: days, tasks: tasks)
        case .day, .week, .days: HourGrid(app: app, days: days, tasks: tasks)
        case .agenda: CalendarAgenda(app: app, days: days, tasks: tasks)
        case .year: CalendarYear(app: app, tasks: tasks)
        }
      }
      .frame(maxWidth: .infinity)
      if wide, selected != nil {
        Color.clear.frame(width: TaskPanel.width)
      } else if wide, calendar.view != .agenda, calendar.view != .year, days.count <= 7 || calendar.view != .days {
        Divider().overlay(Color.line)
        Tray(app: app, days: days).frame(width: 276)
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
    .onChange(of: calendar.options) { calendar.slot = nil }
    .onChange(of: calendar.date) { calendar.slot = nil }
    .onAppear { keys = KeyMonitor(app.useCalendarKey) }
    .onDisappear {
      keys = nil
      calendar.slot = nil
      calendar.drag.cancel()
      _ = calendar.drag.finish()
      calendar.drag.scrollTo = { _ in }
    }
  }
}

private struct CalendarHeader: View {
  let app: AppModel
  @State private var showsOptions = false
  @State private var showsDate = false
  @State private var compact = false

  var body: some View {
    let calendar = app.calendar
    HStack(spacing: 12) {
      Button {
        showsDate = true
      } label: {
        HStack(spacing: 5) {
          Text(calendar.title).font(.system(size: 28, weight: .heavy)).tracking(-0.6)
            .lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
          Icon("chevron-down", size: 15).foregroundStyle(Color.secondaryInk)
        }.contentShape(.rect)
      }
      .buttonStyle(.plain).help("Go to date")
      .accessibilityLabel("Go to date, " + calendar.title)
      .popover(isPresented: $showsDate, arrowEdge: .bottom) {
        DayChooser(selected: calendar.date, today: app.today) {
          calendar.reveal($0)
          showsDate = false
        }
        .foregroundStyle(Color.ink).frame(width: 292).padding(16).background(Color.raised)
      }
      Spacer(minLength: 0)
      CalendarViewPicker(calendar: calendar, compact: compact)
      Button("Today") { calendar.reveal(app.today) }.buttonStyle(BlockButtonStyle()).focusable(false).fixedSize()
      HStack(spacing: 0) {
        IconButton(title: "Earlier", symbol: "chevron-left") { calendar.move(by: -1) }
        IconButton(title: "Later", symbol: "chevron-right") { calendar.move(by: 1) }
        IconButton(title: "View options", symbol: "ellipsis") { showsOptions = true }
          .popover(isPresented: $showsOptions, arrowEdge: .bottom) { CalendarOptions(calendar: calendar) }
      }
    }
    .onGeometryChange(for: Bool.self) { $0.size.width < 740 } action: { compact = $0 }
    .modifier(SlotPopover(app: app, slot: .init(day: calendar.date, minute: nil, fromHeader: true)))
    .padding(.leading, 24).padding(.trailing, 20).padding(.top, 16).padding(.bottom, 10)
  }
}

struct CalendarOptions: View {
  @Bindable var calendar: CalendarModel
  var body: some View {
    VStack(spacing: 8) {
      row("Week starts on") { WeekStartTabs(options: $calendar.options) }
      row("Hour height") { Tabs("Hour height", selection: $calendar.options.hourHeight, [40: "S", 54: "M", 72: "L"], isRaised: true) }
      row("Completed tasks") { Toggle("Completed tasks", isOn: $calendar.options.showsDone).toggleStyle(SwitchStyle()) }
    }
    .font(.system(size: 14))
    .foregroundStyle(Color.ink)
    .padding(16)
    .frame(width: 324)
    .background(Color.raised)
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
  let app: AppModel
  var body: some View {
    let drag = app.calendar.drag
    if let task = drag.task, !drag.isResizing {
      let isOnHours = if case .time = drag.drop { true } else { false }
      if !isOnHours {
        let label = drag.preview.map { preview in
          let work = preview.work != task.work ? preview.work?.label(app.today) : nil
          return "\(task.title), \(work ?? preview.when(app.today))"
        }
        Text(label ?? task.title)
          .font(.system(size: 14, weight: .semibold)).lineLimit(1).foregroundStyle(Color.paper)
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

private let hourLabelWidth: CGFloat = 52

private struct HourGrid: View {
  let app: AppModel
  let days: [Day]
  let tasks: [Day: [TaskItem]]
  @State private var position = ScrollPosition()
  /// Room a scroll bar takes, so the row above lines up.
  @State private var barWidth: CGFloat = 0

  var body: some View {
    let calendar = app.calendar, drag = calendar.drag, hour = CGFloat(calendar.options.hourHeight)
    VStack(spacing: 0) {
      AllDayStrip(app: app, days: days, bars: CalendarLayout.allDayBars(tasks, days: days))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CalendarDrag.space)) } action: { drag.allDayArea = $0 }
        .padding(.leading, hourLabelWidth).padding(.trailing, barWidth)
      Divider().overlay(Color.line)
      StashScrollView {
        TimelineView(.everyMinute) { context in
          let parts = Calendar.current.dateComponents([.hour, .minute], from: context.date)
          let now = parts.hour! * 60 + parts.minute!
          HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
              ForEach(0..<24, id: \.self) { index in
                Text(index == 0 ? "" : "\(index):00").font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.secondaryInk)
                  .padding(.trailing, 10).offset(y: -8)
                  .frame(width: hourLabelWidth, height: hour, alignment: .topTrailing)
              }
            }
            .accessibilityHidden(true)
            HStack(spacing: 0) {
              ForEach(days, id: \.self) { day in
                let own = tasks[day] ?? []
                DayColumn(
                  app: app, day: day, blocks: CalendarLayout.blocks(own, on: day, minimumMinutes: Int((20 / hour * 60).rounded(.up))),
                  hour: hour, now: now)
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
    .padding(.leading, 24)
    .onAppear {
      drag.monthArea = .null
      drag.scrollTo = { [position = $position] in position.wrappedValue.scrollTo(y: $0) }
    }
    .onChange(of: calendar.revealRequest, initial: true) {
      let parts = Calendar.current.dateComponents([.hour], from: Date())
      // Today opens near the current time, other days in the morning.
      let first = days.contains(app.today) ? max(0, CGFloat(parts.hour!) - 2.5) : 7.5
      position.scrollTo(y: first * hour)
    }
    .onChange(of: days, initial: true) { drag.days = days }
    .onChange(of: hour, initial: true) { old, new in
      // Changing density should keep the time at the top of the window in view.
      if old != new, !drag.hoursArea.isNull, !drag.hoursInSight.isNull {
        let top = drag.hoursInSight.minY - drag.hoursArea.minY
        position.scrollTo(y: max(0, top * new / old))
      }
      drag.hourHeight = new
    }
    .onDisappear { (drag.allDayArea, drag.hoursArea, drag.hoursInSight) = (.null, .null, .null) }
  }
}

/// Dates stay fixed while crowded all-day rows scroll together. Each span uses
/// the same column width as the hours below, including across a week boundary.
private struct AllDayStrip: View {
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
    let isToday = day == app.today
    let layout = compact ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 6))
    return Button { app.calendar.openDay(day) } label: {
      layout {
        Text(Day.format(day, compact ? "EEEEE" : "EEE")).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk)
        Text("\(day.day)").font(.system(size: 19, weight: .bold)).monospacedDigit().foregroundStyle(isToday ? Color.paper : .ink)
          .frame(minWidth: 32, minHeight: 30).background(isToday ? Color.ink : .clear, in: .capsule)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain).focusable(false)
    .padding(.leading, compact ? 0 : 6).padding(.top, 4)
    .accessibilityLabel(Day.format(day, "EEEE d MMMM") + (isToday ? ", today" : ""))
  }
}

private struct AllDayTarget: View {
  let app: AppModel
  let day: Day
  let drop: CalendarDrop
  var body: some View {
    let drag = app.calendar.drag
    let range = drag.selection?.range ?? app.calendar.slot?.range ?? drag.landingWork
    let selected = drag.drop == drop || (range?.start == nil && range?.covers(day) == true)
    Color.clear.overlay {
      if selected {
        RoundedRectangle(cornerRadius: 8).fill(Color.accent.opacity(0.12)).strokeBorder(Color.accent, lineWidth: 2)
      }
    }
    .contentShape(.rect)
    .onTapGesture { app.calendar.slot = .init(day: day, minute: nil) }
    .modifier(CalendarSelectionGesture(calendar: app.calendar, day: day))
  }
}

/// A task on one line: without a time, or in a month.
private struct DayChip: View {
  let app: AppModel
  let task: TaskItem
  let day: Day
  var spanEnd: Day?
  var body: some View {
    let tint = app.tint(of: task), isOn = app.selectedTaskID == task.id
    // Only a missed date is red. A missed time is just past.
    let time = task.calendarTime(on: day)
    let isLate = time == nil && day == task.due && task.isOverdue(app.today)
    let detail = task.work.flatMap { $0.covers(day) ? $0.label(app.today) : nil } ?? task.when(app.today)
    HStack(spacing: 5) {
      if let time { Text(time.label).fontWeight(.regular).monospacedDigit() }
      if let work = task.work, !work.covers(day) { Icon("flag", size: 12) }
      Text(task.title).strikethrough(task.isDone).truncationMode(.tail)
      Spacer(minLength: 0)
    }
    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
    .foregroundStyle(isOn ? .white : isLate ? Color.late : tint.blockInk)
    .padding(.horizontal, 8)
    .frame(height: 23)
    .background(isOn ? tint.waves[1] : isLate ? Color.late.opacity(0.13) : tint.blockFill, in: .rect(cornerRadius: 7))
    .opacity(task.isDone || time != nil && day < app.today ? 0.55 : 1)
    .modifier(DragDimming(app: app, id: task.id))
    .contentShape(.rect)
    .onTapGesture { app.selectTask(task.id) }
    .modifier(CalendarDraggable(app: app, task: task) { value in
      let drag = app.calendar.drag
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
      .pointerStyle(.frameResize(position: edge == .start ? .leading : .trailing))
      .modifier(CalendarDraggable(app: app, task: task) { _ in .resize(edge) })
      .onTapGesture { app.selectTask(task.id) }
  }
}
private struct DragDimming: ViewModifier {
  let app: AppModel
  let id: String
  func body(content: Content) -> some View { content.opacity(app.calendar.drag.task?.id == id ? 0.35 : 1) }
}

private struct DayColumn: View {
  let app: AppModel
  let day: Day
  let blocks: [TimeBlock]
  let hour: CGFloat
  let now: Int
  @State private var hovered: String?

  var body: some View {
    GeometryReader { proxy in
      let width = proxy.size.width
      ZStack(alignment: .topLeading) {
        Canvas { context, size in
          var lines = Path()
          for index in 0..<24 { lines.addRect(CGRect(x: 0, y: CGFloat(index) * hour, width: size.width, height: 1)) }
          lines.addRect(CGRect(x: 0, y: 0, width: 1, height: size.height))
          context.fill(lines, with: .color(.line))
        }
        .contentShape(.rect)
        .onTapGesture { point in app.calendar.slot = .init(day: day, minute: Int(point.y / hour * 2) * 30) }
        .modifier(CalendarSelectionGesture(calendar: app.calendar, day: day, timed: true))
        .accessibilityElement()
        .accessibilityLabel("Add a task on \(Day.format(day, "EEEE d MMMM"))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
          // The first hour in sight, so the box has something to point at.
          let first = app.calendar.drag.minute(at: app.calendar.drag.hoursInSight.minY + 12)
          app.calendar.slot = .init(day: day, minute: min(23 * 60, max(9 * 60, Int((first / 60).rounded(.up)) * 60)))
        }
        ForEach(blocks) { block in
          let lane = (width - 3) / CGFloat(block.lanes)
          let x = CGFloat(block.lane) * lane
          let height = max(1, CGFloat(block.end - block.start) / 60 * hour - 1)
          let expanded = hovered == block.id && block.lanes > 1 && app.calendar.drag.task == nil
          BlockView(app: app, block: block, hour: hour, width: lane - 2, isPast: block.isPast(app.today, minute: now))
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
            .offset(x: 2 + x, y: CGFloat(block.start) / 60 * hour)
            .zIndex(expanded ? 1 : 0)
        }
        if day == app.today {
          Rectangle().fill(Color.accent).frame(height: 2)
            .overlay(alignment: .leading) { Circle().fill(Color.accent).frame(width: 10, height: 10).offset(x: -5) }
            .offset(y: CGFloat(now) / 60 * hour - 1)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        LandingBlock(app: app, day: day, hour: hour, width: width)
          .zIndex(2)
        SelectionBand(app: app, day: day, hour: hour, width: width)
          .zIndex(2)
      }
    }
    .frame(height: hour * 24)
  }
}

private struct SelectionBand: View {
  let app: AppModel
  let day: Day
  let hour: CGFloat
  let width: CGFloat

  var body: some View {
    if let slot = app.calendar.drag.selection ?? app.calendar.slot, let minute = slot.minute {
      if let range = slot.range, range.covers(day), case .timed(let start, let end?, _) = range.period {
        let from = day == range.first ? Clock(start)!.minutes : 0
        let until = day == Day(end) ? Clock(end)!.minutes : 1440
        band(from: from, until: until)
      } else if slot.day == day, slot.range == nil {
        band(from: minute, until: minute + 30)
      }
      if slot.day == day, app.calendar.slot != nil {
        Color.clear.frame(width: max(0, width - 5), height: hour / 4)
          .modifier(SlotPopover(app: app, slot: slot))
          .offset(x: 2, y: CGFloat(minute) / 60 * hour).allowsHitTesting(false)
      }
    }
  }

  private func band(from: Int, until: Int) -> some View {
    let height = CGFloat(until - from) / 60 * hour
    return RoundedRectangle(cornerRadius: min(9, height / 3))
      .fill(Color.accent.opacity(0.14)).strokeBorder(Color.accent, lineWidth: 2)
      .frame(width: max(0, width - 5), height: max(2, height - 1))
      .offset(x: 2, y: CGFloat(from) / 60 * hour)
      .allowsHitTesting(false)
  }
}

/// Where the dragged task would land.
private struct LandingBlock: View {
  let app: AppModel
  let day: Day
  let hour: CGFloat
  let width: CGFloat
  var body: some View {
    if let task = app.calendar.drag.landingTime,
      let block = CalendarLayout.blocks([task], on: day, minimumMinutes: Int((20 / hour * 60).rounded(.up))).first
    {
      BlockLabel(block: block, height: CGFloat(block.end - block.start) / 60 * hour, width: width - 5)
        .foregroundStyle(app.tint(of: task).blockInk)
        .frame(width: max(0, width - 5), height: max(1, CGFloat(block.end - block.start) / 60 * hour - 1), alignment: .topLeading)
        .background(app.tint(of: task).blockFill, in: .rect(cornerRadius: 9))
        .clipShape(.rect(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(app.tint(of: task).waves[1], lineWidth: 2))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .offset(x: 2, y: CGFloat(block.start) / 60 * hour)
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
    .font(.system(size: 13))
    .padding(.horizontal, width < 60 ? 3 : width < 90 ? 5 : 8)
    .padding(.top, isShort ? max(0, (min(height, 27) - 17) / 2 - 0.5) : 5)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

private struct BlockView: View {
  let app: AppModel
  let block: TimeBlock
  let hour: CGFloat
  let width: CGFloat
  let isPast: Bool

  var body: some View {
    let task = block.task, tint = app.tint(of: task), isOn = app.selectedTaskID == task.id
    Hoverable { isHovered in
      BlockLabel(block: block, height: CGFloat(block.end - block.start) / 60 * hour, width: width)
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
        .block(block, grab: app.calendar.drag.minute(at: value.startLocation.y) - Double(block.start))
      }
    )
    .overlay(alignment: .top) { if block.startsHere { edge(.start) } }
    .overlay(alignment: .bottom) { if block.endsHere { edge(.end) } }
    .contextMenu { TaskItems(app: app, task: task) }
    .help("\(task.title), \(task.work?.label(app.today) ?? task.when(app.today))")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(task.title), \(task.work?.label(app.today) ?? task.when(app.today))\(task.isDone ? ", done" : "")")
    .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { app.selectTask(task.id) }
    .accessibilityAction(named: "Move 15 minutes earlier") { shift(-15) }
    .accessibilityAction(named: "Move 15 minutes later") { shift(15) }
  }
  private func edge(_ edge: CalendarWork.Edge) -> some View {
    let height = CGFloat(block.end - block.start) / 60 * hour
    return Color.clear.frame(height: min(7, height / 4)).contentShape(.rect)
      .pointerStyle(.frameResize(position: edge == .start ? .top : .bottom))
      .modifier(CalendarDraggable(app: app, task: block.task) { _ in .resize(edge) })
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
  let app: AppModel
  let slot: CalendarModel.Slot
  private var presented: Bool {
    guard let current = app.calendar.slot else { return false }
    return current.day == slot.day && current.minute == slot.minute && current.fromHeader == slot.fromHeader
  }
  func body(content: Content) -> some View {
    content.popover(
      isPresented: Binding(get: { presented }, set: { if !$0, presented { app.calendar.slot = nil } }),
      arrowEdge: slot.fromHeader ? .bottom : .trailing
    ) { SlotForm(app: app, slot: app.calendar.slot ?? slot) }
  }
}
private struct SlotForm: View {
  let app: AppModel
  @State private var composer: Composer
  init(app: AppModel, slot: CalendarModel.Slot) {
    self.app = app
    _composer = State(initialValue: app.composer(.init(schedule: (slot.day, slot.minute.flatMap { Clock(minutes: $0) }), calendarRange: slot.range)))
  }
  var body: some View {
    ComposerBox(
      composer: composer, library: app.library, placeholder: "What’s the plan?", floatsLists: false, action: ("Add task", "arrow-up"),
      submit: submit, cancel: { app.calendar.slot = nil }
    )
    .foregroundStyle(Color.ink)
    .frame(width: 440)
    .background(Color.raised)
  }
  private func submit() {
    guard let task = composer.submit() else { return }
    app.calendar.slot = nil
    app.add(task)
  }
}

// MARK: Month

private struct MonthGrid: View {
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
    let drag = app.calendar.drag
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        ForEach(days.prefix(7), id: \.self) { day in
          Text(Day.format(day, "EEE")).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk)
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
                  MonthCell(app: app, day: day, isOutside: app.calendar.view == .month && day.month != app.calendar.date.month, tasks: tasks[day] ?? [], height: heights[row])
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
        .onChange(of: app.calendar.revealRequest, initial: true) {
          guard let index = days.firstIndex(of: app.calendar.date) else { return }
          let bottom = heights.prefix(index / 7 + 1).reduce(0, +)
          position.scrollTo(y: max(0, bottom - proxy.size.height))
        }
      }
    }
    .padding(.leading, 24)
    .onAppear { drag.scrollTo = { [position = $position] in position.wrappedValue.scrollTo(y: $0) } }
    .onChange(of: days, initial: true) { drag.days = days }
    .onDisappear { (drag.monthArea, drag.monthInSight) = (.null, .null) }
  }
}

private struct MonthCell: View {
  let app: AppModel
  let day: Day
  let isOutside: Bool
  let tasks: [TaskItem]
  let height: CGFloat

  var body: some View {
    let isToday = day == app.today
    let sorted = tasks.sorted {
      ($0.calendarTime(on: day)?.minutes ?? -1, $0.created, $0.id) < ($1.calendarTime(on: day)?.minutes ?? -1, $1.created, $1.id)
    }
    let room = max(1, Int((height - 40) / 26))
    let shown = app.calendar.view == .month ? min(3, sorted.count) : sorted.count > room ? room - 1 : sorted.count
    VStack(alignment: .leading, spacing: 3) {
      Button { app.calendar.openDay(day) } label: {
        Hoverable { isHovered in
          Text("\(day.day)").font(.system(size: 15, weight: .semibold)).monospacedDigit()
            .foregroundStyle(isToday ? Color.paper : isOutside ? .secondaryInk : .ink)
            .frame(minWidth: 28, minHeight: 28)
            .background(isToday ? Color.ink : isHovered ? .fill : .clear, in: .capsule)
            .contentShape(.capsule)
        }
      }
      .buttonStyle(.plain).focusable(false)
      .accessibilityLabel(Day.format(day, "d MMMM") + (isToday ? ", today" : ""))
      ForEach(sorted.prefix(shown)) { DayChip(app: app, task: $0, day: day) }
      if shown < sorted.count {
        Button("\(sorted.count - shown) more") { app.calendar.openDay(day) }.buttonStyle(.plain).focusable(false)
          .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk).padding(.leading, 8).frame(height: 23)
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
  let app: AppModel
  let days: [Day]

  var body: some View {
    let tasks = app.library.unplanned(today: app.today)
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        MiniMonth(app: app, shown: days).padding(.bottom, 22)
        SectionHeading(title: "Find a time for", count: tasks.count)
        Text(app.calendar.view == .day ? "Drag a task onto the day." : app.calendar.view == .week ? "Drag a task onto the week." : "Drag a task onto the calendar.").font(.system(size: 14)).foregroundStyle(Color.secondaryInk).padding(.top, 2)
        AddTaskField(app, "Add to Inbox", outlined: true).padding(.vertical, 12).zIndex(1)
        LazyVStack(spacing: 6) { ForEach(tasks) { TrayRow(app: app, task: $0) } }
        if tasks.isEmpty {
          Text("Everything has a time.").font(.system(size: 15)).foregroundStyle(Color.secondaryInk).padding(.vertical, 8)
        }
      }
      .padding(16)
    }
  }
}

private struct TrayRow: View {
  let app: AppModel
  let task: TaskItem
  var body: some View {
    Hoverable { isHovered in
      HStack(spacing: 2) {
        Button { app.toggle(task) } label: { Checkbox(isDone: task.isDone, priority: task.priority) }.buttonStyle(.plain).focusable(false)
          .accessibilityLabel("Mark “\(task.title)” done")
        VStack(alignment: .leading, spacing: 1) {
          Text(task.title).font(.system(size: 14, weight: .medium)).lineLimit(1).help(task.title)
          if task.due != nil { Text(task.when(app.today)).font(.system(size: 13)).foregroundStyle(task.isOverdue(app.today) ? Color.late : .secondaryInk) }
        }
        Spacer(minLength: 6)
        if let project = app.library.project(task.projectID) { Badge(title: project.name, tint: project.tint, maxWidth: 78) }
      }
      .padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 4)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(isHovered ? Color.strongFill : .fill, in: .rect(cornerRadius: 10))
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
  let app: AppModel
  let shown: [Day]
  var body: some View {
    let calendar = app.calendar
    let month = calendar.view == .month ? calendar.date : shown[0]
    let days = month.firstOfMonth.startOfWeek(calendar.options.firstWeekday).following(42)
    VStack(alignment: .leading, spacing: 8) {
      Text(Day.format(month, "MMMM yyyy")).font(.system(size: 16, weight: .bold)).accessibilityAddTraits(.isHeader)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
        ForEach(days.prefix(7), id: \.weekday) { day in
          Text(Day.format(day, "EEEEE")).font(.system(size: 12)).foregroundStyle(Color.secondaryInk).frame(height: 24).accessibilityHidden(true)
        }
        ForEach(days, id: \.self) { day in
          let isToday = day == app.today, isShown = [.week, .days].contains(calendar.view) && shown.contains(day)
          Button { if [.week, .days].contains(calendar.view) { calendar.date = day } else { calendar.openDay(day) } } label: {
            Hoverable { isHovered in
              Text("\(day.day)").font(.system(size: 14, weight: isToday ? .bold : .regular)).monospacedDigit()
                .foregroundStyle(isToday ? Color.paper : day.month == month.month ? .ink : .secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background { if isToday { Circle().fill(Color.ink) } else if isHovered { Circle().fill(Color.strongFill) } }
                .background(isShown ? Color.fill : .clear)
                .contentShape(.rect)
            }
          }
          .buttonStyle(.plain).focusable(false)
          .accessibilityLabel(Day.format(day, "d MMMM"))
        }
      }
    }
  }
}
