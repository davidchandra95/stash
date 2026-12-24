import AppKit
import StashModel
import SwiftUI

/// A task being typed, in the quick add box or a field on a page.
@MainActor @Observable
final class Composer {
  struct Suggestion: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let color: Color
    let choose: () -> Void
  }
  struct Defaults {
    var isToday = false
    var priority = Priority.none
    var projectID: String?
    var schedule: (day: Day, time: Clock?)?
    /// A dragged selection takes precedence over the usual length for a new task.
    var calendarRange: CalendarWork?
    var calendarClock: CalendarClock?
    var tags: [String] = []
  }

  private(set) var draft: TaskDraft
  var showsDetails = false
  /// Counts the times the cursor should go to the description.
  private(set) var detailsFocus = 0
  /// Where to put the cursor next.
  var cursor: Int?
  private(set) var suggestions: [Suggestion] = []
  private(set) var highlighted = 0

  @ObservationIgnored private let library: Library
  @ObservationIgnored private var defaults: Defaults
  @ObservationIgnored private let newTasks: () -> Preferences.NewTasks
  @ObservationIgnored private let isEditing: Bool
  /// The draft before anything was typed or chosen.
  @ObservationIgnored private var blank: TaskDraft
  @ObservationIgnored private var position = 0
  /// Start of the `@`, `#` or `!!` whose list was closed.
  @ObservationIgnored private var closedList: Int?

  init(_ library: Library, _ defaults: Defaults = .init(), newTasks: @escaping () -> Preferences.NewTasks = { .init() }) {
    (self.library, self.defaults, self.newTasks, isEditing) = (library, defaults, newTasks, false)
    blank = Self.fresh(defaults, newTasks())
    draft = blank
  }
  /// To change a task.
  init(_ library: Library, editing task: TaskItem, clock: CalendarClock = .local) {
    (self.library, defaults, newTasks, isEditing) = (library, .init(calendarClock: clock), { .init() }, true)
    blank = TaskDraft(editing: task, today: clock.day(Date()))
    blank.setSchedule(clock.schedule(of: task))
    draft = blank
    showsDetails = !task.details.isEmpty
  }
  func apply(to task: inout TaskItem) {
    draft.apply(to: &task, in: defaults.calendarClock)
  }
  func follow(_ clock: CalendarClock) {
    guard !isEditing, defaults.calendarRange == nil, defaults.calendarClock != clock else { return }
    defaults.calendarClock = clock
    refresh()
  }
  private static func fresh(_ defaults: Defaults, _ usual: Preferences.NewTasks) -> TaskDraft {
    let priority = defaults.priority == .none ? usual.priority : defaults.priority
    let today = defaults.calendarClock?.day(Date()) ?? .today
    var draft = TaskDraft(due: defaults.isToday ? today : nil, priority: priority, length: usual.length, projectID: defaults.projectID, today: today)
    if let range = defaults.calendarRange {
      let clock = defaults.calendarClock ?? .local
      draft.setSchedule(range.schedule(in: clock) ?? Schedule(clock.span(range).last))
    }
    else if let (day, time) = defaults.schedule { draft.setSchedule(Schedule(day, time, to: time?.adding(minutes: usual.length))) }
    for tag in defaults.tags { draft.setTag(tag, true) }
    return draft
  }
  private func startOver() {
    blank = Self.fresh(defaults, newTasks())
    draft = blank
  }
  /// Takes on what was changed in Settings, unless something was typed already.
  func refresh() { if isUntouched { startOver() } }
  func reset() {
    startOver()
    (showsDetails, detailsFocus, suggestions, highlighted, closedList, position) = (false, 0, [], 0, nil, 0)
  }

  var text: String {
    get { draft.text }
    set {
      // The field may have been open since yesterday.
      if !isEditing, draft.isEmpty, draft.today != (defaults.calendarClock?.day(Date()) ?? .today) {
        let project = draft.projectID, details = draft.details
        startOver()
        (draft.projectID, draft.details) = (project, details)
      }
      draft.setText(newValue)
    }
  }
  var details: String {
    get { draft.details }
    set { draft.details = newValue }
  }
  func setProject(_ id: String?) {
    draft.projectID = id
    focusEnd()
  }
  func setSchedule(_ schedule: Schedule) {
    draft.setSchedule(schedule)
    focusEnd()
  }
  func setPriority(_ priority: Priority) {
    draft.setPriority(priority)
    focusEnd()
  }
  func setTag(_ tag: String, _ isOn: Bool) { draft.setTag(tag, isOn) }
  func setReminders(_ reminders: [Int]?) { draft.reminders = reminders }
  func removeTags() {
    for tag in draft.tags { draft.setTag(tag, false) }
    focusEnd()
  }
  func showDetails() {
    showsDetails = true
    detailsFocus += 1
  }
  /// Types a sign that opens its list, as if the person had typed it at the end.
  func insert(_ sign: String) {
    text += (text.isEmpty || text.last!.isWhitespace ? "" : " ") + sign
    focusEnd()
    closedList = nil
    cursorMoved(NSRange(location: cursor!, length: 0))
  }
  /// Nothing was typed or chosen yet.
  var isUntouched: Bool { !isEditing && !showsDetails && draft == blank }
  /// Moving the date shifts the whole span. Choosing an explicit time replaces it,
  /// just as in the task inspector. A cleared date leaves the task unscheduled.
  var work: CalendarWork? {
    let clock = defaults.calendarClock ?? .local
    guard let range = defaults.calendarRange, range.schedule(in: clock) == nil,
          let day = draft.due, draft.time == nil else { return nil }
    let last = clock.span(range).last
    return day == last ? range : range.shifted(days: last.days(until: day))
  }
  var workLabel: String? { work.map { (defaults.calendarClock ?? .local).span($0).label(draft.today) } }
  var invalidCalendarTime: Bool {
    guard let clock = defaults.calendarClock, draft.time != nil else { return false }
    return clock.work(draft.schedule) == nil
  }
  func leave() { cursor = InputField.leave }
  func focusEnd() { cursor = (draft.text as NSString).length }

  /// Returns the finished task and starts a new one. Nil when nothing was typed.
  func submit() -> TaskItem? {
    guard !draft.isEmpty, !invalidCalendarTime else { return nil }
    var task = draft.task()
    if let work = work ?? defaults.calendarClock?.work(task.schedule) { task.setCalendarWork(work) }
    reset()
    return task
  }

  /// Uses the keys that work the same everywhere a task is typed.
  func use(_ key: FieldKey, _ selection: NSRange) -> Bool {
    if !suggestions.isEmpty {
      switch key {
      case .up, .down:
        highlighted = (highlighted + (key == .up ? suggestions.count - 1 : 1)) % suggestions.count
        return true
      case .submit, .tab:
        suggestions[highlighted].choose()
        return true
      case .escape:
        closedList = trigger()?.range.location
        suggestions = []
        return true
      default: break
      }
    }
    // Backspace right after a marked word keeps the word as plain text.
    if key == .deleteBackward, selection.length == 0,
      let word = draft.words.first(where: { NSMaxRange($0.range) == selection.location })
    {
      draft.dismiss(word)
      return true
    }
    if key == .down {
      showDetails()
      return true
    }
    return false
  }

  // MARK: Lists for @, # and !!

  func cursorMoved(_ selection: NSRange) {
    position = selection.length == 0 ? selection.location : -1
    let trigger = trigger()
    if trigger == nil { closedList = nil }
    let old = suggestions.map(\.id)
    suggestions = trigger.map { $0.range.location == closedList ? [] : list(for: $0) } ?? []
    if suggestions.map(\.id) != old { highlighted = 0 }
  }
  private struct Trigger {
    let sign: String, query: String, range: NSRange
  }
  private static let pattern = try! NSRegularExpression(pattern: #"(?:^|\s)((@|#|!!)(\S*))$"#)
  private func trigger() -> Trigger? {
    let text = draft.text as NSString
    guard position >= 0, position <= text.length,
      let match = Self.pattern.firstMatch(in: draft.text, range: NSRange(location: 0, length: position))
    else { return nil }
    return Trigger(
      sign: text.substring(with: match.range(at: 2)), query: text.substring(with: match.range(at: 3)),
      range: match.range(at: 1))
  }
  private func list(for trigger: Trigger) -> [Suggestion] {
    switch trigger.sign {
    case "@":
      let inbox = Suggestion(id: "inbox", title: "Inbox", symbol: "inbox", color: .secondaryInk) { [weak self] in
        self?.finish(trigger) { $0.projectID = nil }
      }
      let projects = library.projects.map { project in
        Suggestion(id: project.id, title: project.name, symbol: "dot", color: project.tint.waves[0]) { [weak self] in
          self?.finish(trigger) { $0.projectID = project.id }
        }
      }
      return ([inbox] + projects)
        .filter { trigger.query.isEmpty || $0.title.localizedStandardContains(trigger.query) }
    case "#":
      return library.taskTags.filter { $0 != trigger.query.lowercased() && $0.hasPrefix(trigger.query.lowercased()) }
        .prefix(6).map { tag in
          Suggestion(id: tag, title: tag, symbol: "hash", color: .secondaryInk) { [weak self] in
            self?.finish(trigger, word: "#\(tag) ")
          }
        }
    default:
      guard trigger.query.isEmpty else { return [] }
      return [Priority.high, .medium, .low].map { priority in
        Suggestion(id: priority.label, title: priority.label, symbol: "flag.fill", color: priority.color) { [weak self] in
          self?.finish(trigger, word: "\(priority.word) ")
        }
      }
    }
  }
  private func finish(_ trigger: Trigger, word: String = "", _ change: (inout TaskDraft) -> Void = { _ in }) {
    position = draft.replace(trigger.range, with: word)
    change(&draft)
    suggestions = []
    cursor = position
  }
}

