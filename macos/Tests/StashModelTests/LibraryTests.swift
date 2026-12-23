import Foundation
import Testing

@testable import StashDocument
@testable import StashModel

@MainActor
struct LibraryTests {
  private let now = Day("2026-12-23")!.date
  private var today: Day { Day(now) }

  @Test func calculatesDays() {
    // Compared with Foundation, across leap years and both ends of the range.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let start = calendar.date(from: DateComponents(year: 1999, month: 12, day: 25))!
    var day = Day(1999, 12, 25)!
    for index in 0..<12_000 {
      let date = calendar.date(byAdding: .day, value: index, to: start)!
      #expect(day == Day(date, calendar: calendar))
      #expect(day.weekday == calendar.component(.weekday, from: date) - 1)
      #expect(Day(1999, 12, 25)!.days(until: day) == index)
      day = day.adding(days: 1)!
    }
    #expect(Day(2027, 1, 31)!.adding(months: 1) == Day(2027, 2, 28))
    #expect(Day(2028, 2, 29)!.adding(months: 12) == Day(2029, 2, 28))
    #expect(Day(9999, 12, 31)!.adding(days: 1) == nil)
    #expect(Day("2027-02-29") == nil && Day("2027-2-9") == nil)
  }

  @Test func opensTheSample() throws {
    let library = try Library.sample(now: now)
    #expect(library.recentNotes.first?.title == "A garden journal")
    #expect(library.recentNotes.count == 11 && library.notes(in: .trash).count == 1)
    for note in library.notes {
      try note.content!.check()
      for id in note.notebookIDs { #expect(library.notebook(id) != nil) }
      let copy = try Node(json: note.content!.json)
      #expect(copy == note.content!)
    }
    #expect(library.note("garden")?.progress == .init(done: 1, total: 4))
    #expect(library.note("garden")?.text.contains("evening . Before") == false)
    for task in library.tasks where task.projectID != nil { #expect(library.project(task.projectID) != nil) }
  }

  @Test func filtersAndSortsNotes() throws {
    let library = try Library.sample(now: now)
    let personal = library.notes(in: .notebook("personal")).map(\.id)
    #expect(personal == ["garden", "letter"], "A notebook includes the ones inside it")
    #expect(library.notes(in: .notebook("beds")).map(\.id) == ["garden"])
    #expect(library.root(of: "beds") == "personal")
    #expect(Set(library.notes(in: .quickAccess).map(\.id)) == ["garden", "week"])
    var filter = NoteFilter()
    filter.isPinned = true
    #expect(library.notes(in: .all, filter: filter).map(\.id) == ["garden", "small"])
    filter = NoteFilter()
    filter.status = .onHold
    filter.hasOpenTasks = true
    #expect(library.notes(in: .all, filter: filter).map(\.id) == ["kitchen"])
    let titles = library.notes(in: .all, sort: .title).map(\.title)
    let ordered = titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    #expect(titles == ordered)
    #expect(library.notes(in: .all, sort: .pinned).prefix(3).map(\.isPinned) == [true, true, false])
  }

  @Test func groupsTasks() throws {
    let library = try Library.sample(now: now)
    let sections = library.sections(.today, today: today)
    #expect(sections.map(\.title) == ["Overdue", "Today"])
    #expect(sections[1].tasks.map(\.title) == [
      "Water the tomatoes", "Send the project outline", "Call the shelf supplier", "Read one chapter",
    ])
    #expect(library.count(.today, today: today) == 5)
    #expect(library.sections(.next7, today: today).map(\.title) == ["Overdue", "Today", "Tomorrow", "Fri 25 Dec", "Sat 26 Dec"])
    let inbox = library.sections(.inbox, today: today).flatMap(\.tasks)
    #expect(inbox.count == 4 && !inbox.contains { $0.projectID != nil || $0.isDone })
    #expect(library.sections(.completed, today: today).first?.tasks.count == 3)

    let id = sections[1].tasks[0].id
    library.updateTask(id) { $0.completed = now }
    #expect(library.sections(.today, today: today).last?.title == "Done")
    let removed = try #require(library.deleteTask(id))
    #expect(library.task(id) == nil)
    library.add(removed)
    #expect(library.task(id) == removed)
  }

