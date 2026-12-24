import StashModel
import SwiftUI

/// Shows a day and lets it be chosen, or removed where it isn't needed.
struct DayPill: View {
  let title: String
  @Binding var day: Day?
  var isRequired = false
  var inForm = false
  var isRaised = false
  @State private var isOpen = false
  var body: some View {
    let date = day.map { Day.format($0, inForm || $0.year != Day.today.year ? "d MMM yyyy" : "d MMM") }
    Group {
      if inForm {
        Button(action: show) { CreationValue(date, icon: "calendar-days") }.buttonStyle(.stashPlain)
      } else {
        Button(date ?? "None", action: show).buttonStyle(PillStyle(isRaised: isRaised))
      }
    }
    .accessibilityLabel("\(title) date, \(day.map { Day.format($0, "d MMMM yyyy") } ?? "none")")
    .popover(isPresented: $isOpen, arrowEdge: .bottom) {
      VStack(spacing: 12) {
        DayChooser(selected: day) {
          day = $0
          isOpen = false
        }
        if !isRequired {
          Button {
            day = nil
            isOpen = false
          } label: { Text("Clear").frame(maxWidth: .infinity) }
          .buttonStyle(BlockButtonStyle(isRaised: true)).focusable(false).disabled(day == nil)
        }
      }
      .foregroundStyle(Color.ink)
      .frame(width: 292)
      .padding(16)
      .background(Color.raised).dropdownPresentation()
    }
  }
  private func show() {
    isOpen = true
  }
}

/// A row of colors to choose from.
struct TintPicker: View {
  @Binding var tint: Tint
  var large = false
  var body: some View {
    HStack(spacing: 0) {
      ForEach(Tint.allCases, id: \.self) { tint in
        let isOn = self.tint == tint
        Button { self.tint = tint } label: {
          let size: CGFloat = large ? 26 : 22
          Circle().fill(tint.waves[0]).frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.raised, lineWidth: isOn && !large ? 2 : 0).padding(1.5))
            .overlay(Circle().strokeBorder(isOn ? Color.selectionOutline : .clear, lineWidth: 1).padding(large ? -3 : 0))
            .frame(minWidth: 24, maxWidth: 36, minHeight: large ? 34 : 32).contentShape(.rect)
        }
        .buttonStyle(.stashPlain)
        .accessibilityLabel(tint.label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }
  }
}

/// Display order follows Calendar. Stored weekdays always use Monday = 1.
struct WeekdayPicker: View {
  let days: Set<Int>
  let set: (Set<Int>) -> Void
  @Environment(\.calendarFirstWeekday) private var firstWeekday
  var body: some View {
    HStack(spacing: 0) {
      ForEach(0..<7, id: \.self) { index in
        let weekday = (index + firstWeekday + 6) % 7 + 1
        let name = TaskRepeat.weekdayNames[weekday - 1], isOn = days.contains(weekday)
        Button {
          if !isOn { set(days.union([weekday])) } else if days.count > 1 { set(days.subtracting([weekday])) }
        } label: {
          Text(name.prefix(2)).font(.interface(size: 13, weight: .semibold)).foregroundStyle(isOn ? Color.paper : .ink)
            .frame(width: 32, height: 32).background(isOn ? Color.accent : .raisedFill, in: .circle)
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(.stashPlain).focusable(false).accessibilityLabel(name).accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }
  }
}

/// How often a habit happens, with its weekdays below when it has some.
struct FrequencyPicker: View {
  @Binding var frequency: HabitFrequency
  var isRaised = false
  var inForm = false
  /// The weekdays chosen before, in case they are wanted again.
  @State private var days: Set<Int> = [1, 2, 3, 4, 5]
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      let menu = Dropdown {
        [
          MenuChoice("Every day", "repeat", selected: frequency == .daily) { frequency = .daily },
          MenuChoice("On some days", "calendar-days", selected: isOnSomeDays) { frequency = .weekdays(days) },
          .divider,
        ] + (1...7).map { times in
          MenuChoice(HabitFrequency.weekly(times).label, "calendar-days", selected: frequency == .weekly(times)) { frequency = .weekly(times) }
        }
      } label: {
        let label = isOnSomeDays ? "On some days" : frequency.label
        if inForm { CreationValue(label) }
        else { MenuPill(title: label, isRaised: isRaised) }
      }
      .accessibilityLabel("Repeat, \(frequency.label)")
      if inForm { menu } else { menu.fixedSize() }
      if case .weekdays(let chosen) = frequency {
        WeekdayPicker(days: chosen) {
          days = $0
          frequency = .weekdays($0)
        }
        .frame(maxWidth: 266)
      }
    }
    .onAppear { if case .weekdays(let chosen) = frequency { days = chosen } }
  }
  private var isOnSomeDays: Bool { if case .weekdays = frequency { true } else { false } }
}

/// Text that is saved once typing pauses, so the lists showing it don't follow every key.
struct SettlingField: View {
  let placeholder: String
  let text: String
  var lines = 1...6
  let save: (String) -> Void
  @State private var draft: String
  init(_ placeholder: String, text: String, lines: ClosedRange<Int> = 1...6, save: @escaping (String) -> Void) {
    (self.placeholder, self.text, self.lines, self.save) = (placeholder, text, lines, save)
    _draft = State(initialValue: text)
  }
  var body: some View {
    TextField(placeholder, text: $draft, axis: .vertical)
      .textFieldStyle(.plain).lineLimit(lines)
      .task(id: draft) {
        try? await Task.sleep(for: .milliseconds(400))
        if !Task.isCancelled { settle() }
      }
      .onChange(of: text) { if text != draft { draft = text } }
      .onDisappear(perform: settle)
  }
  private func settle() { if draft != text { save(draft) } }
}
