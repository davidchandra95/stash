import StashEditor
import StashModel
import SwiftUI

/// The habits with their last seven days, or the activity of the last year.
struct HabitsScreen: View {
  let app: AppModel

  var body: some View {
    HStack(spacing: 0) {
      StashScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
              title
              Spacer(minLength: 0)
              controls
            }
            VStack(alignment: .leading, spacing: 8) {
              title
              HStack(spacing: 14) { controls }
            }
          }
          .frame(minHeight: 40)
          if app.showsActivity { ActivityView(app: app).task { await app.refreshActivity() } } else { HabitList(app: app) }
        }
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .padding(.bottom, 60)
        .frame(maxWidth: 994)
        .frame(maxWidth: .infinity)
      }
      if let habit = app.library.habit(app.habitID) {
        Divider().overlay(Color.line)
        HabitPanel(app: app, habit: habit).id(habit.id).frame(width: 340)
      }
    }
  }
  private var title: some View { PageTitle(app.showsActivity ? "Activity" : "Habits").fixedSize() }
  @ViewBuilder private var controls: some View {
    @Bindable var app = app
    Tabs("View", selection: $app.showsActivity, [false: "Habits", true: "Activity"])
    if !app.showsActivity {
      Button { app.newHabit() } label: { Label("New habit", icon: "plus") }
        .buttonStyle(BlockButtonStyle()).focusable(false).fixedSize()
    }
  }
}

private struct HabitList: View {
  let app: AppModel
  @State private var isNarrow = false

