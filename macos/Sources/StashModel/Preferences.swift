import Foundation

/// What the user chose in Settings. It belongs to this Mac and doesn't sync.
public struct Preferences: Equatable, Sendable {
  public enum Mode: String, CaseIterable, Sendable { case system, light, dark, paper = "sepia" }
  public enum Accent: String, CaseIterable, Sendable { case blue, violet, teal, coral, pink }
  public enum NoteFont: String, Sendable { case sans, serif, mono }
  public enum TextSize: Sendable { case small, medium, large }
  public enum WritingWidth: Sendable { case narrow, normal, wide }
  public enum LineSpacing: Sendable { case tight, normal, airy }

  public var mode = Mode.system
  public var accent = Accent.blue
  /// Lower rows in the lists of tasks and notes.
  public var isCompact = false
  /// Starts with the note that was open last instead of Home.
  public var startsWithLastNote = false
  public var lastNoteID: String?
  public var showsCounts = true
  public var hasMotion = true
  public var showsMenuBarIcon = true

  public var noteFont = NoteFont.sans
  /// Paper starts with its own accent and type without replacing the usual choices.
  public var paperAccent = Accent.coral
  public var paperNoteFont = NoteFont.serif
  public var activeAccent: Accent {
    get { mode == .paper ? paperAccent : accent }
    set { if mode == .paper { paperAccent = newValue } else { accent = newValue } }
  }
  public var activeNoteFont: NoteFont {
    get { mode == .paper ? paperNoteFont : noteFont }
    set { if mode == .paper { paperNoteFont = newValue } else { noteFont = newValue } }
  }
  public var textSize = TextSize.medium
  public var writingWidth = WritingWidth.normal
  public var lineSpacing = LineSpacing.normal
  public var usesMarkdownShortcuts = true
  /// Absent means default. An empty binding explicitly disables a shortcut.
  public var shortcuts: [String: String] = [:]
  public var checksSpelling = true
  public var alwaysShowsToolbar = false
  public var isTypewriter = false

  /// Where a new note goes when no notebook is open.
  public var noteNotebookID: String?
  public var noteStatus: NoteStatus?

  public struct NewTasks: Equatable, Sendable {
    public var priority = Priority.none
    /// In minutes, for a task with a time but no end. Nil gives it no end.
    public var length: Int?
    public init() {}
  }
  public var newTasks = NewTasks()

  public var reminders = ReminderDefaults()
  /// When the list of reminders was last looked at.
  public var remindersSeen: Date?

  public struct Calendar: Equatable, Sendable {
    /// 0 is Sunday, 1 is Monday.
    public var firstWeekday = 1
    /// In points.
    public var hourHeight = 54
    public var showsDone = true
    public var view = CalendarView.week
    public var dayCount = 5
    public var weekCount = 2
    /// Nil follows this Mac, including when travelling.
    public var displayZone: String?
    public var hours = CalendarHours.full
    public var clock: CalendarClock { CalendarClock(CalendarClock.named(displayZone) ?? .current) }

    public struct Split: Equatable, Sendable {
      public var isOpen = false
      public var width = 460
      public var view = CalendarView.day
      public var dayCount = 3
      public var weekCount = 2
      public init() {}
    }
    public var split = Split()
    public init() {}
  }
  public var calendar = Calendar()

  /// The filters in Tasks, in the order they were made.
  public var filters: [TaskFilter] = []

  public init() {}
}

/// Minutes before a task, for tasks without reminders of their own. Nil is no reminder.
public struct ReminderDefaults: Equatable, Sendable {
  public var timed: Int? = 0
  public var allDay: Int? = 0
  public init(timed: Int? = 0, allDay: Int? = 0) { (self.timed, self.allDay) = (timed, allDay) }
}
