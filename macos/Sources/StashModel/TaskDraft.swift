import Foundation

/// A task while it is being typed, with the words that were understood in it.
public struct TaskDraft: Equatable {
  public enum Kind: Equatable, Sendable { case date, time, tag, priority }
  public struct Word: Equatable {
    public let kind: Kind
    public let range: NSRange
    public let text: String
  }
  public private(set) var text = ""
  public var details = ""
  public var projectID: String?
  public private(set) var words: [Word] = []
  public private(set) var due: Day?
  public private(set) var time: Clock?
  public private(set) var endTime: Clock?
  public private(set) var repeats: TaskRepeat?
  public private(set) var priority = Priority.none
  public private(set) var tags: [String] = []
  /// Nil is the usual ones.
  public var reminders: [Int]?

  public let today: Day
  /// Used when the text names no date or priority.
  private var defaultDue: Day?
  private var defaultPriority: Priority
  /// In minutes, for a time that was typed without an end.
  private var defaultLength: Int?
  /// Set in a menu. Words typed later win over them.
  private var pickedDue: Day?
  private var pickedTime: Clock?
  private var pickedEnd: Clock?
  private var pickedRepeat: TaskRepeat?
  private var pickedTags: [String] = []
  private var pickedPriority: Priority?
  /// Words that should stay plain text.
  private var dismissed: [(range: NSRange, text: String)] = []

  public init(due: Day? = nil, priority: Priority = .none, length: Int? = nil, projectID: String? = nil, today: Day = .today) {
    (defaultDue, defaultPriority, defaultLength, self.projectID, self.today) = (due, priority, length, projectID, today)
    read()
  }
  /// To change a task. What its title says stays plain text, whatever it looks like.
  public init(editing task: TaskItem, today: Day = .today) {
    (defaultPriority, self.today) = (.none, today)
    (text, details, projectID) = (task.title.replacingOccurrences(of: "\n", with: " "), task.details, task.projectID)
    (pickedDue, pickedTime, pickedEnd) = (task.due, task.time, task.endTime)
    pickedRepeat = task.repeats
    (pickedPriority, pickedTags, reminders) = (task.priority, task.tags, task.reminders)
    read()
    // Dismissing one date can reveal another.
    for _ in 0..<50 {
      guard let word = words.last else { break }
      dismiss(word)
    }
  }
  public static func == (a: TaskDraft, b: TaskDraft) -> Bool {
    a.text == b.text && a.details == b.details && a.projectID == b.projectID && a.words == b.words && a.due == b.due
      && a.time == b.time && a.endTime == b.endTime && a.repeats == b.repeats && a.priority == b.priority && a.tags == b.tags
      && a.reminders == b.reminders
  }