/// The field, its lists and the buttons for the rest of the task.
struct ComposerField: View {
  let composer: Composer
  let placeholder: String
  var size: CGFloat = 15
  var takesFocus = false
  let submit: () -> Void
  let escape: () -> Void
  var onFocus: (Bool) -> Void = { _ in }

  var body: some View {
    @Bindable var composer = composer
    InputField(
      text: $composer.text, placeholder: placeholder, size: size, marks: composer.draft.words.map(\.range),
      takesFocus: takesFocus, cursor: $composer.cursor, onCursor: composer.cursorMoved, onFocus: onFocus
    ) { key, selection in
      if composer.use(key, selection) { return true }
      switch key {
      case .submit: submit()
      case .escape: escape()
      default: return false
      }
      return true
    }
  }
}

struct ComposerSuggestions: View {
  let composer: Composer
  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(composer.suggestions.enumerated()), id: \.element.id) { index, item in
        Button(action: item.choose) {
          HStack(spacing: 10) {
            Icon(item.symbol, size: 15).foregroundStyle(item.color).frame(width: 18)
            Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Spacer()
          }
          .padding(.horizontal, 10)
          .frame(height: DropdownList.rowHeight)
        }
        .buttonStyle(RowButtonStyle(isSelected: index == composer.highlighted, radius: 8, isRaised: true))
        .help(item.title)
        .focusable(false)
      }
    }
  }
}