  @Test func ordersByHand() throws {
    let library = Library(tasks: ["a", "b", "c", "d"].map { TaskItem(id: $0, title: $0, created: now) })
    func inbox() -> String { library.sections(.inbox, today: today).flatMap(\.tasks).map(\.id).joined() }
    #expect(inbox() == "abcd")
    library.add(TaskItem(id: "e", title: "e", created: now))
    #expect(inbox() == "eabcd", "A new task goes on top")
    library.place("d", after: "a", before: "b")
    #expect(inbox() == "eadbc")
    library.place("e", after: "c", before: nil)
    library.place("c", after: nil, before: "a")
    #expect(inbox() == "cadbe")
    // Always into the same gap, until there is no number left between.
    for index in 0..<200 { library.place(index % 2 == 0 ? "d" : "b", after: "a", before: index % 2 == 0 ? "b" : "d") }
    #expect(inbox() == "cabde")
    library.add(TaskItem(id: "f", title: "f", created: now))
    #expect(inbox() == "fcabde")
    library.add(Project(id: "p", name: "P", tint: .blue))
    let before = try #require(library.task("a"))
    library.updateTask("d") { $0.projectID = "p" }
    library.updateTask("a") { $0.projectID = "p" }
    #expect(library.tasks(in: "p").map(\.id) == ["d", "a"], "A moved task goes last")
    library.restore(before)
    #expect(inbox() == "fcabe", "Undo brings back its place")
  }

  @Test func ordersADayByHand() throws {
    let library = Library(tasks: [("plain", nil), ("ten", "10:00"), ("noon", "12:00"), ("eight", "20:00")].map { id, time in
      var task = TaskItem(id: id, title: id, created: now)
      (task.due, task.time) = (today, time.flatMap { Clock($0) })
      return task
    })
    let tomorrow = today.adding(days: 1)!
    func day(_ title: String = "Today") -> [String] {
      library.sections(.next7, today: today).first { $0.title == title }?.tasks.map(\.id) ?? []
    }
    func add(_ id: String, _ time: String?) {
      var task = TaskItem(id: id, title: id, created: now)
      (task.due, task.time) = (today, time.flatMap { Clock($0) })
      library.add(task)
    }
    #expect(day() == ["plain", "ten", "noon", "eight"])
    library.arrange(["eight", "ten", "plain", "noon"], on: today)
    #expect(day() == ["eight", "ten", "plain", "noon"], "Any order, whatever the times")
    add("eleven", "11:00")
    add("new", nil)
    #expect(day() == ["new", "eleven", "eight", "ten", "plain", "noon"])
    library.updateTask("ten") { $0.priority = .high }
    #expect(day() == ["new", "eleven", "eight", "ten", "plain", "noon"])
    library.updateTask("ten") { $0.time = Clock("21:00") }
    #expect(day().last == "ten", "A new time finds its own place")
    let before = try #require(library.task("noon"))
    library.arrange(["noon"], on: tomorrow)
    #expect(day("Tomorrow") == ["noon"] && library.task("noon")?.time == Clock("12:00"))
    library.restore(before)
    #expect(day() == ["new", "eleven", "eight", "plain", "noon", "ten"])
    #expect(library.sections(.today, today: today).last?.order == .onDay(today))
  }