  var body: some View {
    let habits = app.library.habits.filter { !$0.isArchived }, archived = app.library.habits.filter(\.isArchived)
    let days = (app.today.adding(days: -6) ?? app.today).following(7)
    VStack(alignment: .leading, spacing: 0) {
      let today = app.library.dailyProgress(on: app.today)
      if today.total > 0 {
        let summary = today.done == today.total ? "All done today" : "\(today.done) of \(today.total) done today"
        Text(summary).font(.system(size: 15)).foregroundStyle(Color.secondaryInk).monospacedDigit().padding(.top, 2)
      }
      if habits.isEmpty {
        EmptyMessage(title: "No habits yet", message: "Add something you’d like to do often.")
      } else {
        HabitColumns(isNarrow: isNarrow) {
          EmptyView()
        } days: {
          ForEach(days, id: \.self) { day in
            let progress = app.library.dailyProgress(on: day)
            VStack(spacing: 4) {
              Text(Day.format(day, "EEE").prefix(2)).font(.system(size: 12, weight: .medium))
              Text("\(day.day)").font(.system(size: 14, weight: day == app.today ? .heavy : .medium)).monospacedDigit()
              ZStack {
                Circle().stroke(Color.line, lineWidth: 2.5)
                if progress.total > 0 {
                  Circle().trim(from: 0, to: CGFloat(progress.done) / CGFloat(progress.total))
                    .stroke(Color.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                }
              }
              .frame(width: 14, height: 14).opacity(progress.total == 0 ? 0 : 1)
            }
            .foregroundStyle(day == app.today ? Color.ink : .secondaryInk)
            .habitColumn(isNarrow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Day.format(day, "EEEE d MMMM"))
            .accessibilityValue("\(progress.done) of \(progress.total) habits done")
            .help(progress.total == 0 ? "No habits due" : "\(progress.done) of \(progress.total) done")
          }
        } streak: {
          Text("Streak").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
        }
        .padding(.top, 20).padding(.bottom, 8)
        ForEach(habits) { habit in
          HabitRow(app: app, habit: habit, days: days, isNarrow: isNarrow)
          Divider().overlay(Color.line)
        }
      }
      if !archived.isEmpty { archive(archived) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { isNarrow = $0 }
  }
  @ViewBuilder private func archive(_ habits: [Habit]) -> some View {
    Button { app.showsArchivedHabits.toggle() } label: {
      HStack(spacing: 8) {
        SectionHeading(title: "Archived", count: habits.count)
        Icon("chevron-down", size: 15).rotationEffect(.degrees(app.showsArchivedHabits ? 0 : -90))
      }
      .frame(height: 40).contentShape(.rect)
    }
    .buttonStyle(.plain).focusable(false).padding(.top, 28)
    .accessibilityValue(app.showsArchivedHabits ? "Shown" : "Hidden")
    if app.showsArchivedHabits {
      ForEach(habits) { habit in
        HStack(spacing: 10) {
          Button { app.selectHabit(habit.id) } label: { HabitName(habit: habit, detail: habit.frequency.label) }.buttonStyle(.plain)
          Button("Restore") { app.setArchived(false, habit) }.buttonStyle(PillStyle()).focusable(false)
        }
        .padding(.trailing, 8)
        .background(app.habitID == habit.id ? Color.fill : .clear, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .contextMenu { HabitItems(app: app, habit: habit) }
        Divider().overlay(Color.line)
      }
    }
  }
}

/// Lines the days up below each other. In a narrow list they go under the name.
private struct HabitColumns<Name: View, Days: View, Streak: View>: View {
  let isNarrow: Bool
  @ViewBuilder let name: Name
  @ViewBuilder let days: Days
  @ViewBuilder let streak: Streak
  var body: some View {
    if isNarrow {
      VStack(spacing: 0) {
        HStack(spacing: 8) {
          name.frame(maxWidth: .infinity, alignment: .leading)
          if Name.self != EmptyView.self { streak }
        }
        HStack(spacing: 0) { days }
      }
      .padding(.trailing, 8)
    } else {
      HStack(spacing: 0) {
        name.frame(maxWidth: .infinity, alignment: .leading)
        if Name.self == EmptyView.self { Spacer(minLength: 0) }
        days
        // The stack keeps the column where there is no streak to show.
        HStack { streak }.frame(width: 96, alignment: .trailing)
      }
      .padding(.trailing, 8)
    }
  }
}
extension View {
  fileprivate func habitColumn(_ isNarrow: Bool) -> some View { frame(minWidth: isNarrow ? 0 : 42, maxWidth: isNarrow ? .infinity : 42) }
}

private struct HabitName: View {
  let habit: Habit
  let detail: String
  var body: some View {
    HStack(spacing: 12) {
      RoundedRectangle(cornerRadius: 3).fill(habit.tint.waves[0]).frame(width: 5, height: 30)
      VStack(alignment: .leading, spacing: 2) {
        Text(habit.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
        Text(detail).font(.system(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(1).monospacedDigit()
      }
    }
    .padding(.leading, 8)
    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
    .contentShape(.rect)
  }
}

private struct HabitRow: View {
  let app: AppModel
  let habit: Habit
  let days: [Day]
  let isNarrow: Bool
  var body: some View {
    let stats = HabitStats(habit, app.library.checkIns[habit.id] ?? [:], today: app.today)
    Hoverable { isHovered in
      HabitColumns(isNarrow: isNarrow) {
        Button { app.selectHabit(habit.id) } label: { HabitName(habit: habit, detail: detail(stats)) }.buttonStyle(.plain)
          .accessibilityHint("Shows its details")
      } days: {
        ForEach(days, id: \.self) { HabitDay(app: app, habit: habit, day: $0).habitColumn(isNarrow) }
      } streak: {
        StreakLabel(stats: stats)
      }
      .padding(.bottom, isNarrow ? 10 : 0)
      .background(app.habitID == habit.id || isHovered ? Color.fill : .clear, in: .rect(cornerRadius: 10))
      .contentShape(.rect)
      .onTapGesture { app.selectHabit(habit.id) }
    }
    .contextMenu { HabitItems(app: app, habit: habit) }
  }
  private func detail(_ stats: HabitStats) -> String {
    if habit.start > app.today { return "Starts \(habit.start.name(today: app.today).lowercasedDay)" }
    if case .weekly(let times) = habit.frequency { return "\(stats.thisWeek) of \(times) this week" }
    return habit.frequency.label
  }
}
extension String {
  /// "Tomorrow" in the middle of a sentence. Other days keep their capital.
  fileprivate var lowercasedDay: String { self == "Tomorrow" ? "tomorrow" : self }
}

struct StreakLabel: View {
  let stats: HabitStats
  /// Only the number, for a narrow column.
  var isPlain = false
  var body: some View {
    if stats.current > 0 {
      HStack(spacing: isPlain ? 3 : 5) {
        Icon("flame", size: 15).foregroundStyle(isPlain ? Color.secondaryInk : Tint.coral.waves[0])
        Text(isPlain ? "\(stats.current)" : HabitStats.label(stats.current, stats.unit))
          .font(.system(size: 14, weight: isPlain ? .regular : .semibold)).monospacedDigit().foregroundStyle(isPlain ? Color.secondaryInk : .ink)
      }
      .fixedSize()
      .help("Streak: \(HabitStats.label(stats.current, stats.unit))")
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Streak: \(HabitStats.label(stats.current, stats.unit))")
    }
  }
}

/// One day of a habit. A click checks it off, or not.
struct HabitDay: View {
  let app: AppModel
  let habit: Habit
  let day: Day
  /// In a month the day shows its number.
  var showsNumber = false
  /// The small dot in the list on Home.
  var isSmall = false
  var isSelected = false
  var choose: () -> Void = {}

  var body: some View {
    let checkIn = app.library.checkIn(habit.id, day)
    let canChange = !habit.isArchived && day >= habit.start && day <= app.today
    let isDue = habit.isDue(day), isToday = day == app.today
    Button {
      app.toggle(habit, on: day)
      choose()
    } label: {
      Hoverable { isHovered in
        let isLit = isHovered && canChange
        ZStack {
          if isSmall {
            Circle().fill(checkIn.isDone ? habit.tint.waves[1] : habit.tint.softDot)
            if checkIn.isDone || isLit { Icon("check", size: 13, stroke: 4).foregroundStyle(checkIn.isDone ? Color.white : .secondaryInk) }
          } else if checkIn.isDone {
            Circle().fill(habit.tint.waves[0].opacity(isLit ? 0.8 : 1))
          } else if canChange && (isDue || isLit) {
            // Darker than the row when that is lit up.
            Circle().fill(isLit ? Color.raisedLine : .strongFill)
            if isToday { Circle().strokeBorder(habit.tint.waves[0], lineWidth: 2) }
          }
          if showsNumber {
            Text("\(day.day)").font(.system(size: 13, weight: checkIn.isDone || isToday ? .bold : .medium)).monospacedDigit()
              .foregroundStyle(checkIn.isDone ? habit.tint.coverInk : canChange && isDue ? Color.ink : .secondaryInk.opacity(canChange ? 1 : 0.55))
          } else if isSmall {
            EmptyView()
          } else if checkIn.isDone || isLit {
            Icon("check", size: 15, stroke: 3).foregroundStyle(checkIn.isDone ? habit.tint.coverInk : .secondaryInk)
          } else if canChange && !isDue {
            Circle().fill(Color.secondaryInk.opacity(0.45)).frame(width: 5, height: 5)
          }
        }
        .frame(width: isSmall ? 22 : 30, height: isSmall ? 22 : 30)
        .overlay { if isSelected { Circle().strokeBorder(Color.ink, lineWidth: 2).padding(-4) } }
        .overlay(alignment: .bottomTrailing) {
          if checkIn.hasNote, !isSmall { Circle().fill(Color.ink).frame(width: 8, height: 8).overlay(Circle().strokeBorder(Color.paper, lineWidth: 1)) }
        }
        .frame(maxWidth: .infinity, minHeight: 38)
        .contentShape(.rect)
      }
    }
    .buttonStyle(.plain)
    .focusable(false)
    .disabled(!canChange)
    .contextMenu {
      if canChange {
        Button(checkIn.isDone ? "Mark Not Done" : "Mark Done") { app.toggle(habit, on: day) }
        Button(checkIn.hasNote ? "Edit Note" : "Write a Note") { app.openHabit(habit.id, on: day) }
      }
    }
    .accessibilityLabel("\(habit.name), \(Day.format(day, "EEEE d MMMM"))\(checkIn.hasNote ? ", has a note" : "")")
    .accessibilityValue(checkIn.isDone ? "Done" : "Not done")
  }
}

private struct HabitItems: View {
  let app: AppModel
  let habit: Habit
  var body: some View {
    if !habit.isArchived, habit.start <= app.today {
      Button(app.library.checkIn(habit.id, app.today).isDone ? "Mark Not Done Today" : "Mark Done Today") { app.toggle(habit, on: app.today) }
    }
    if app.habitID != habit.id { Button("Show Details") { app.openHabit(habit.id) } }
    Divider()
    Button(habit.isArchived ? "Restore" : "Archive") { app.setArchived(!habit.isArchived, habit) }
    Button("Delete", role: .destructive) { app.deleteHabit(habit) }
  }
}

/// Everything about the open habit.
private struct HabitPanel: View {
  let app: AppModel
  let habit: Habit
  @State private var month: Day

  init(app: AppModel, habit: Habit) {
    (self.app, self.habit) = (app, habit)
    _month = State(initialValue: app.habitDay.firstOfMonth)
  }
  private func bind<Value>(_ key: WritableKeyPath<Habit, Value>) -> Binding<Value> {
    Binding(get: { (app.library.habit(habit.id) ?? habit)[keyPath: key] }) { value in
      app.library.updateHabit(habit.id) { $0[keyPath: key] = value }
    }
  }
  var body: some View {
    let checkIns = app.library.checkIns[habit.id] ?? [:]
    let stats = HabitStats(habit, checkIns, today: app.today)
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 2) {
          if habit.isArchived {
            Button("Restore") { app.setArchived(false, habit) }.buttonStyle(BlockButtonStyle())
          } else {
            let isDone = checkIns[app.today]?.isDone ?? false
            Button(isDone ? "Mark not done" : "Mark done today") { app.toggle(habit, on: app.today) }.buttonStyle(BlockButtonStyle())
              .disabled(habit.start > app.today).opacity(habit.start > app.today ? 0.4 : 1)
          }
          Spacer()
          if !habit.isArchived { IconButton(title: "Archive habit", symbol: "archive") { app.setArchived(true, habit) } }
          IconButton(title: "Delete habit", symbol: "trash") { app.deleteHabit(habit) }
          IconButton(title: "Close", symbol: "x") { app.selectHabit(nil) }
        }
        SettlingField("Name", text: habit.name) { name in
          let name = Habit.limited(name.trimmingCharacters(in: .whitespacesAndNewlines), to: Habit.maxName)
          if !name.isEmpty { app.library.updateHabit(habit.id) { $0.name = name } }
        }
        .font(.system(size: 22, weight: .bold)).padding(.vertical, 16)
        HStack(spacing: 8) {
          tile(stats.current, "\(stats.unit.rawValue) streak")
          tile(stats.best, "longest")
          tile(stats.total, stats.total == 1 ? "check-in" : "check-ins")
        }
        HabitMonth(app: app, habit: habit, month: $month).padding(.top, 20)
        note(checkIns).padding(.top, 14)
        VStack(alignment: .leading, spacing: 0) {
          row("Repeat") { FrequencyPicker(frequency: bind(\.frequency)) }
          row("Starts") { DayPill(title: "Start", day: Binding(get: { habit.start }, set: { if let day = $0 { bind(\.start).wrappedValue = day } }), isRequired: true) }
          row("Color") { TintPicker(tint: bind(\.tint)).padding(.leading, -2) }
        }
        .padding(.top, 14)
        let notes = checkIns.filter(\.value.hasNote).sorted { $0.key > $1.key }
        if !notes.isEmpty {
          SectionHeading(title: "Notes", count: notes.count).padding(.top, 24).padding(.bottom, 4)
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(notes, id: \.key) { day, checkIn in
              Button {
                app.habitDay = day
                month = day.firstOfMonth
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(day.name(today: app.today)).font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
                  Text(checkIn.note).font(.system(size: 14)).lineLimit(4).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
              }
              .buttonStyle(RowButtonStyle(isSelected: day == app.habitDay)).focusable(false)
            }
          }
          .padding(.horizontal, -10)
        }
      }
      .padding(18)
    }
    .onExitCommand { app.selectHabit(nil) }
    .onChange(of: app.habitDay) { month = app.habitDay.firstOfMonth }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Habit details")
  }
  private func tile(_ value: Int, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text("\(value)").font(.system(size: 24, weight: .heavy)).monospacedDigit()
      Text(label).font(.system(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(1)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.fill, in: .rect(cornerRadius: 12))
    .accessibilityElement(children: .combine)
  }
  @ViewBuilder private func note(_ checkIns: [Day: CheckIn]) -> some View {
    let day = app.habitDay
    if !habit.isArchived, day >= habit.start, day <= app.today {
      let name = day.name(today: app.today)
      VStack(alignment: .leading, spacing: 6) {
        Text("Note for \(name == "Today" || name == "Yesterday" ? name.lowercased() : name)").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
        SettlingField("How did it go?", text: checkIns[day]?.note ?? "", lines: 2...8) { text in
          app.library.setCheckIn(habit.id, day, today: app.today) { $0.note = text }
        }
        .id(day)
        .font(.system(size: 14))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12).background(Color.fill, in: .rect(cornerRadius: 10))
    }
  }
  private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    HStack(alignment: .top) {
      Text(title).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 60, height: 32, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
    .padding(.vertical, 4)
  }
}

private struct HabitMonth: View {
  let app: AppModel
  let habit: Habit
  @Binding var month: Day
  var body: some View {
    let blanks = month.isoWeekday - 1
    let days = month.following(month.adding(months: 1).map { month.days(until: $0) } ?? 0)
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Text(Day.format(month, "MMMM yyyy")).font(.system(size: 16, weight: .bold)).accessibilityAddTraits(.isHeader)
        Spacer()
        Text(summary(days)).font(.system(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit().padding(.trailing, 4)
        let isLast = month >= app.today.firstOfMonth
        arrow("Previous month", "chevron-left", -1)
        arrow("Next month", "chevron-right", 1).disabled(isLast).opacity(isLast ? 0.3 : 1)
      }
      .frame(height: 32)
      HStack(spacing: 0) {
        ForEach(TaskRepeat.weekdayNames, id: \.self) { name in
          Text(name.prefix(2)).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryInk).frame(maxWidth: .infinity)
        }
      }
      .frame(height: 24).accessibilityHidden(true)
      // A sixth week only when it is needed, which is rare.
      ForEach(0..<max(5, (blanks + days.count + 6) / 7), id: \.self) { week in
        HStack(spacing: 0) {
          ForEach(0..<7, id: \.self) { weekday in
            let index = week * 7 + weekday - blanks
            if days.indices.contains(index) {
              HabitDay(app: app, habit: habit, day: days[index], showsNumber: true, isSelected: days[index] == app.habitDay) { app.habitDay = days[index] }
            } else {
              Color.clear.frame(maxWidth: .infinity).frame(height: 38)
            }
          }
        }
      }
    }
  }
  /// "14 of 18 days", counting only those that have come.
  private func summary(_ days: [Day]) -> String {
    let past = days.filter { $0 <= app.today && $0 >= habit.start }
    let done = past.filter { app.library.checkIn(habit.id, $0).isDone }
    if case .weekly = habit.frequency { return "\(done.count) check-in\(done.count == 1 ? "" : "s")" }
    let due = past.filter(habit.isDue)
    return due.isEmpty ? "" : "\(done.count(where: habit.isDue)) of \(due.count) days"
  }
  private func arrow(_ title: String, _ symbol: String, _ months: Int) -> some View {
    Button { month = month.adding(months: months) ?? month } label: {
      Hoverable { isHovered in
        Icon(symbol, size: 16).foregroundStyle(Color.ink)
          .frame(width: 30, height: 30).background(isHovered ? Color.fill : .clear, in: .circle).contentShape(.circle)
      }
    }
    .buttonStyle(.plain).focusable(false).help(title).accessibilityLabel(title)
  }
}

/// Makes a habit. Changing one happens in its details.
struct HabitForm: View {
  let app: AppModel
  @State var habit: Habit
  private var canSave: Bool { !habit.name.allSatisfy(\.isWhitespace) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("New habit").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondaryInk)
      InputField(text: $habit.name, placeholder: "Read a book", size: 24, weight: .bold, takesFocus: true) { key, _ in
        switch key {
        case .submit: save()
        case .escape: app.dismissOverlay()
        default: return false
        }
        return true
      }
      .padding(.top, 6).padding(.bottom, 14)
      Divider().overlay(Color.line)
      row("Repeat") { FrequencyPicker(frequency: $habit.frequency, isRaised: true) }.padding(.top, 10)
      row("Starts") { DayPill(title: "Start", day: Binding(get: { habit.start }, set: { habit.start = $0 ?? habit.start }), isRequired: true, isRaised: true) }
      row("Color") { TintPicker(tint: $habit.tint).padding(.leading, -7) }
      HStack(spacing: 8) {
        Spacer()
        Button("Cancel") { app.dismissOverlay() }.buttonStyle(BlockButtonStyle(isRaised: true)).keyboardShortcut(.cancelAction)
        Button("Create habit", action: save).buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(!canSave).opacity(canSave ? 1 : 0.4)
      }
      .padding(.top, 18)
    }
    .padding(22)
    .frame(maxWidth: 500)
    .floating(radius: 16)
    .onExitCommand { app.dismissOverlay() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("New habit")
  }
  private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Text(title).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 84, height: 32, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
    .padding(.vertical, 5)
  }
  private func save() {
    guard canSave else { return }
    habit.name = Habit.limited(habit.name.trimmingCharacters(in: .whitespacesAndNewlines), to: Habit.maxName)
    app.add(habit)
  }
}

/// On Home: what is due today, to check off right there.
struct TodaysHabits: View {
  let app: AppModel
  var body: some View {
    let habits = app.library.habits(on: app.today)
    if !habits.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          SectionHeading(title: "Habits")
          Spacer()
          Button("This week") {
            app.showsActivity = false
            app.show(.habits)
          }
          .buttonStyle(PillStyle()).focusable(false)
        }
        .padding(.bottom, 8)
        ForEach(habits) { habit in
          HStack(spacing: 12) {
            HabitDay(app: app, habit: habit, day: app.today, isSmall: true).frame(width: 22)
            Button { app.openHabit(habit.id) } label: {
              Text(habit.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: app.preferences.isCompact ? 38 : 48, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            StreakLabel(stats: HabitStats(habit, app.library.checkIns[habit.id] ?? [:], today: app.today), isPlain: true)
          }
          .padding(.trailing, 8)
          .contextMenu { HabitItems(app: app, habit: habit) }
          Divider().overlay(Color.line)
        }
      }
    }
  }
}