/// The same, floating below a field.
struct ComposerSuggestionList: View {
  let composer: Composer
  var body: some View {
    if !composer.suggestions.isEmpty {
      ComposerSuggestions(composer: composer)
        .padding(6)
        .background(Color.raised, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.raisedLine))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
        .frame(maxWidth: 320, alignment: .leading)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

/// The rest of the task being typed: a menu to add to it, and what it has so far.
struct ComposerChips: View {
  let composer: Composer
  let library: Library
  @State private var showsMenu = false
  @State private var showsDate = false
  @State private var showsTags = false
  @State private var showsReminders = false
  @State private var page = SchedulePicker.Page.calendar
  @Environment(ReminderCenter.self) private var center: ReminderCenter?

  var body: some View {
    let draft = composer.draft
    let project = library.project(draft.projectID)
    Flow(spacing: 6) {
      Button { showsMenu = true } label: {
        Hoverable { isHovered in
          Icon("plus", size: 16).foregroundStyle(Color.ink)
            .frame(width: 28, height: 28)
            .background(isHovered || showsMenu ? Color.raisedHover : .raisedFill, in: .circle)
            .contentShape(.circle)
        }
      }
      .buttonStyle(.plain).focusable(false)
      .help("Add to this task").accessibilityLabel("Add to this task")
      .popover(isPresented: $showsMenu, arrowEdge: .bottom) { menu }

      ChipFrame {
        Dropdown(width: 248) {
          MenuChoice.projects(library, draft.projectID) { composer.setProject($0) }
        } label: {
          Chip(title: project?.name ?? "Inbox", symbol: project == nil ? "inbox" : "dot", color: project?.tint.waves[0])
        }
        .accessibilityLabel("Project, \(project?.name ?? "Inbox")")
        .help(project?.name ?? "Inbox")
      }
      ChipFrame(clear: draft.due == nil ? nil : ("Remove date", { composer.setSchedule(Schedule()) })) {
        Button {
          page = .calendar
          showsDate = true
        } label: {
          Chip(title: composer.workLabel ?? draft.when ?? "Date",
               symbol: draft.repeats == nil ? "calendar-days" : "repeat", isSet: draft.due != nil, isClearable: draft.due != nil)
        }
        .buttonStyle(.plain)
        .help(composer.workLabel ?? draft.repeats?.label ?? draft.when ?? "Set date")
      }
      .popover(isPresented: $showsDate, arrowEdge: .bottom) { SchedulePicker(draft.schedule, page: page, today: draft.today, choose: composer.setSchedule) }
      .onChange(of: showsDate) { if !showsDate { composer.focusEnd() } }

      if draft.priority != .none {
        ChipFrame(clear: ("Remove priority", { composer.setPriority(.none) })) {
          Dropdown { MenuChoice.priorities(draft.priority) { composer.setPriority($0) } } label: {
            Chip(title: draft.priority.label, symbol: "flag.fill", color: draft.priority.color, isClearable: true)
          }
          .fixedSize()
          .accessibilityLabel("Priority, \(draft.priority.label)")
        }
      }
      if !draft.tags.isEmpty {
        ChipFrame(clear: ("Remove tags", composer.removeTags)) {
          Button { showsTags = true } label: { Chip(title: draft.tags.joined(separator: ", "), symbol: "hash", isClearable: true) }
            .buttonStyle(.plain)
        }
        .popover(isPresented: $showsTags, arrowEdge: .bottom) { TagPicker(library: library, tags: draft.tags, set: composer.setTag) }
        .onChange(of: showsTags) { if !showsTags { composer.focusEnd() } }
      }
      if draft.due != nil, draft.reminders != nil || showsReminders {
        let task = draft.task(), minutes = task.reminderMinutes(center?.defaults ?? .init())
        ChipFrame(clear: draft.reminders == nil ? nil : ("Use the usual reminder", { composer.setReminders(nil) })) {
          Button { showsReminders = true } label: {
            Chip(title: Reminders.summary(minutes, isTimed: task.isTimed), symbol: minutes.isEmpty ? "bell-off" : "bell", isClearable: draft.reminders != nil)
          }
          .buttonStyle(.plain)
        }
        .popover(isPresented: $showsReminders, arrowEdge: .bottom) { ReminderPicker(task: task) { composer.setReminders($0) } }
        .onChange(of: showsReminders) { if !showsReminders { composer.focusEnd() } }
      }
    }
    .lineLimit(1)
    .focusable(false)
  }
  /// Each row also shows what to type instead.
  private var menu: some View {
    VStack(spacing: 0) {
      item("Description", "text-align-start", "↓") { composer.showDetails() }
      item("Priority", "flag", "!!") { composer.insert("!!") }
      item("Tags", "hash", "#") { composer.insert("#") }
      item("Repeat", "repeat", nil) {
        page = .repeats
        showsDate = true
      }
      // Reminders count back from a date.
      if composer.draft.due != nil { item("Reminders", "bell", nil) { showsReminders = true } }
    }
    .padding(6)
    .frame(width: 210)
    .background(Color.raised)
  }
  private func item(_ title: String, _ symbol: String, _ key: String?, _ action: @escaping () -> Void) -> some View {
    Button {
      showsMenu = false
      // Once the menu is gone, so that the cursor ends up in the right place.
      DispatchQueue.main.async(execute: action)
    } label: {
      HStack(spacing: 10) {
        Icon(symbol, size: 16).foregroundStyle(Color.secondaryInk).frame(width: 18)
        Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink)
        Spacer()
        if let key {
          Text(key).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.secondaryInk)
            .frame(minWidth: 22, minHeight: 20).background(Color.raisedFill, in: .rect(cornerRadius: 5))
        }
      }
      .padding(.leading, 8).padding(.trailing, 6).frame(height: 34)
    }
    .buttonStyle(RowButtonStyle(radius: 8, isRaised: true)).focusable(false)
  }
}

