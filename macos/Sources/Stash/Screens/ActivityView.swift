import StashModel
import SwiftUI

/// What was done on each day of the last year.
struct ActivityView: View {
  let app: AppModel
  @State private var source = ActivitySource.all

  var body: some View {
    let activity = app.library.activity()
    let stats = ActivityStats(activity, source, today: app.today)
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        ForEach(ActivitySource.allCases) { choice in
          Button(choice.label) { source = choice }.buttonStyle(PillStyle(isOn: source == choice, isTab: true)).focusable(false)
        }
      }
      .slidingCapsule(selection: source)
      .padding(.top, 18)
      VStack(alignment: .leading, spacing: 0) {
        Flow(spacing: 24) {
          number(HabitStats.label(stats.current, .day), "Current streak", isLit: stats.current > 0)
          number(HabitStats.label(stats.longest, .day), "Longest streak")
          number("\(stats.activeDays)", "Active days")
          number(stats.busiest.map { $0.day.name(today: app.today) } ?? "None yet", stats.busiest.map { "Busiest day, \($0.count) done" } ?? "Busiest day")
        }
        .padding(.vertical, 28)
        ActivityMap(activity: activity, source: source, today: app.today)
        recent.padding(.top, 44)
      }
      .tabReveal(on: source)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
  private func number(_ value: String, _ label: String, isLit: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 7) {
        if isLit { Icon("flame").foregroundStyle(Tint.coral.waves[0]) }
        Text(value).font(.interface(size: 28, weight: .heavy)).tracking(-0.6).monospacedDigit().lineLimit(1)
      }
      Text(label).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk)
    }
    .frame(minWidth: 140, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var recent: some View {
    let tasks = [.all, .tasks].contains(source) ? Array(app.library.sections(.completed).flatMap(\.tasks).prefix(5)) : []
    let notes = [.all, .notes].contains(source) ? Array(app.library.recentNotes.prefix(5)) : []
    HStack(alignment: .top, spacing: 48) {
      if !tasks.isEmpty {
        column("Recently finished") {
          ForEach(tasks) { task in
            row(task.title, task.completed?.ago() ?? "") {
              Circle().fill(app.tint(of: task).waves[0]).frame(width: 10, height: 10).frame(width: 26)
            } open: { app.reveal(task) }
          }
        }
      }
      if !notes.isEmpty {
        column("Recently written") {
          ForEach(notes) { note in
            row(note.displayTitle, note.updated.ago()) { Thumbnail(tint: app.tint(of: note), seed: note.id, size: 26) } open: { app.open(note.id) }
          }
        }
      }
    }
  }
  private func column(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      SectionHeading(title: title).padding(.bottom, 6)
      rows()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
  private func row(_ title: String, _ when: String, @ViewBuilder _ mark: () -> some View, open: @escaping () -> Void) -> some View {
    Button(action: open) {
      HStack(spacing: 10) {
        mark()
        Text(title).font(.interface(size: 15, weight: .medium)).lineLimit(1)
        Spacer(minLength: 8)
        Text(when).font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit().fixedSize()
      }
      .padding(.horizontal, 10).frame(height: 42)
    }
    .buttonStyle(RowButtonStyle()).padding(.horizontal, -10)
  }
}

/// A square for each day, darker the more was done. Shows as many weeks as fit, up to a year.
private struct ActivityMap: View {
  let activity: Activity
  let source: ActivitySource
  let today: Day
  @State private var width: CGFloat = 930
  @State private var pointed: Day?
  @FocusState private var isFocused: Bool
  private static let labels: CGFloat = 38, months: CGFloat = 20, gap: CGFloat = 3, step: CGFloat = 16.8

  var body: some View {
    let step = Self.step
    let weeks = min(53, max(4, Int((width - Self.labels) / step)))
    let grid = ActivityGrid(activity, source, weeks: weeks, today: today)
    let day = pointed ?? today
    VStack(alignment: .leading, spacing: 14) {
      // As wide as the page, so its own weeks never decide how much room there is.
      Canvas { context, _ in draw(grid, step, context) }
        .frame(maxWidth: .infinity).frame(height: Self.months + 7 * step)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .contentShape(.rect)
        .onContinuousHover { phase in
          if case .active(let point) = phase { pointAt(point, grid, step) } else { pointed = nil }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
          let days = [KeyEquivalent.leftArrow: -7, .rightArrow: 7, .upArrow: -1, .downArrow: 1][press.key]!
          if let next = day.adding(days: days), next >= grid.first, next <= today { pointed = next }
          return .handled
        }
        .onChange(of: isFocused) { if !isFocused { pointed = nil } }
        .accessibilityElement()
        .accessibilityLabel("Activity by day")
        .accessibilityValue(readout(day))
        .accessibilityAdjustableAction { direction in
          if let next = day.adding(days: direction == .increment ? 1 : -1), next >= grid.first, next <= today { pointed = next }
        }
      HStack(spacing: 4) {
        Text(day.name(today: today)).fontWeight(.semibold)
        Text(activity.describe(day, source)).foregroundStyle(Color.secondaryInk)
        Spacer(minLength: 12)
        Text("Less").foregroundStyle(Color.secondaryInk).padding(.trailing, 2)
        ForEach(0..<5, id: \.self) { RoundedRectangle(cornerRadius: 3).fill(Self.color($0)).frame(width: 13, height: 13) }
        Text("More").foregroundStyle(Color.secondaryInk).padding(.leading, 2)
      }
      .font(.interface(size: 14)).lineLimit(1).monospacedDigit()
      .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
  private func readout(_ day: Day) -> String { "\(Day.format(day, "EEEE d MMMM")): \(activity.describe(day, source))" }
  private static func color(_ level: Int) -> Color { level == 0 ? .fill : .accent.opacity([0.26, 0.48, 0.72, 1][level - 1]) }

  private func pointAt(_ point: CGPoint, _ grid: ActivityGrid, _ step: CGFloat) {
    let x = point.x - Self.labels, y = point.y - Self.months
    pointed = x < 0 || y < 0 ? nil : grid.day(week: Int(x / step), weekday: Int(y / step))
  }
  private func draw(_ grid: ActivityGrid, _ step: CGFloat, _ context: GraphicsContext) {
    func text(_ string: String, _ point: CGPoint, _ anchor: UnitPoint) {
      context.draw(Text(string).font(.interface(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk), at: point, anchor: anchor)
    }
    for month in grid.months { text(month.name, CGPoint(x: Self.labels + CGFloat(month.week) * step, y: 0), .topLeading) }
    for row in [0, 2, 4] { text(TaskRepeat.weekdayNames[row], CGPoint(x: 0, y: Self.months + (CGFloat(row) + 0.5) * step - Self.gap / 2), .leading) }
    for (index, level) in grid.levels.enumerated() {
      let square = CGRect(x: Self.labels + CGFloat(index / 7) * step, y: Self.months + CGFloat(index % 7) * step, width: step - Self.gap, height: step - Self.gap)
      context.fill(Path(roundedRect: square, cornerRadius: step * 0.22), with: .color(Self.color(level)))
      if let pointed, grid.first.days(until: pointed) == index {
        context.stroke(Path(roundedRect: square.insetBy(dx: -1, dy: -1), cornerRadius: step * 0.26), with: .color(isFocused ? .accent : .selectionOutline), lineWidth: isFocused ? 2 : 1)
      }
    }
  }
}
