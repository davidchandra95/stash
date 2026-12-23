import AppKit
import StashModel
import SwiftUI

/// Chooses a day, and a time and repeat for it. Closing it keeps the choice; only Escape drops it.
struct SchedulePicker: View {
  enum Page { case calendar, time, repeats }
  let original: Schedule
  let choose: (Schedule) -> Void
  @State private var schedule: Schedule
  @State private var page: Page
  @State private var month: Day
  @State private var isFinished = false
  @State private var keys: KeyMonitor?
  @Environment(\.dismiss) private var dismiss
  private let today = Day.today

  init(_ schedule: Schedule, page: Page = .calendar, choose: @escaping (Schedule) -> Void) {
    (original, self.choose) = (schedule, choose)
    _schedule = State(initialValue: schedule)
    _page = State(initialValue: page)
    _month = State(initialValue: (schedule.day ?? .today).firstOfMonth)
  }

  var body: some View {
    VStack(spacing: 0) {
      Group {
        switch page {
        case .calendar:
          VStack(spacing: 14) {
            presets
            MonthCalendar(month: $month, selected: schedule.day, today: today) { schedule.setDay($0) }
          }
        case .time: TimePage(schedule: $schedule, back: showCalendar, submit: finish)
        case .repeats: RepeatPage(schedule: $schedule, today: today, back: showCalendar)
        }
      }
      .frame(height: 340, alignment: .top)
      Divider().overlay(Color.line).padding(.vertical, 8)
      row("Time", "clock", .time, schedule.time.map { $0.label + (schedule.endTime.map { " to \($0.label)" } ?? "") }) { schedule.setTime(nil) }
      row("Repeat", "repeat", .repeats, schedule.repeats?.label) { schedule.setRepeat(nil) }
      HStack(spacing: 8) {
        Button {
          schedule = Schedule()
          finish()
        } label: { Text("Clear").frame(maxWidth: .infinity) }
        .buttonStyle(BlockButtonStyle(isRaised: true))
        .disabled(schedule == Schedule()).opacity(schedule == Schedule() ? 0.4 : 1)
        Button(action: finish) { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(BlockButtonStyle(isPrimary: true))
      }
      .focusable(false)
      .padding(.top, 12)
    }
    .foregroundStyle(Color.ink)
    .padding(16)
    .frame(width: 324)
    .background(Color.raised)
    .onAppear { keys = KeyMonitor(use) }
    .onDisappear {
      keys = nil
      if !isFinished { save() }
    }
  }
  private func showCalendar() { page = .calendar }
  private func save() {
    isFinished = true
    if schedule != original { choose(schedule) }
  }
  private func finish() {
    save()
    dismiss()
  }
  private func use(_ event: NSEvent) -> Bool {
    if event.keyCode == 53 {
      isFinished = true
      dismiss()
      return true
    }
    // Text fields use the other keys themselves.
    if page != .calendar || event.window?.firstResponder is NSText { return false }
    let steps: [UInt16: Int] = [123: -1, 124: 1, 125: 7, 126: -7]
    if let step = steps[event.keyCode] {
      guard let day = schedule.day.map({ $0.adding(days: step) }) ?? today else { return true }
      schedule.setDay(day)
      month = day.firstOfMonth
      return true
    }
    if event.keyCode == 36 || event.keyCode == 76 {
      finish()
      return true
    }
    return false
  }

  private var presets: some View {
    HStack(spacing: 6) {
      preset("Today", "sun.max", today)
      preset("Tomorrow", "sunrise", today.adding(days: 1))
      preset("Weekend", "beach.umbrella", today.adding(days: today.isoWeekday < 6 ? 6 - today.isoWeekday : 13 - today.isoWeekday))
      preset("Next week", "calendar", today.adding(days: 8 - today.isoWeekday))
    }
  }
  private func preset(_ title: String, _ symbol: String, _ day: Day?) -> some View {
    Button {
      guard let day else { return }
      schedule.setDay(day)
      finish()
    } label: {
      Hoverable { isHovered in
        VStack(spacing: 5) {
          Image(systemName: symbol).font(.system(size: 16, weight: .medium)).frame(height: 18)
          Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity).frame(height: 52)
        .background(isHovered ? Color.raisedHover : .raisedFill, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
      }
    }
    .buttonStyle(.plain).focusable(false)
    .help(day.map { Day.format($0, "EEEE d MMMM") } ?? "")
  }
  private func row(_ title: String, _ symbol: String, _ target: Page, _ value: String?, clear: @escaping () -> Void) -> some View {
    HStack(spacing: 0) {
      Button { page = page == target ? .calendar : target } label: {
        HStack(spacing: 10) {
          Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(value == nil ? Color.secondaryInk : .accent).frame(width: 18)
          Text(title).fixedSize()
          Spacer(minLength: 8)
          Text(value ?? "None").foregroundStyle(value == nil ? Color.secondaryInk : .accent).lineLimit(1)
          if value == nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondaryInk) }
        }
        .font(.system(size: 14, weight: .medium))
        .padding(.leading, 8).padding(.trailing, value == nil ? 10 : 2).frame(height: 36)
      }
      .buttonStyle(RowButtonStyle(isSelected: page == target, radius: 8, isRaised: true))
      .accessibilityLabel("\(title), \(value ?? "none")")
      if value != nil { SmallClear(title: "Remove \(title.lowercased())", action: clear) }
    }
    .focusable(false)
  }
}