/// Everything about a task being typed, on one left edge: its name, description, the rest, and the buttons.
/// It looks the same wherever a task is added or changed.
struct ComposerBox: View {
  let composer: Composer
  let library: Library
  let placeholder: String
  var size: CGFloat = 16
  /// Closed, only the name shows.
  var isOpen = true
  var takesFocus = true
  /// Lists push the rest down where they can't float over it.
  var floatsLists = true
  let action: (title: String, symbol: String)
  let submit: () -> Void
  let cancel: () -> Void
  var onFocus: (Bool) -> Void = { _ in }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ComposerField(composer: composer, placeholder: placeholder, size: size, takesFocus: takesFocus, submit: submit, escape: cancel, onFocus: onFocus)
      if isOpen {
        if composer.invalidCalendarTime {
          Text("The clocks skip this time. Choose another time.").font(.system(size: 13)).foregroundStyle(Color.late).padding(.top, 6)
        }
        if composer.showsDetails { DetailsField(composer: composer, submit: submit).padding(.top, 4) }
        if !floatsLists, !composer.suggestions.isEmpty { ComposerSuggestions(composer: composer).padding(.top, 8).padding(.horizontal, -6) }
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) { chips; Spacer(minLength: 8); buttons }
          VStack(alignment: .leading, spacing: 8) {
            chips
            HStack(spacing: 8) { Spacer(); buttons }
          }
        }
        .padding(.top, 10)
      }
    }
    .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, isOpen ? 10 : 12)
    .overlay(alignment: .top) { if floatsLists { ComposerSuggestionList(composer: composer).offset(y: size * 1.5 + 20) } }
  }
  private var chips: some View { ComposerChips(composer: composer, library: library) }
  @ViewBuilder private var buttons: some View {
    let isEmpty = composer.draft.isEmpty || composer.invalidCalendarTime
    IconButton(title: "Cancel (Escape)", symbol: "x", action: cancel)
    Button(action: submit) {
      Icon(action.symbol).foregroundStyle(isEmpty ? Color.secondaryInk : .paper)
        .frame(width: 36, height: 36).background(isEmpty ? Color.raisedFill : .ink, in: .rect(cornerRadius: 10))
    }
    .buttonStyle(.plain).focusable(false).disabled(isEmpty)
    .help("\(action.title) (Return)").accessibilityLabel(action.title)
  }
}