  @Test func editsATaskAsText() throws {
    var task = TaskItem(id: "x", title: "Read p1 of the Sunday paper #news today", created: now)
    (task.due, task.time, task.endTime) = (today, Clock("9:00"), Clock("10:30"))
    (task.priority, task.tags, task.details, task.projectID) = (.low, ["home"], "Twice", "beds")
    var draft = TaskDraft(editing: task, today: today)
    var same = task
    draft.apply(to: &same)
    #expect(same == task, "Opening and saving changes nothing")
    draft.setText(task.title + " tomorrow p2 #errands")
    draft.apply(to: &same)
    #expect(same.title == task.title && same.due == today.adding(days: 1) && same.priority == .medium)
    #expect(same.tags == ["home", "errands"] && same.time == Clock("9:00") && same.endTime == Clock("10:30"))
    draft.setTag("home", false)
    draft.setTag("errands", false)
    #expect(draft.tags.isEmpty && !draft.text.contains("#errands") && draft.text.contains("#news"))
    draft.setTag("garden", true)
    var schedule = draft.schedule
    schedule.setDay(today)
    draft.setSchedule(schedule)
    #expect(draft.tags == ["garden"] && draft.endTime == Clock("10:30") && draft.due == today)
    schedule.setTime(Clock("11:00"))
    draft.setSchedule(schedule)
    #expect(draft.endTime == Clock("12:30"), "The end moves along")
    draft.setSchedule(Schedule())
    #expect(draft.due == nil && draft.time == nil)
  }

  @Test func searches() throws {
    let library = try Library.sample(now: now)
    #expect(library.search("soup").notes.first?.id == "soup", "Titles come before text")
    #expect(library.search("squash roast").notes.map(\.id) == ["soup"])
    #expect(library.search("#garden").notes.map(\.id) == ["garden", "rain"])
    #expect(library.search("workshop").tasks.last?.isDone == true, "Done tasks come last")
    #expect(library.search("zzz").isEmpty)
  }

  @Test func understandsTaskText() {
    var draft = TaskDraft(today: today)
    draft.setText("Submit travel form by next Wed p1 #work")
    #expect(draft.title == "Submit travel form")
    #expect(draft.due == Day("2026-12-30") && draft.priority == .high && draft.tags == ["work"])
    #expect(draft.when == "Wed 30 Dec")
    draft.setText("Call the plumber 3pm")
    #expect(draft.when == "Today, 15:00", "A time alone means today")
    draft.setText("Lunch tomorrow 12:30-13:45")
    #expect(draft.when == "Tomorrow, 12:30 to 13:45")
    draft.setText("tomorrow")
    #expect(draft.title == "tomorrow", "A task always has a title")
  }

  @Test func keepsDismissedWordsAsText() throws {
    var draft = TaskDraft(today: today)
    draft.setText("Watch Sunday today")
    #expect(draft.due == today)
    draft.dismiss(try #require(draft.words.last))
    #expect(draft.due == Day("2026-12-27"), "The date before it counts instead")
    draft.dismiss(try #require(draft.words.last))
    #expect(draft.due == nil && draft.title == "Watch Sunday today")
    // One change at a time, as when typing.
    draft.setText("Please Watch Sunday today")
    draft.setText("Please Watch Sunday today at noon")
    #expect(draft.due == nil, "It stays text when words around it change")
    draft.setText("Please Watch Sunday today at noon tomorrow")
    #expect(draft.due == today.adding(days: 1))
  }

  @Test func combinesMenusAndText() {
    var draft = TaskDraft(due: today, today: today)
    draft.setText("Pay rent on friday 9am")
    draft.setSchedule(Schedule(Day("2027-01-02"), Clock("08:00")))
    #expect(draft.text == "Pay rent ")
    #expect(draft.when == "Sat 2 Jan, 8:00" || draft.when == "2 Jan 2027, 8:00")
    draft.setText("Pay rent tomorrow")
    #expect(draft.due == today.adding(days: 1), "Words typed later win")
    draft.setSchedule(Schedule())
    #expect(draft.due == nil && draft.time == nil)
    draft.setText("Pay rent p2")
    draft.setPriority(.none)
    #expect(draft.priority == .none && draft.title == "Pay rent")
    draft.setText("Pay @wor now")
    #expect(draft.replace(NSRange(location: 4, length: 4)) == 4)
    #expect(draft.text == "Pay now")
  }
}
