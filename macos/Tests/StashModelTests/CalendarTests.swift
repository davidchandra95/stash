import Foundation
import Testing

@testable import StashModel

@MainActor
struct CalendarTests {
  private let today = Day("2026-12-23")!

  @Test func displayClockMovesInstantsButNeverDateOnlyTasks() throws {
    let tokyo = CalendarClock(try #require(TimeZone(identifier: "Asia/Tokyo")))
    let ny = CalendarClock(try #require(TimeZone(identifier: "America/New_York")))
    let dates = today.following(6)
    var task = TaskItem(title: "Call the team")
    task.due = dates[4]
    task.place(.time(dates[1], minute: 13 * 60 + 30), fromTray: true, in: tokyo, defaultLength: 90)
    let before = task
    let items = CalendarLayout.entries([task], days: dates, showsDone: true, in: ny)
    #expect(items.keys.sorted() == [today, dates[1], dates[4]])
    let first = try #require(CalendarLayout.blocks([task], on: today, in: ny).first)
    #expect(first.start == 1410 && first.until == 1440 && !first.endsHere)
    let second = try #require(CalendarLayout.blocks([task], on: dates[1], in: ny).first)
    #expect(second.start == 0 && second.until == 60 && second.isContinued)
    let bars = CalendarLayout.allDayBars(items, days: dates, in: ny)
    #expect(bars.map(\.column) == [4])
    #expect(CalendarLayout.blocks([task], on: dates[1], in: tokyo).first?.start == 810)
    #expect(task == before)
    task.place(.day(dates[2]), from: dates[1], in: ny)
    #expect(ny.span(of: task)?.first == dates[1] && ny.span(of: task)?.from == Clock("23:30"))
    #expect(task.due == dates[4])
    task.unschedule(in: ny)
    #expect(task.work == nil && task.time == nil && task.due == dates[4])
    task.place(.allDay(today), fromTray: true, in: tokyo)
    #expect(ny.span(of: task)?.first == today && tokyo.span(of: task)?.last == today)
  }

  @Test func listDatesAndPickerUseTheCalendarClockWithoutChangingTheTask() throws {
    let tokyo = CalendarClock(try #require(TimeZone(identifier: "Asia/Tokyo")))
    let ny = CalendarClock(try #require(TimeZone(identifier: "America/New_York")))
    let tomorrow = today.adding(days: 1)!
    let inTokyo = Schedule(tomorrow, Clock("09:15"), to: Clock("10:45"))
    var task = TaskItem(title: "Review")
    task.setCalendarWork(try #require(tokyo.work(inTokyo)))
    let library = Library(tasks: [task])
    let original = try #require(library.task(task.id))
    var filter = TaskFilter(name: "Due today")
    filter.dates = [.today]
    for (clock, expected) in [(ny, 1), (tokyo, 0)] {
      let dates = TaskDates(library.tasks, in: clock)
      #expect(library.count(.today, today: today, dates: dates) == expected)
      #expect(library.count(filter, today: today, dates: dates) == expected)
      #expect(library.sections(filter, today: today, dates: dates).count == expected)
      #expect(library.sections(.next7, today: today, dates: dates).first?.tasks == [original])
      #expect(library.task(task.id) == original)
      #expect(clock.setting(clock.schedule(of: original), on: original) == original)
    }
    let inNewYork = Schedule(today, Clock("19:15"), to: Clock("20:45"))
    #expect(ny.schedule(of: original) == inNewYork)
    #expect(tokyo.schedule(of: original) == inTokyo)
    let later = Schedule(today, Clock("20:15"), to: Clock("21:45"))
    let edited = try #require(ny.setting(later, on: original))
    #expect(edited.moment == original.moment?.addingTimeInterval(3600))
    #expect(tokyo.schedule(of: edited).time == Clock("10:15"))
    let dateOnly = try #require(ny.setting(Schedule(today), on: edited))
    #expect(dateOnly.due == today && dateOnly.calendarWork == nil)
    library.arrange([task.id], on: today, in: ny)
    #expect(library.task(task.id)?.moment == original.moment)
    library.arrange([task.id], on: tomorrow, in: ny)
    let moved = try #require(library.task(task.id))
    #expect(ny.schedule(of: moved) == Schedule(tomorrow, Clock("19:15"), to: Clock("20:45")))
    #expect(ny.setting(Schedule(Day("2026-03-08"), Clock("02:30")), on: task) == nil)
  }

  @Test func dayListsAnchorOvernightWorkAndKeepOtherDeadlines() throws {
    let zone = CalendarClock(try #require(TimeZone(identifier: "Asia/Tokyo")))
    let days = today.following(5)
    let night = Schedule(today, Clock("23:15"), to: Clock("00:30"))
    var task = TaskItem(title: "Night shift")
    task.setCalendarWork(try #require(zone.work(night)))
    #expect(zone.due(of: task) == days[1] && zone.schedule(of: task) == night)
    task.moveDue(to: days[3], in: zone)
    #expect(zone.span(of: task)?.first == days[2] && zone.span(of: task)?.last == days[3])
    #expect(zone.schedule(of: task).time == night.time)
    var planned = TaskItem(title: "Independent")
    planned.due = days[2]
    planned.setCalendarWork(try #require(zone.work(night, linked: false)))
    let work = planned.work
    planned.moveDue(to: days[4], in: zone)
    #expect(planned.due == days[4] && planned.work == work)
    let changed = try #require(zone.setting(Schedule(days[3]), on: planned))
    #expect(changed.work == work && changed.due == days[3])
  }

  @Test func dayMovesAndRepeatsKeepTheSourceClockAcrossDST() throws {
    let ny = CalendarClock(try #require(TimeZone(identifier: "America/New_York")))
    let tokyo = CalendarClock(try #require(TimeZone(identifier: "Asia/Tokyo")))
    let saturday = Day("2026-03-07")!, sunday = Day("2026-03-08")!, monday = Day("2026-03-09")!
    let work = try #require(ny.work(Schedule(saturday, Clock("11:00"), to: Clock("12:00"))))
    var task = TaskItem(title: "Weekly call")
    task.setCalendarWork(work)
    #expect(tokyo.schedule(of: task).time == Clock("01:00"))
    task.moveDue(to: monday, in: tokyo)
    #expect(ny.schedule(of: task) == Schedule(sunday, Clock("11:00"), to: Clock("12:00")))
    #expect(tokyo.schedule(of: task) == Schedule(monday, Clock("00:00"), to: Clock("01:00")))
    task.due = monday
    task.setCalendarWork(CalendarWork(work.period, linked: false))
    task.repeats = .init(.day)
    let library = Library(tasks: [task])
    let now = try #require(ny.instant(saturday, minute: 12 * 60))
    let done = try #require(library.complete(task.id, now: now))
    let next = try #require(library.task(task.id))
    #expect(done.work == task.work && done.due == monday && done.isDone)
    #expect(next.due == monday.adding(days: 1) && !next.isDone)
    #expect(ny.span(of: next)?.first == sunday && ny.span(of: next)?.from == Clock("11:00"))
    #expect(next.moment == now.addingTimeInterval(22 * 3600))
  }

  @Test func repeatedHourAndLegacyDueTimesStayDistinct() throws {
    let ny = CalendarClock(try #require(TimeZone(identifier: "America/New_York")))
    let tokyo = CalendarClock(try #require(TimeZone(identifier: "Asia/Tokyo")))
    let date = Day("2026-11-01")!
    let first = try #require(ny.instant(date, minute: 90))
    let second = first.addingTimeInterval(3600)
    #expect(ny.time(second) == ny.time(first))
    var appointment = TaskItem(title: "Second occurrence")
    appointment.setCalendarWork(CalendarWork(.timed(second, nil, zone: ny.zone.identifier), linked: true))
    #expect(appointment.moment == second && appointment.work != nil)
    #expect(ny.setting(ny.schedule(of: appointment), on: appointment)?.moment == second)
    #expect(tokyo.span(of: appointment)?.from == Clock("15:30"))
    var legacy = TaskItem(title: "Floating due time")
    legacy.schedule = Schedule(date, Clock("01:30"))
    legacy.floatingTime = true
    for clock in [ny, tokyo] {
      #expect(clock.span(of: legacy)?.from == Clock("01:30"))
      #expect(clock.schedule(of: legacy) == legacy.schedule)
      #expect(clock.setting(legacy.schedule, on: legacy) == legacy)
    }
  }

  @Test func calendarHandlesClockChangesAndHiddenHours() throws {
    let ny = CalendarClock(try #require(TimeZone(identifier: "America/New_York")))
    let spring = Day("2026-03-08")!
    #expect(ny.instant(spring, minute: 150) == nil)
    #expect(ny.instant(spring, minute: 1440) == ny.instant(spring.adding(days: 1)!, minute: 0))
    let morning = try #require(CalendarWork.selection(from: spring, minute: 90, through: spring, minute: 195, in: ny))
    #expect(ny.span(morning).from == Clock("01:30") && ny.span(morning).until == Clock("03:30"))
    let moved = try #require(morning.resized(.end, to: spring, minute: 240, in: ny))
    #expect(ny.span(moved).until == Clock("04:00"))
    let hours = CalendarHours(first: 8, last: 18)
    #expect(hours.cell(0) == 480 && hours.cell(1400) == 1065)
    #expect(hours.contains(480) && !hours.contains(1080))
    for (start, end, visible) in [(475, nil, false), (440, 480, false), (460, 481, true),
                                  (480, nil, true), (1079, 1150, true), (1080, nil, false)] {
      var task = TaskItem(title: "Boundary")
      task.due = today
      task.time = Clock(minutes: start)
      task.endTime = end.flatMap { Clock(minutes: $0) }
      let block = try #require(CalendarLayout.blocks([task], on: today).first)
      #expect(hours.isVisible(block) == visible)
      let range = hours.bounds(block, minimumMinutes: 23)
      #expect(visible ? range.count >= 23 : range.isEmpty)
      #expect(range.lowerBound >= hours.start && range.upperBound <= hours.end)
    }
    var outside = TaskItem(title: "Before work")
    outside.schedule = Schedule(today, Clock("07:59"))
    var first = TaskItem(title: "First visible")
    first.schedule = Schedule(today, Clock("08:00"), to: Clock("08:15"))
    let blocks = CalendarLayout.blocks([outside, first], on: today, minimumMinutes: 23, during: hours)
    #expect(blocks.last?.lanes == 1 && blocks.last?.lane == 0)
  }

  /// Lays out the same made-up tasks and projects as the current app and compares everything.
  @Test func matchesTheCurrentApp() throws {
    let committed = URL(filePath: #filePath).appending(path: "../../../../fixtures/tasks/calendar.json").standardizedFileURL
    let url = ProcessInfo.processInfo.environment["STASH_CALENDAR_FIXTURE"].map { URL(filePath: $0) } ?? committed
    let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
    var different: [String: (count: Int, example: String)] = [:], moves = 0, blocks = 0
    for (index, entry) in cases.enumerated() {
      let rows = { (key: String) in entry[key] as! [[Any]] }
      let line = { (row: [Any]) in row.map { $0 is NSNull ? "-" : "\($0)" }.joined(separator: " ") }
      func compare(_ what: String, _ mine: [String], _ theirs: [String]) {
        guard mine != theirs else { return }
        different[what] = ((different[what]?.count ?? 0) + 1, different[what]?.example ?? "case \(index)\n \(mine)\n \(theirs)")
      }
      let today = Day(entry["today"] as! String)!, firstWeekday = entry["firstDay"] as! Int
      let tasks = rows("tasks").map { row in
        var task = TaskItem(id: row[0] as! String, title: "", created: .distantPast)
        task.due = (row[1] as? String).flatMap { Day($0) }
        (task.time, task.endTime) = ((row[2] as? String).flatMap { Clock($0) }, (row[3] as? String).flatMap { Clock($0) })
        task.isStarted = row[4] as? String == "doing"
        task.completed = row[4] as? String == "done" ? .distantPast : nil
        task.projectID = row[5] as? String
        return task
      }
      let days = CalendarView.week.days(around: today, firstWeekday: firstWeekday)
      let laidOut = days.flatMap { CalendarLayout.blocks(tasks, on: $0, minimumMinutes: entry["minimum"] as! Int) }
      blocks += laidOut.count
      compare(
        "blocks", laidOut.map { "\($0.task.id) \($0.day.text) \($0.start) \($0.end) \($0.lane) \($0.lanes)" }.sorted(),
        rows("timed").map(line).sorted())
      compare(
        "all day", tasks.filter { $0.time == nil && days.contains($0.due!) }.map { "\($0.id) \($0.due!.text)" }.sorted(),
        rows("allDay").map(line).sorted())
      for move in entry["moves"] as! [[String: Any]] {
        moves += 1
        let number = { (key: String) in move[key] as! Int }
        let task = tasks.first { $0.id == move["id"] as! String }!, target = Day(move["target"] as! String)!
        let block = CalendarLayout.blocks([task], on: Day(move["day"] as! String)!)[0]
        let top = CalendarLayout.snappedTop(of: block, grab: Double(number("grab")), pointer: Double(number("pointer")))
        let start = CalendarLayout.start(of: block, movedTo: target, top: top)
        compare("move", ["\(top) \(start.day.text) \(start.minute)"], ["\(number("landed")) \(line(move["start"] as! [Any]))"])
        // A task here is at most a day long, the current app has no limit.
        var resized = task
        resized.apply(.length(number("edge") + (block.isContinued ? 1440 : 0) - task.time!.minutes))
        compare("resize", ["\(resized.length!)"], ["\(min(1440, number("length")))"])
      }
      for (view, row) in zip([CalendarView.day, .week, .month], rows("views")) {
        let days = view.days(around: today, firstWeekday: firstWeekday)
        let shift = { view.shifted(today, by: $0, firstWeekday: firstWeekday).text }
        compare(
          "\(view)", ["\(days[0].text) \(days.last!.text) \(days.count)", shift(1), shift(-1)],
          [line(row[0] as! [Any]), row[1] as! String, row[2] as! String])
      }
      let projects = rows("projects").map { row in
        var project = Project(id: row[0] as! String, name: row[1] as! String, tint: .blue)
        project.status = ProjectStatus(rawValue: row[2] as! String)!
        (project.start, project.end) = ((row[3] as? String).flatMap { Day($0) }, (row[4] as? String).flatMap { Day($0) })
        return project
      }
      let summaries = Library(projects: projects, tasks: tasks).summaries(today: today)
      let names: [ProjectHealth: String] = [.overdue: "overdue", .atRisk: "at_risk", .onTrack: "on_track"]
      compare(
        "summary", summaries.map { "\($0.id) \($0.done) \($0.total) \($0.health.map { names[$0]! } ?? "-") \($0.open)" },
        rows("summaries").map(line))
      for (sort, row) in zip(ProjectSort.allCases, rows("sorted")) {
        #expect(sort.rawValue == row[0] as! String)
        compare(
          "sorted by \(sort)", [false, true].map { sort.sorted(summaries, descending: $0).map(\.id).joined() },
          [row[1], row[2]].map { ($0 as! [String]).joined() })
      }
      let range = ProjectTimeline(projects, today: today)
      compare(
        "timeline", [range.map { "\($0.start.text) \($0.end.text) \($0.months.count)" } ?? "-"],
        [(entry["range"] as? [Any]).map(line) ?? "-"])
    }
    print("Compared \(cases.count) calendars, \(blocks) blocks, \(moves) moves")
    for (what, problem) in different { print("× \(problem.count) \(what): \(problem.example)") }
    #expect(different.isEmpty && blocks > 0 && moves > 0)
  }

  @Test func movesTasks() {
    var task = TaskItem(title: "Night train")
    (task.due, task.time, task.endTime) = (today, Clock("22:00"), Clock("01:30"))
    #expect(task.length == 210)
    let tomorrow = today.adding(days: 1)!
    let late = CalendarLayout.blocks([task], on: tomorrow)
    #expect(late.map(\.start) == [0] && late.map(\.end) == [90] && late[0].isContinued)
    #expect(!late[0].isPast(tomorrow, minute: 60) && late[0].isPast(tomorrow, minute: 90))

    task.apply(.time(tomorrow, minute: 9 * 60 + 15))
    #expect(task.when(today) == "Tomorrow, 9:15 to 12:45", "It keeps its length")
    task.apply(.day(today))
    #expect(task.when(today) == "Today, 9:15 to 12:45", "Another day keeps the time")
    task.apply(.length(3))
    #expect(task.length == 15, "It never gets too short to grab")
    task.apply(.allDay(tomorrow))
    #expect(task.when(today) == "Tomorrow" && task.length == nil)
    task.apply(.time(today, minute: 600))
    #expect(task.when(today) == "Today, 10:00")
  }

  @Test func changesProjects() throws {
    let library = try Library.sample(now: today.date)
    let before = (library.projects, library.tasks)
    for project in library.projects { #expect(library.notebook(project.notebookID) != nil) }
    let shop = try #require(library.summaries(today: today).first { $0.id == "shop" })
    #expect(shop.done == 2 && shop.total == 6 && shop.health == .onTrack)
    #expect(library.tasks(in: "shop").map(\.isDone) == [false, false, false, false, true, true])
    #expect(library.search("garden").projects.map(\.id) == ["beds", "zine"])

    let keep = try #require(library.deleteProject("shop", withTasks: false))
    #expect(library.project("shop") == nil && library.tasks.count == before.1.count && library.tasks(in: "shop").isEmpty)
    keep()
    #expect(library.projects == before.0 && library.tasks == before.1)
    let all = try #require(library.deleteProject("beds", withTasks: true))
    #expect(library.tasks.count == before.1.count - 2)
    all()
    #expect(library.projects == before.0 && library.tasks(in: "beds").count == 2)
    #expect(library.deleteProject("none", withTasks: true) == nil)
  }

  @Test func movesThroughStages() {
    var task = TaskItem(title: "Fold")
    #expect(task.stage == .toDo)
    task.stage = .doing
    task.stage = .done
    #expect(task.isDone && task.isStarted)
    let finished = task.completed
    task.stage = .done
    #expect(task.completed == finished, "Finishing twice keeps the first time")
    task.stage = .toDo
    #expect(!task.isDone && !task.isStarted)
  }

  @Test func calendarRangesAndWork() throws {
    let leap = Day("2024-02-29")!
    #expect(CalendarView.year.days(around: leap, firstWeekday: 1).count == 366)
    #expect(CalendarView.weeks.days(around: leap, firstWeekday: 0, weekCount: 3).first == Day("2024-02-25"))
    #expect(CalendarView.weeks.shifted(leap, by: 1, firstWeekday: 1, weekCount: 3) == Day("2024-03-18"))
    #expect(CalendarView.days.days(around: leap, firstWeekday: 1, dayCount: 14).count == 14)
    #expect(CalendarView.agenda.days(around: leap, firstWeekday: 1).last == Day("2024-03-29"))
    var task = TaskItem(title: "Trip")
    let days = today.following(7)
    task.due = days[6]
    #expect(Library(tasks: [task]).unplanned(today: today).count == 1)
    task.place(.time(today, minute: 1380), fromTray: true)
    #expect(task.due == days[6] && task.work?.first == today)
    task.place(.length(27 * 60))
    #expect(Library(tasks: [task]).unplanned(today: today).isEmpty)
    let entries = CalendarLayout.entries([task], days: days, showsDone: false)
    #expect(entries.keys.sorted() == [today, days[1], days[2], days[6]])
    #expect(CalendarLayout.blocks([task], on: days[6]).isEmpty)
    let second = try #require(CalendarLayout.blocks([task], on: days[1]).first)
    #expect(second.isContinued && second.start == 0 && second.end == 1440)
    #expect(CalendarLayout.blocks([task], on: days[2]).first?.end == 120)
    task.place(.day(days[5]), from: days[6])
    #expect(task.due == days[5] && task.work?.first == today)
    task.place(.day(days[2]), from: days[1])
    #expect(task.due == days[5] && task.work?.first == days[1])
    task.completed = Date()
    #expect(CalendarLayout.entries([task], days: days, showsDone: false).isEmpty)
  }

  @Test func calendarSelectionIncludesBothCellsAndKeepsTheRealEndTime() throws {
    let tomorrow = try #require(today.adding(days: 1))
    let forward = try #require(CalendarWork.selection(from: today, minute: 1380, through: tomorrow, minute: 15))
    let reverse = CalendarWork.selection(from: tomorrow, minute: 15, through: today, minute: 1380)
    #expect(reverse == forward)
    #expect(forward.compactSchedule == Schedule(today, Clock("23:00"), to: Clock("00:30")))
    var task = TaskItem(title: "Late call")
    task.setCalendarWork(forward)
    let first = try #require(CalendarLayout.blocks([task], on: today).first)
    let last = try #require(CalendarLayout.blocks([task], on: tomorrow).first)
    #expect(first.timeLabel == "23:00 to 24:00" && first.startsHere && !first.endsHere)
    #expect(last.timeLabel == "0:00 to 0:30" && !last.startsHere && last.endsHere)
    let short = try #require(CalendarWork.selection(from: today, minute: 600, through: today, minute: 600))
    task.setCalendarWork(short)
    let block = try #require(CalendarLayout.blocks([task], on: today, minimumMinutes: 30).first)
    #expect(block.end == 630 && block.timeLabel == "10:00 to 10:15")
    #expect(block.isPast(today, minute: 620))
    let midnight = try #require(CalendarWork.selection(from: today, minute: 1425, through: today, minute: 1425))
    #expect(midnight.last == today && midnight.compactSchedule?.endTime == Clock("00:00"))
    #expect(CalendarWork.selection(from: today, minute: 600, through: tomorrow, minute: nil) == nil)
    let fullDay = try #require(CalendarWork.selection(from: today, minute: 600, through: tomorrow, minute: 585))
    #expect(fullDay.compactSchedule == nil && fullDay.last == tomorrow)
    let spring = Day("2026-03-07")!, sunday = Day("2026-03-08")!
    let overnight = try #require(CalendarWork.selection(from: spring, minute: 600, through: sunday, minute: 585))
    #expect(overnight.compactSchedule == nil && overnight.last == sunday)
    let limit = Day("9999-12-31")!
    #expect(CalendarWork.selection(from: today, minute: nil, through: limit, minute: nil) == nil)
  }

  @Test func allDayBarsKeepOneLaneAndSeparateDeadlines() throws {
    let days = today.following(7)
    var trip = TaskItem(title: "Trip")
    trip.due = days[6]
    trip.work = CalendarWork(.allDay(today.adding(days: -2)!, days[3]), linked: false)
    var away = TaskItem(title: "Away")
    away.setCalendarWork(CalendarWork(.allDay(days[2], days[5]), linked: true))
    var call = TaskItem(title: "Call")
    call.schedule = Schedule(days[2], Clock("12:00"))
    let entries = CalendarLayout.entries([trip, away, call], days: days, showsDone: true)
    let bars = CalendarLayout.allDayBars(entries, days: days)
    #expect(bars.map(\.task.id) == [trip.id, away.id, trip.id])
    #expect(bars.map(\.column) == [0, 2, 6] && bars.map(\.span) == [4, 4, 1])
    #expect(bars.map(\.row) == [0, 1, 0] && Set(bars.map(\.id)).count == 3)
  }

  @Test func resizesRangesAtEitherEndWithoutMovingTheDeadline() throws {
    let days = today.following(8)
    var task = TaskItem(title: "Research")
    task.due = days[7]
    task.place(.time(today, minute: 600), fromTray: true)
    let point = try #require(task.calendarWork)
    #expect(point.resized(.start, to: today, minute: 540) == nil)
    let long = try #require(point.resized(.end, to: days[2], minute: 900))
    task.setCalendarWork(long)
    #expect(task.due == days[7] && task.time == nil && task.work?.last == days[2])
    let moved = try #require(long.resized(.start, to: days[1], minute: 720))
    task.setCalendarWork(moved)
    #expect(task.due == days[7] && task.work?.first == days[1] && task.work?.last == days[2])
    let small = try #require(moved.resized(.start, to: days[3], minute: 720))
    #expect(small.start == Date(days[2], Clock("14:45")!))
    let allDay = try #require(CalendarWork.selection(from: days[3], minute: nil, through: today, minute: nil))
    #expect(allDay.first == today && allDay.last == days[3])
    #expect(allDay.resized(.start, to: days[7])?.first == days[3])
    #expect(allDay.resized(.end, to: days[5])?.last == days[5])
    let linked = try #require(CalendarWork.selection(from: today, minute: 600, through: days[1], minute: 840))
    task.setCalendarWork(linked)
    #expect(task.work == linked && task.due == days[1] && task.time == nil)
    task.setCalendarWork(try #require(linked.resized(.end, to: today, minute: 590)))
    #expect(task.work == nil && task.due == today && task.length == 15)
  }

  @Test func sortsByOpenTasks() throws {
    let library = try Library.sample(now: today.date)
    var late = TaskItem(title: "Follow up")
    (late.projectID, late.due) = ("shop", today.adding(days: -1))
    library.add(late)
    let rows = library.summaries(today: today)
    #expect(ProjectSort.open.sorted(rows, descending: false).map(\.open) == rows.map(\.open).sorted())
    #expect(rows.first { $0.id == "shop" }?.overdue == 1)
    library.complete(late.id)
    #expect(library.summaries(today: today).first { $0.id == "shop" }?.overdue == 0)
  }

  @Test func findsWhatNeedsATime() throws {
    let tasks = try Library.sample(now: today.date).unplanned(today: today)
    let titles = tasks.filter { $0.due == nil || $0.due! <= today }.map(\.title)
    #expect(titles == [
      "Renew the library card", "Water the tomatoes", "Find the stud finder", "Compare tile samples", "Write to the climbing rose people",
    ])
  }
}