private struct Chip: View {
  let title: String
  let symbol: String
  var color: Color?
  var isSet = true
  var isClearable = false
  var body: some View {
    HStack(spacing: 6) {
      Icon(symbol, size: 14).foregroundStyle(color ?? .secondaryInk)
      Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(isSet ? Color.ink : .secondaryInk)
        .lineLimit(1).truncationMode(.middle)
    }
    .padding(.leading, 10).padding(.trailing, isClearable ? 0 : 10)
    .frame(height: 28)
    .contentShape(.rect)
  }
}
private struct ChipFrame<Content: View>: View {
  var clear: (title: String, action: () -> Void)?
  @ViewBuilder let content: Content
  var body: some View {
    Hoverable { isHovered in
      HStack(spacing: 0) {
        content
        if let clear { SmallClear(title: clear.title, action: clear.action) }
      }
      .frame(maxWidth: .infinity)
      // A stroke this thin breaks up where the ends begin, so the line is what a smaller shape leaves of a larger one.
      .background { Capsule().fill(Color.raisedLine).overlay(Capsule().fill(isHovered ? Color.raisedFill : .raised).padding(1)) }
    }
  }
}

/// Puts tags on a task, or makes new ones.
struct TagPicker: View {
  let library: Library
  let tags: [String]
  let set: (String, Bool) -> Void
  @State private var text = ""
  @State private var highlighted: Int?
  @Environment(\.dismiss) private var dismiss