  public var title: String { SmartInput.title(text, without: words.map(\.range)) }
  public var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }
  /// Nil without a date.
  public var when: String? { TaskItem.when(due, time, endTime, today: today) }

  public mutating func setText(_ new: String) {
    let new = new.replacingOccurrences(of: "\n", with: " ")
    guard new != text else { return }
    moveDismissed(to: new)
    text = new
    read()
  }
  /// Keeps a word as plain text.
  public mutating func dismiss(_ word: Word) {
    dismissed.append((word.range, word.text))
    read()
  }
  public var schedule: Schedule { Schedule(due, time, to: endTime, repeats: repeats) }
  public mutating func setSchedule(_ schedule: Schedule) {
    // What was typed about it stays unless it says something else now.
    if schedule.day != due || schedule.time != time || schedule.endTime != endTime { remove([.date, .time]) }
    (defaultDue, pickedDue, pickedTime) = (nil, schedule.day, schedule.time)
    (pickedEnd, pickedRepeat) = (schedule.endTime, schedule.repeats)
    read()
  }
  public mutating func setPriority(_ priority: Priority) {
    remove([.priority])
    (defaultPriority, pickedPriority) = (.none, priority)
    read()
  }
  public mutating func setTag(_ tag: String, _ isOn: Bool) {
    while let word = words.last(where: { $0.kind == .tag && SmartInput.tags(in: $0.text).first?.value == tag }) { replace(word.range) }
    pickedTags.removeAll { $0 == tag }
    if isOn { pickedTags.append(tag) }
    read()
  }
  /// Takes out what was typed to find something in a menu. Returns where the cursor goes.
  @discardableResult
  public mutating func replace(_ range: NSRange, with word: String = "") -> Int {
    let ns = text as NSString
    let before = ns.substring(to: range.location)
    var after = ns.substring(from: NSMaxRange(range))
    if word.isEmpty, before.isEmpty || before.last!.isWhitespace { after = String(after.drop(while: \.isWhitespace)) }
    setText(before + word + after)
    return ((before + word) as NSString).length
  }

  public func task(created: Date = Date()) -> TaskItem {
    var task = TaskItem(title: title, created: created)
    apply(to: &task)
    return task
  }
  public func apply(to task: inout TaskItem, in clock: CalendarClock? = nil) {
    task.title = title
    task.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
    task.projectID = projectID
    if let clock {
      if let changed = clock.setting(schedule, on: task) { task = changed }
    } else {
      task.schedule = schedule
    }
    (task.priority, task.tags, task.reminders) = (priority, tags, reminders)
  }

  private mutating func remove(_ kinds: [Kind]) {
    // Removing one date can reveal another, which was not the last one before.
    for _ in 0..<20 {
      guard let word = words.last(where: { kinds.contains($0.kind) }) else { return }
      replace(word.range)
    }
  }
  private mutating func read() {
    let dismissed = dismissed
    func isFree(_ range: NSRange, _ text: String) -> Bool { !dismissed.contains { $0.range == range && $0.text == text } }
    let allTags = SmartInput.tags(in: text)
    func isOutsideTags(_ range: NSRange) -> Bool { !allTags.contains { NSIntersectionRange($0.range, range).length > 0 } }

    let foundTags = allTags.filter { isFree($0.range, $0.text) }
    let date = SmartInput.dates(in: text, today: today).last { isFree($0.range, $0.text) && isOutsideTags($0.range) }
    let clock = SmartInput.times(in: text).last { isFree($0.range, $0.text) && isOutsideTags($0.range) }
    let level = SmartInput.priorities(in: text).last { isFree($0.range, $0.text) }

    words = foundTags.map { Word(kind: .tag, range: $0.range, text: $0.text) }
    if let date { words.append(Word(kind: .date, range: date.range, text: date.text)) }
    if let clock { words.append(Word(kind: .time, range: clock.range, text: clock.text)) }
    if let level { words.append(Word(kind: .priority, range: level.range, text: level.text)) }
    words.sort { $0.range.location < $1.range.location }

    due = date?.value ?? pickedDue ?? defaultDue ?? (clock == nil ? nil : today)
    time = clock?.value.start ?? (due == nil ? nil : pickedTime)
    endTime = clock.map { $0.value.end ?? $0.value.start.adding(minutes: defaultLength) } ?? (time == nil ? nil : pickedEnd)
    repeats = due == nil ? nil : pickedRepeat
    priority = level?.value ?? pickedPriority ?? defaultPriority
    tags = (pickedTags + foundTags.map(\.value)).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
  }
  /// Dismissed words stay dismissed when the text around them changes.
  private mutating func moveDismissed(to new: String) {
    let a = Array(text.utf16), b = Array(new.utf16)
    var start = 0
    while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
    var oldEnd = a.count, newEnd = b.count
    while oldEnd > start, newEnd > start, a[oldEnd - 1] == b[newEnd - 1] { (oldEnd, newEnd) = (oldEnd - 1, newEnd - 1) }
    dismissed = dismissed.compactMap { word in
      if NSMaxRange(word.range) <= start { return word }
      guard word.range.location >= oldEnd else { return nil }
      return (NSRange(location: word.range.location + newEnd - oldEnd, length: word.range.length), word.text)
    }
  }
}
