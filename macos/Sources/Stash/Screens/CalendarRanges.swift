import StashModel
import SwiftUI

struct CalendarViewPicker: View {
  @Bindable var calendar: CalendarModel
  var compact = false

  private var label: String {
    switch calendar.view {
    case .days: "\(calendar.dayCount) days"
    case .weeks: "\(calendar.weekCount) weeks"
    default: calendar.view.label
    }
  }

  var body: some View {
    let quick = !compact && [.day, .week, .month].contains(calendar.view)
    HStack(spacing: 0) {
      if quick {
        Tabs("Calendar view", selection: $calendar.view, [.day: "Day", .week: "Week", .month: "Month"])
      }
      menu(quick: quick)
    }
    .background(quick ? Color.fill : .clear, in: .rect(cornerRadius: 10))
    .fixedSize()
  }

  private func menu(quick: Bool) -> some View {
    Dropdown(width: 190) {
      let modes: [CalendarView] = [.day, .week, .month, .year, .agenda]
      return modes.map { mode in
        MenuChoice(mode.label, mode == .agenda ? "list" : "calendar-days", selected: calendar.view == mode) { calendar.view = mode }
      } + [
        .group("Multiple days", "calendar-days") {
          (2...14).map { count in
            MenuChoice("\(count) days", "calendar-days", selected: calendar.view == .days && calendar.dayCount == count) {
              calendar.dayCount = count
              calendar.view = .days
            }
          }
        },
        .group("Multiple weeks", "calendar-days") {
          (2...8).map { count in
            MenuChoice("\(count) weeks", "calendar-days", selected: calendar.view == .weeks && calendar.weekCount == count) {
              calendar.weekCount = count
              calendar.view = .weeks
            }
          }
        },
      ]
    } label: {
      if quick {
        Hoverable { over in
          Icon("chevron-down", size: 14).foregroundStyle(over ? Color.ink : .secondaryInk)
            .frame(width: 28, height: 30)
            .background(over ? Color.strongFill : .clear, in: .rect(cornerRadius: 8))
            .padding(.trailing, 3).contentShape(.rect)
        }
      } else { MenuPill(title: label) }
    }
    .help("All calendar views")
    .accessibilityLabel("Calendar view, \(label)")
  }
}

struct CalendarAgenda: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let days: [Day]
  let tasks: [Day: [TaskItem]]

  private func rows(_ day: Day) -> [TaskItem] {
    (tasks[day] ?? []).filter { task in
      if let work = calendar.clock.span(of: task), work.covers(day) { return day == max(days[0], work.first) }
      return day == task.due || day == days.first
    }.sorted {
      (calendar.clock.span(of: $0)?.time(on: day)?.minutes ?? -1, $0.title, $0.id) < (calendar.clock.span(of: $1)?.time(on: day)?.minutes ?? -1, $1.title, $1.id)
    }
  }

  var body: some View {
    StashScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        if tasks.isEmpty { EmptyMessage(title: "Nothing planned", message: "No tasks in these 30 days.") }
        ForEach(days, id: \.self) { day in
          let items = rows(day)
          if !items.isEmpty {
            Button { calendar.openDay(day) } label: {
              Text(Day.format(day, "EEEE d MMMM") + (day == calendar.today ? " · Today" : ""))
                .font(.interface(size: 17, weight: .bold)).foregroundStyle(day == calendar.today ? Color.accent : .ink)
            }
            .buttonStyle(.stashPlain).focusable(false).padding(.top, 18).padding(.bottom, 8)
            Divider().overlay(Color.line)
            ForEach(items) { task in
              Hoverable { hovered in
                HStack(spacing: 8) {
                  Button { app.toggle(task) } label: { TaskCheck(task: task) }
                    .buttonStyle(.stashPlain).focusable(false).accessibilityLabel(task.isDone ? "Reopen \(task.title)" : "Complete \(task.title)")
                  Button { app.selectTask(task.id) } label: {
                    HStack(spacing: 12) {
                      Text(detail(task, day)).font(.interface(size: 13)).monospacedDigit().foregroundStyle(Color.secondaryInk)
                        .frame(width: 118, alignment: .leading)
                      Text(task.title).font(InterfaceType.listTitle).strikethrough(task.isDone).lineLimit(2)
                      Spacer(minLength: 0)
                      if !calendar.isSplit, let project = app.library.project(task.projectID) { Badge(title: project.name, tint: project.tint, maxWidth: 140) }
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                  }
                  .buttonStyle(.stashPlain).focusable(false)
                }
                .padding(.trailing, 10)
                .background(app.selectedTaskID == task.id ? Color.strongFill : hovered ? .fill : .clear, in: .rect(cornerRadius: CornerRadius.listRow))
              }
              .contextMenu { TaskItems(app: app, task: task) }
            }
          }
        }
      }
      .padding(.horizontal, 24).padding(.bottom, 24)
    }
    .id(calendar.revealRequest)
    .id(days.first)
  }

  private func detail(_ task: TaskItem, _ day: Day) -> String {
    guard let span = calendar.clock.span(of: task) else { return "All day" }
    if !span.covers(day) { return "Deadline" }
    if span.last > day { return "Until \(Day.format(span.last, "d MMM"))" }
    guard let time = span.time(on: day) else { return "All day" }
    return time.label + (span.until.map { " to \($0.label)" } ?? "")
  }
}