  /// What was typed, the way a tag is written.
  private var typed: String? {
    let words = text.split(whereSeparator: { $0.isWhitespace || $0 == "#" }).joined(separator: "-")
    return words.isEmpty ? nil : SmartInput.tags(in: "#" + words).first?.value
  }
  var body: some View {
    let typed = typed
    let all = Set(library.taskTags + tags).sorted()
    let found = typed.map { typed in all.filter { $0.localizedStandardContains(typed) } } ?? all
    let choices = found + (typed.map { all.contains($0) ? [] : [$0] } ?? [])
    VStack(alignment: .leading, spacing: 8) {
      InputField(text: $text, placeholder: "Find or add a tag", takesFocus: true, onKey: { key, _ in
        switch key {
        case .up where !choices.isEmpty: highlighted = ((highlighted ?? 0) + choices.count - 1) % choices.count
        case .down where !choices.isEmpty: highlighted = ((highlighted ?? -1) + 1) % choices.count
        case .submit:
          if let highlighted, choices.indices.contains(highlighted) { choose(choices[highlighted]) }
          else if text.isEmpty { dismiss() }
        case .escape:
          if text.isEmpty { dismiss() } else { text = "" }
        default: return false
        }
        return true
      })
      .padding(.horizontal, 10).padding(.vertical, 6)
      .background(Color.raisedFill, in: .rect(cornerRadius: 9))
      if choices.isEmpty {
        Text("Type a name to add a tag").font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
          .padding(.leading, 8).frame(height: DropdownList.rowHeight)
      } else {
        ScrollViewReader { proxy in
          StashScrollView(rowInset: 5) {
            LazyVStack(spacing: 0) {
              ForEach(choices.indices, id: \.self) { index in
                let tag = choices[index], isOn = tags.contains(tag), isNew = index == found.count
                Button { choose(tag) } label: {
                  HStack(spacing: 8) {
                    Icon(isNew ? "plus" : "hash", size: 16).foregroundStyle(Color.secondaryInk)
                    Text(isNew ? "Add “\(tag)”" : tag).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if isOn { Icon("check", size: 16).foregroundStyle(Color.accent) }
                  }
                  .font(.system(size: 14, weight: .medium))
                  .padding(.horizontal, 9).frame(height: DropdownList.rowHeight).contentShape(.rect)
                }
                .buttonStyle(RowButtonStyle(isSelected: index == highlighted, radius: 7, isRaised: true))
                .focusable(false).help(tag).id(index)
                .accessibilityAddTraits(isOn ? .isSelected : [])
              }
            }
          }
          .frame(height: CGFloat(min(7, choices.count)) * DropdownList.rowHeight)
          .onChange(of: highlighted) { if let highlighted { proxy.scrollTo(highlighted) } }
          .onChange(of: text) { proxy.scrollTo(0, anchor: .top) }
        }
      }
    }
    .foregroundStyle(Color.ink)
    .padding(10)
    .frame(width: 230)
    .background(Color.raised)
    .onChange(of: text) { highlighted = text.isEmpty ? nil : 0 }
  }
  private func choose(_ tag: String) {
    set(tag, !tags.contains(tag))
    text = ""
    highlighted = nil
  }
}