/// Keys pressed while something is open, before anything else gets them.
@MainActor
final class KeyMonitor {
  nonisolated(unsafe) private var monitor: Any?
  init(_ use: @escaping @MainActor (NSEvent) -> Bool) {
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      MainActor.assumeIsolated { use(event) } ? nil : event
    }
  }
  deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

struct SmallClear: View {
  let title: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Hoverable { isHovered in
        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(isHovered ? Color.ink : .secondaryInk)
          .frame(width: 26, height: 28).contentShape(.rect)
      }
    }
    .buttonStyle(.plain).focusable(false).help(title).accessibilityLabel(title)
  }
}

/// A month of days to choose from.
struct MonthCalendar: View {
  @Binding var month: Day
  let selected: Day?
  var today = Day.today
  let choose: (Day) -> Void

  var body: some View {
    // Always six weeks, so nothing moves from month to month.
    let days = month.startOfWeek(1).following(42)
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Text(Day.format(month, "MMMM yyyy")).font(.system(size: 16, weight: .bold)).padding(.leading, 8)
          .accessibilityAddTraits(.isHeader)
        Spacer()
        arrow("Previous month", "chevron.left") { month.adding(months: -1) }
        arrow("This month", "circle") { today.firstOfMonth }
        arrow("Next month", "chevron.right") { month.adding(months: 1) }
      }
      .frame(height: 32)
      HStack(spacing: 0) {
        ForEach(TaskRepeat.weekdayNames, id: \.self) { name in
          Text(name.prefix(2)).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk).frame(maxWidth: .infinity)
        }
      }
      .frame(height: 26)
      .accessibilityHidden(true)
      ForEach(0..<6, id: \.self) { week in
        HStack(spacing: 0) {
          ForEach(days.dropFirst(week * 7).prefix(7), id: \.self) { day in cell(day) }
        }
      }
    }
  }
  private func arrow(_ title: String, _ symbol: String, _ target: @escaping () -> Day?) -> some View {
    Button { if let day = target() { month = day } } label: {
      Hoverable { isHovered in
        Image(systemName: symbol).font(.system(size: symbol == "circle" ? 9 : 13, weight: .bold)).foregroundStyle(Color.ink)
          .frame(width: 30, height: 30).background(isHovered ? Color.raisedFill : .clear, in: .circle).contentShape(.circle)
      }
    }
    .buttonStyle(.plain).focusable(false).help(title).accessibilityLabel(title)
  }
  private func cell(_ day: Day) -> some View {
    let isSelected = day == selected, isToday = day == today, isOutside = day.month != month.month
    return Button { choose(day) } label: {
      Hoverable { isHovered in
        Text("\(day.day)")
          .font(.system(size: 14, weight: isSelected || isToday ? .bold : .medium)).monospacedDigit()
          .foregroundStyle(isSelected ? Color.paper : isToday ? .accent : isOutside ? .secondaryInk.opacity(0.6) : .ink)
          .frame(width: 32, height: 32)
          .background(isSelected ? Color.accent : isHovered ? .raisedHover : isToday ? .accent.opacity(0.14) : .clear, in: .circle)
          .frame(maxWidth: .infinity).frame(height: 35)
          .contentShape(.rect)
      }
    }
    .buttonStyle(.plain).focusable(false)
    .accessibilityLabel(Day.format(day, "EEEE d MMMM yyyy") + (isToday ? ", today" : ""))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

private struct PageHeading: View {
  let title: String
  let back: () -> Void
  var body: some View {
    HStack(spacing: 4) {
      Button(action: back) {
        Hoverable { isHovered in
          Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ink)
            .frame(width: 30, height: 30).background(isHovered ? Color.raisedFill : .clear, in: .circle).contentShape(.circle)
        }
      }
      .buttonStyle(.plain).focusable(false).help("Back to the calendar").accessibilityLabel("Back to the calendar")
      Text(title).font(.system(size: 16, weight: .bold)).accessibilityAddTraits(.isHeader)
      Spacer()
    }
    .frame(height: 32)
  }
}