struct CalendarYear: View {
  @Environment(CalendarModel.self) private var calendar
  let app: AppModel
  let tasks: [Day: [TaskItem]]

  var body: some View {
    GeometryReader { proxy in
      let columns = max(1, min(4, Int(proxy.size.width / 216)))
      ScrollViewReader { reader in
        StashScrollView {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: columns), alignment: .leading, spacing: 18) {
            ForEach(1...12, id: \.self) { month in
              monthGrid(Day(calendar.date.year, month, 1)!)
                .frame(height: 216, alignment: .top).id(month)
            }
          }
          .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .onChange(of: calendar.revealRequest) { reader.scrollTo(calendar.date.month) }
      }
    }
  }

  private func monthGrid(_ first: Day) -> some View {
    let days = CalendarView.month.days(around: first, firstWeekday: calendar.options.firstWeekday)
    return VStack(alignment: .leading, spacing: 6) {
      Button { calendar.date = first; calendar.view = .month } label: {
        Text(Day.format(first, "MMMM")).font(.interface(size: 16, weight: .bold)).padding(.leading, 5)
      }
      .buttonStyle(.stashPlain).focusable(false)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 1) {
        ForEach(days.prefix(7), id: \.weekday) { day in
          Text(Day.format(day, "EEEEE")).font(.interface(size: 12)).foregroundStyle(Color.secondaryInk).frame(height: 20).accessibilityHidden(true)
        }
        ForEach(days, id: \.self) { day in
          if day.month == first.month {
            let count = tasks[day]?.count ?? 0, today = day == calendar.today
            Button { calendar.openDay(day) } label: {
              Hoverable { hovered in
                Text("\(day.day)").font(.interface(size: 13, weight: count > 0 || today ? .bold : .regular)).monospacedDigit()
                  .foregroundStyle(today ? Color.paper : count > 0 ? .accent : .ink)
                  .frame(maxWidth: .infinity, minHeight: 25)
                  .background {
                    Circle().fill(today ? Color.ink : hovered ? .strongFill : count > 0 ? Color.accent.opacity(0.12) : .clear)
                  }
                  .contentShape(.rect)
              }
            }
            .buttonStyle(.stashPlain).focusable(false)
            .help("\(Day.format(day, "d MMMM")), \(count) \(count == 1 ? "task" : "tasks")")
            .accessibilityLabel("\(Day.format(day, "d MMMM")), \(count) tasks")
          } else { Color.clear.frame(height: 25) }
        }
      }
    }
  }
}