/// Behind the box, so that its lists are not crossed by the border.
struct ComposerFrame: View {
  var isOpen = true
  var isRaised = false
  var outlined = false
  var body: some View {
    RoundedRectangle(cornerRadius: 12).fill(isOpen ? Color.raised : outlined ? .clear : isRaised ? .raisedFill : .fill)
      .strokeBorder(isOpen ? Color.ink : outlined ? .line : .clear, lineWidth: isOpen ? 2 : 1)
  }
}

/// The field on top of a task list. It opens up when it is used.
struct AddTaskField: View {
  let app: AppModel
  let placeholder: String
  /// On something that is as light as the closed field in the dark.
  private let isRaised: Bool
  private let outlined: Bool
  @State private var composer: Composer
  @State private var isOpen = false

  init(_ app: AppModel, _ placeholder: String, _ defaults: Composer.Defaults = .init(), isRaised: Bool = false, outlined: Bool = false) {
    (self.app, self.placeholder, self.isRaised) = (app, placeholder, isRaised)
    self.outlined = outlined
    _composer = State(initialValue: app.composer(defaults))
  }
  var body: some View {
    ComposerBox(
      composer: composer, library: app.library, placeholder: placeholder, isOpen: isOpen, takesFocus: false,
      action: ("Add task", "arrow-up"), submit: submit, cancel: close
    ) { isFocused in
      if isFocused { isOpen = true } else if composer.isUntouched { isOpen = false }
    }
    .background { ComposerFrame(isOpen: isOpen, isRaised: isRaised, outlined: outlined) }
    .zIndex(1)
    .onChange(of: app.preferences.newTasks) { composer.refresh() }
    .onChange(of: app.calendar.clock) { composer.follow(app.calendar.clock) }
  }
  /// Stays open for the next task.
  private func submit() {
    guard let task = composer.submit() else { return }
    app.add(task)
    composer.focusEnd()
  }
  private func close() {
    composer.reset()
    composer.leave()
    isOpen = false
  }
}

struct DetailsField: View {
  let composer: Composer
  let submit: () -> Void
  @FocusState private var isFocused: Bool
  var body: some View {
    @Bindable var composer = composer
    TextField("Description", text: $composer.details, axis: .vertical)
      .textFieldStyle(.plain)
      .font(.system(size: 14))
      .lineLimit(1...6)
      .focused($isFocused)
      .onChange(of: composer.detailsFocus, initial: true) {
        guard composer.detailsFocus > 0 else { return }
        // Asked for any sooner, it goes to the first field of the window instead.
        DispatchQueue.main.async {
          NSApp.keyWindow?.makeFirstResponder(nil)
          isFocused = true
        }
      }
      .onKeyPress(.upArrow) {
        guard composer.details.isEmpty else { return .ignored }
        composer.showsDetails = false
        composer.focusEnd()
        return .handled
      }
      .onSubmit(submit)
  }
}

/// Floats over whatever is open and goes away once the task is added.
struct QuickAdd: View {
  let app: AppModel
  var body: some View {
    ComposerBox(
      composer: app.quickComposer, library: app.library, placeholder: "Submit travel form by next Wed p1", size: 18, floatsLists: false,
      action: ("Add task", "arrow-up"), submit: submit, cancel: cancel
    )
    .padding(4)
    .frame(maxWidth: 600)
    .floating(radius: 16)
    .onExitCommand(perform: cancel)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("New task")
  }
  private func submit() {
    guard let task = app.quickComposer.submit() else { return }
    app.dismissOverlay()
    app.add(task)
  }
  private func cancel() {
    app.quickComposer.reset()
    app.dismissOverlay()
  }
}
extension View {
  func floating(radius: CGFloat) -> some View {
    background(Color.raised, in: .rect(cornerRadius: radius))
      .clipShape(.rect(cornerRadius: radius))
      .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.line))
      .shadow(color: .black.opacity(0.2), radius: 30, y: 14)
  }
}