// MARK: Time

/// A start, and an end for tasks that take a while. Both can be typed or picked.
private struct TimePage: View {
  @Binding var schedule: Schedule
  let back: () -> Void
  let submit: () -> Void
  @State private var start = ""
  @State private var end = ""
  @State private var isEnd = false
  @State private var isTyping = false

  var body: some View {
    VStack(spacing: 10) {
      PageHeading(title: "Time", back: back)
      HStack(spacing: 8) {
        field("Start", $start, isEnd: false)
        Text("to").font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
        field("End", $end, isEnd: true).allowsHitTesting(schedule.time != nil).opacity(schedule.time == nil ? 0.5 : 1)
      }
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(choices, id: \.self) { time in choice(time) }
          }
        }
        .scrollIndicators(.never)
        .onAppear { scroller.scrollTo(shown, anchor: .center) }
        .onChange(of: isEnd) { scroller.scrollTo(shown, anchor: isEnd ? .top : .center) }
        .onChange(of: schedule) { if let time = isEnd ? schedule.endTime : schedule.time { scroller.scrollTo(nearest(time), anchor: .center) } }
      }
    }
    .onAppear { showTimes() }
    .onChange(of: schedule) {
      // The field being typed in stays as it is.
      if !isTyping || isEnd { start = schedule.time?.label ?? "" }
      if !isTyping || !isEnd { end = schedule.endTime?.label ?? "" }
      isTyping = false
    }
  }
  /// Every quarter of an hour. Ends come after the start.
  private var choices: [Clock] {
    let first = isEnd ? (schedule.time?.minutes ?? 0) + 15 : 0
    return (0..<(isEnd ? 95 : 96)).compactMap { Clock(minutes: (first + $0 * 15) % 1440) }
  }
  private func nearest(_ time: Clock) -> Clock { choices.min { abs($0.minutes - time.minutes) < abs($1.minutes - time.minutes) } ?? time }
  private var shown: Clock { nearest((isEnd ? schedule.endTime ?? choices.first : schedule.time) ?? Clock(hour: 9, minute: 0)!) }

  private func field(_ title: String, _ text: Binding<String>, isEnd: Bool) -> some View {
    InputField(
      text: Binding(get: { text.wrappedValue }, set: { typed(text, $0, isEnd) }), placeholder: title, takesFocus: !isEnd,
      onFocus: { if $0 { self.isEnd = isEnd } }
    ) { key, _ in
      guard key == .submit else { return false }
      submit()
      return true
    }
    .padding(.horizontal, 10).frame(height: 36)
    .background(Color.raisedFill, in: .rect(cornerRadius: 9))
    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isEnd == self.isEnd ? Color.ink : .clear, lineWidth: 1.5))
  }
  private func choice(_ time: Clock) -> some View {
    let isOn = time == (isEnd ? schedule.endTime : schedule.time)
    return Button {
      if isEnd { schedule.setEnd(time) } else { schedule.setTime(time) }
    } label: {
      HStack {
        Text(time.label).monospacedDigit()
        if isEnd, let start = schedule.time {
          Text(Self.length((time.minutes - start.minutes + 1440) % 1440)).foregroundStyle(Color.secondaryInk)
        }
        Spacer()
        if isOn { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
      }
      .font(.system(size: 14, weight: isOn ? .bold : .regular))
      .padding(.horizontal, 10).frame(height: 32)
    }
    .buttonStyle(RowButtonStyle(isSelected: isOn, radius: 8, isRaised: true)).focusable(false)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
  private func typed(_ field: Binding<String>, _ text: String, _ isEnd: Bool) {
    field.wrappedValue = text
    let time = Self.read(text)
    if time == nil, !text.isEmpty { return }
    let old = schedule
    defer { isTyping = schedule != old }
    if isEnd { schedule.setEnd(time) } else { schedule.setTime(time) }
  }
  private func showTimes() { (start, end) = (schedule.time?.label ?? "", schedule.endTime?.label ?? "") }
  /// Takes "15:30", "1530", "3pm" and "9".
  private static func read(_ text: String) -> Clock? {
    let text = text.trimmingCharacters(in: .whitespaces)
    if let number = Int(text) { return text.count > 2 ? Clock(hour: number / 100, minute: number % 100) : Clock(hour: number, minute: 0) }
    return SmartInput.times(in: text).first?.value.start
  }
  private static func length(_ minutes: Int) -> String {
    let hours = minutes / 60, rest = minutes % 60
    return [hours > 0 ? "\(hours) hr" : nil, rest > 0 ? "\(rest) min" : nil].compactMap { $0 }.joined(separator: " ")
  }
}

// MARK: Repeat

private struct RepeatPage: View {
  @Binding var schedule: Schedule
  let today: Day
  let back: () -> Void

  var body: some View {
    let day = schedule.day ?? today
    let presets: [(String, TaskRepeat?)] = [
      ("Never", nil),
      ("Every day", TaskRepeat(.day)),
      ("Every week on \(Day.format(day, "EEEE"))", TaskRepeat(.week, on: [day.isoWeekday])),
      ("Every month on day \(day.day)", TaskRepeat(.month)),
      ("Every year on \(Day.format(day, "d MMMM"))", TaskRepeat(.year)),
    ]
    VStack(alignment: .leading, spacing: 0) {
      PageHeading(title: "Repeat", back: back).padding(.bottom, 6)
      ForEach(presets, id: \.0) { title, rule in
        let isOn = plain(schedule.repeats) == rule
        Button { schedule.setRepeat(rule, today: today) } label: {
          HStack {
            Text(title).lineLimit(1)
            Spacer()
            if isOn { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
          }
          .font(.system(size: 14, weight: isOn ? .bold : .regular))
          .padding(.horizontal, 10).frame(height: 32)
        }
        .buttonStyle(RowButtonStyle(isSelected: isOn, radius: 8, isRaised: true)).focusable(false)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
      if let rule = schedule.repeats { details(rule, day).padding(.top, 12) }
    }
  }
  /// The day of the month is remembered for later and isn't a choice.
  private func plain(_ rule: TaskRepeat?) -> TaskRepeat? {
    var rule = rule
    rule?.monthDay = nil
    if rule?.unit == .week, rule?.weekdays.isEmpty == true, let day = schedule.day { rule?.weekdays = [day.isoWeekday] }
    return rule
  }
  private func change(_ change: (inout TaskRepeat) -> Void) {
    guard var rule = schedule.repeats else { return }
    change(&rule)
    schedule.setRepeat(rule, today: today)
  }
  @ViewBuilder private func details(_ rule: TaskRepeat, _ day: Day) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        Text("Every").padding(.leading, 10)
        Spacer()
        step("Less often", "minus", rule.interval > TaskRepeat.intervals.lowerBound) { change { $0.interval -= 1 } }
        Text("\(rule.interval)").font(.system(size: 14, weight: .semibold)).monospacedDigit().frame(minWidth: 20)
        step("More often", "plus", rule.interval < TaskRepeat.intervals.upperBound) { change { $0.interval += 1 } }
        Menu {
          ForEach(TaskRepeat.Unit.allCases, id: \.self) { unit in
            Button(unit.rawValue.capitalized) {
              change {
                ($0.unit, $0.monthDay) = (unit, nil)
                $0.weekdays = unit == .week && !$0.afterCompletion ? [day.isoWeekday] : []
              }
            }
          }
        } label: { MenuPill(title: rule.unit.rawValue + (rule.interval == 1 ? "" : "s")) }
        .quietMenu()
      }
      if rule.unit == .week, !rule.afterCompletion {
        WeekdayPicker(days: rule.weekdays) { days in change { $0.weekdays = days } }
      }
      Toggle(isOn: Binding(get: { rule.afterCompletion }, set: { isOn in
        change {
          ($0.afterCompletion, $0.monthDay) = (isOn, nil)
          $0.weekdays = $0.unit == .week && !isOn ? [day.isoWeekday] : []
        }
      })) { Text("Count from when it’s done").frame(maxWidth: .infinity, alignment: .leading) }
      .toggleStyle(.switch).controlSize(.small).tint(Color.accent)
      .padding(.horizontal, 10)
    }
    .font(.system(size: 14))
  }
  private func step(_ title: String, _ symbol: String, _ isEnabled: Bool, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Hoverable { isHovered in
        Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(Color.ink)
          .frame(width: 28, height: 28).background(isHovered ? Color.raisedHover : .raisedFill, in: .circle).contentShape(.circle)
      }
    }
    .buttonStyle(.plain).focusable(false).disabled(!isEnabled).opacity(isEnabled ? 1 : 0.4).accessibilityLabel(title)
  }
}
