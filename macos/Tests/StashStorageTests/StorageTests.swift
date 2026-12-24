import Foundation
import SQLite3
import StashDocument
import StashModel
import Testing

@testable import StashStorage

/// A library closes when the last background call lets go of it, which can be a moment after the test did.
@MainActor
func onceClosed<Reply>(_ use: () async throws -> Reply) async throws -> Reply {
  for _ in 0..<100 {
    do { return try await use() } catch let error as StorageError where error.message.contains("already open") {
      try await Task.sleep(for: .milliseconds(20))
    }
  }
  return try await use()
}

/// Saves to real library folders and opens them again.
@MainActor
final class StorageTests {
  private let folder = URL.temporaryDirectory.appending(path: "stash-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func open() async throws -> (Library, Storage) {
    let library = Library()
    return (library, try await onceClosed { try await Storage.open(folder, in: library, idle: .seconds(60), longest: .seconds(60)) })
  }
  /// Opens the folder again as a fresh start of the app would. Everything that had it open must be gone.
  private func reopened(_ check: (Library, Storage) async throws -> Void) async throws {
    let (library, storage) = try await open()
    try await check(library, storage)
    #expect(await storage.save(), "\(storage.problem ?? "")")
  }
  private func document(_ texts: String...) throws -> Node {
    try Node(json: .object([
      "type": .string("doc"),
      "content": .array(texts.map { .object(["type": .string("paragraph"), "content": .array([.object(["type": .string("text"), "text": .string($0)])])]) }),
    ]))
  }
  @Test func linkedMarkdownPreservesOtherBlocksAndDetectsConflicts() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appending(path: "Plan.md")
    let prefix = "\u{feff}---\r\na: b\r\n---\r\n\r\n##   Title  \r\n\r\n"
    let suffix = "\r\n\r\n* [x] **Done**\r\n* [/] Doing\r\n\r\n<div>Hello</div>\r\n"
    let original = prefix + "body" + suffix
    try Data(original.utf8).write(to: path)
    try await reopened { library, storage in
      let scan = try await storage.scanFolder(root)
      #expect(scan.files == 1)
      try await storage.linkFolder(scan, named: "Work")
      let note = try #require(library.notes.first)
      #expect(note.isLinked && note.linkedPath == "Plan.md")
      try await storage.load(note.id)
      let doc = try #require(library.note(note.id)?.content)
      try doc.check()
      #expect(doc.child(1).type.name == "heading")
      #expect(doc.child(3).type.name == "mixedList")
      library.updateNote(note.id) { $0.isPinned = true }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      #expect(try Data(contentsOf: path) == Data(original.utf8))
      let editor = try NoteEditor(doc)
      let end = doc.child(0).nodeSize + doc.child(1).nodeSize + 5
      #expect(try editor.type(" changed", replacing: end, end))
      library.updateNote(note.id) { $0.content = editor.state.doc }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      #expect(try Data(contentsOf: path) == Data((prefix + "body changed" + suffix).utf8))
      try Data("external".utf8).write(to: path)
      let local = try document("local")
      library.updateNote(note.id) { $0.content = local }
      #expect(await storage.save() == false)
      #expect(storage.conflictTitle == "Plan")
      #expect(try String(contentsOf: path, encoding: .utf8) == "external")
      try await storage.keepBoth()
      #expect(library.notes.contains { !$0.isLinked && $0.content?.textContent == "local" })
      #expect(library.note(note.id)?.content?.textContent == "external")
      #expect(storage.conflictTitle == nil)
    }
    try await reopened { library, storage in
      #expect(storage.roots.count == 1)
      #expect(library.notes.count == 2)
      #expect(storage.conflictTitle == nil)
    }
  }

  @Test func linkedPastedImagesUseTheAssetFolder() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appending(path: "Pics.md")
    try Data("Pictures".utf8).write(to: path)
    try await reopened { library, storage in
      try await storage.linkFolder(storage.scanFolder(root), named: "Pictures")
      let note = try #require(library.notes.first)
      try await storage.load(note.id)
      let editor = try NoteEditor(#require(library.note(note.id)?.content))
      #expect(try editor.perform { try $0.insertImages([("data:image/png;base64,AQID", "test.png")]) })
      library.updateNote(note.id) { $0.content = editor.state.doc }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      let text = try String(contentsOf: path, encoding: .utf8)
      #expect(text.contains("](assets/") && !text.contains("base64"))
      let files = try FileManager.default.contentsOfDirectory(at: root.appending(path: "assets"), includingPropertiesForKeys: nil)
      let image = try #require(files.first)
      #expect(try Data(contentsOf: image) == Data([1, 2, 3]))
    }
  }

  @Test func linkedConflictSurvivesRestart() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appending(path: "Shared.md")
    try Data("Original".utf8).write(to: path)
    do {
      let (library, storage) = try await open()
      try await storage.linkFolder(storage.scanFolder(root), named: "Work")
      let note = try #require(library.notes.first)
      try await storage.load(note.id)
      try Data("External".utf8).write(to: path)
      let local = try document("Unsent changes")
      library.updateNote(note.id) { $0.content = local }
      #expect(await storage.save() == false)
    }
    try await reopened { library, storage in
      #expect(storage.conflictTitle == "Shared")
      try await storage.keepBoth()
      #expect(library.notes.count == 2)
      #expect(library.notes.contains { !$0.isLinked && $0.content?.textContent == "Unsent changes" })
      #expect(try String(contentsOf: path, encoding: .utf8) == "External")
    }
  }

  @Test func linkedReferencesAndImagesSurviveEditsAndConversion() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appending(path: "Home.md")
    try Data("Hi [there](Plan.md) ![picture](photo.png)\n".utf8).write(to: path)
    try Data("Plan".utf8).write(to: root.appending(path: "Plan.md"))
    try Data([1, 2, 3]).write(to: root.appending(path: "photo.png"))
    try await reopened { library, storage in
      try await storage.linkFolder(storage.scanFolder(root), named: "Pages")
      let book = try #require(library.notebooks.first)
      let note = try #require(library.notes.first { $0.title == "Home" })
      let target = try #require(library.notes.first { $0.title == "Plan" })
      try await storage.load(note.id)
      let doc = try #require(library.note(note.id)?.content)
      try doc.check()
      #expect(doc.linkedNotes.contains(target.id))
      #expect(doc.child(0).content.children.last?.attrs["src"]?.string == "data:image/png;base64,AQID")
      let editor = try NoteEditor(doc)
      #expect(try editor.type("Oh ", replacing: 1, 1))
      library.updateNote(note.id) { $0.content = editor.state.doc }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      #expect(try String(contentsOf: path, encoding: .utf8) == "Oh Hi [there](Plan.md) ![picture](photo.png)\n")
      library.updateNote(target.id) { $0.title = "Roadmap" }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      #expect(try String(contentsOf: path, encoding: .utf8).contains("Roadmap.md"))
      try await storage.convertFolder(book.id)
      let converted = try #require(library.note(note.id)?.content)
      #expect(converted.linkedNotes.contains(target.id))
      #expect(converted.child(0).content.children.last?.attrs["src"]?.string == "data:image/png;base64,AQID")
    }
  }

  @Test func linkedFolderLifecycle() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try await reopened { library, storage in
      try await storage.linkFolder(storage.scanFolder(root), named: "Work")
      let book = try #require(library.notebooks.first)
      let rootID = try #require(book.rootID)
      try await storage.createChild(book.id, named: "Ideas")
      let child = try #require(library.notebooks.first { $0.parentID == book.id })
      let note = library.addNote(titled: "Start", in: book.id)
      let doc = try document("Hello")
      library.updateNote(note.id) { $0.content = doc }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      #expect(try String(contentsOf: root.appending(path: "Start.md"), encoding: .utf8) == "Hello\n")
      library.updateNote(note.id) { $0.title = "Finish"; $0.notebookIDs = [child.id] }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      let path = root.appending(path: "Ideas/Finish.md")
      #expect(FileManager.default.fileExists(atPath: path.path))
      library.updateNote(note.id) { $0.isTrashed = true }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      #expect(!FileManager.default.fileExists(atPath: path.path))
      library.updateNote(note.id) { $0.isTrashed = false }
      #expect(await storage.save(), "\(storage.problem ?? "")")
      try Data("Outside\n".utf8).write(to: path)
      try await storage.refreshFolder(rootID)
      #expect(library.note(note.id)?.content?.textContent == "Outside")
      try await storage.convertFolder(book.id)
      #expect(storage.roots.isEmpty)
      #expect(library.note(note.id)?.isLinked == false)
      #expect(try String(contentsOf: path, encoding: .utf8) == "Outside\n")
    }
  }

  private let day = Day("2026-12-23")!

  @Test func readsSpeechModelsWithoutStartingTheMicrophone() async throws {
    let (_, storage) = try await open()
    let models = try await storage.speechModels()
    #expect(Set(models.map(\.id)) == ["base", "small"])
    #expect(models.allSatisfy { $0.bytes > 0 })
    await #expect(throws: StorageError.self) {
      try await storage.startSpeech("invalid", model: "unknown", language: "auto", download: false)
    }
  }

  @Test func editorCommandsSurviveOpeningTheLibraryAgain() async throws {
    let editor = try NoteEditor(document("Buy tickets", "Travel details"))
    let task = TaskItem(title: "Buy tickets")
    editor.select(1, 12)
    #expect(try editor.perform { try $0.makeTaskReferences([task.id]) })
    editor.select(4, editor.state.doc.content.size - 1)
    #expect(try editor.perform { try $0.setColor("#216f9c", highlight: false) })
    #expect(try editor.perform { try $0.insertSection(wrapping: true) })
    let expected = editor.state.doc
    try expected.check()
    var noteID = ""
    try await reopened { library, _ in
      let note = library.addNote(titled: "Weekend", in: nil)
      noteID = note.id
      library.add(task)
      library.updateNote(note.id) { $0.content = expected }
    }
    try await reopened { library, storage in
      try await storage.load(noteID)
      #expect(library.note(noteID)?.content == expected)
      #expect(library.task(task.id)?.title == "Buy tickets")
      #expect(try await storage.taskMentions(task.id) == [noteID])
    }
  }

  @Test func keepsEverything() async throws {
    let content = try document("Pack the tent", "And a #trip list")
    var ids: (note: String, notebook: String, sub: String, project: String, habit: String) = ("", "", "", "", "")
    try await reopened { library, _ in
      let notebook = library.addNotebook(named: "Home", tint: .teal), sub = library.addNotebook(named: "Beds", tint: .lime, parentID: notebook.id)
      let note = library.addNote(titled: "Camping", in: sub.id)
      library.updateNote(note.id) { ($0.content, $0.isPinned, $0.status) = (content, true, .onHold) }
      var project = Project(name: "Garden", tint: .violet)
      (project.details, project.start, project.end, project.notebookID) = ("Beds and paths", day, day.adding(days: 30), notebook.id)
      library.add(project)
      var timed = TaskItem(id: "timed", title: "Water")
      timed.schedule = Schedule(day, Clock("22:30"), to: Clock("00:15"), repeats: TaskRepeat(.week, every: 2, on: [1, 3]))
      (timed.priority, timed.tags, timed.projectID) = (.high, ["garden"], project.id)
      timed.steps = [.init(title: "Fill the can", isDone: true), .init(title: "Front bed")]
      library.add(timed)
      var dated = TaskItem(id: "dated", title: "Buy seeds")
      dated.notebookID = sub.id
      dated.schedule = Schedule(day)
      library.add(dated)
      library.complete("dated")
      var later = TaskItem(id: "later", title: "Mow")
      later.schedule = Schedule(day, repeats: TaskRepeat(.month, every: 3, afterCompletion: true))
      library.add(later)
      let habit = Habit(name: "Walk", tint: .pink, start: day)
      library.add(habit)
      library.setCheckIn(habit.id, day, today: day) { ($0.isDone, $0.note) = (true, "By the river") }
      ids = (note.id, notebook.id, sub.id, project.id, habit.id)
    }
    try await reopened { library, storage in
      let note = try #require(library.note(ids.note))
      #expect(note.title == "Camping" && note.notebookIDs == [ids.sub] && note.isPinned && note.status == .onHold)
      #expect(note.content == nil && note.text == "Pack the tent And a #trip list")
      try await storage.load(ids.note)
      #expect(library.note(ids.note)?.content == content)
      #expect(library.notebook(ids.sub)?.parentID == ids.notebook && library.notebook(ids.sub)?.tint == .lime)
      let project = try #require(library.project(ids.project))
      #expect(project.tint == .violet && project.end == day.adding(days: 30) && project.notebookID == ids.notebook)
      let timed = try #require(library.task("timed"))
      #expect(timed.due == day && timed.time == Clock("22:30") && timed.endTime == Clock("00:15") && timed.priority == .high)
      #expect(timed.schedule.repeats == TaskRepeat(.week, every: 2, on: [1, 3]))
      #expect(timed.steps.map(\.isDone) == [true, false] && timed.tags == ["garden"])
      #expect(library.task("later")?.schedule == Schedule(day, repeats: TaskRepeat(.month, every: 3, afterCompletion: true)))
      #expect(library.task("dated")?.notebookID == ids.sub)
      #expect(library.task("dated")?.isDone == true && library.task("dated")?.due == day)
      #expect(library.checkIn(ids.habit, day) == CheckIn(isDone: true, note: "By the river"))
      #expect(library.noteDays?.values.reduce(0, +) == 1)
      // Taken back and deleted again.
      let restore = try #require(library.deleteProject(ids.project, withTasks: true))
      #expect(await storage.save())
      restore()
      library.deleteTask("dated")
      _ = library.deleteHabit(ids.habit)
    }
    try await reopened { library, _ in
      #expect(library.project(ids.project) != nil && library.task("timed")?.projectID == ids.project)
      #expect(library.task("dated") == nil && library.habit(ids.habit) == nil)
    }
  }

  @Test func savesWhatIsStillBeingTyped() async throws {
    let library = Library(), typed = try document("Half a sentence")
    var storage: Storage? = try await Storage.open(folder, in: library, idle: .milliseconds(80), longest: .milliseconds(200))
    let note = library.addNote(in: nil)
    try await Task.sleep(for: .milliseconds(300))
    #expect(library.storedNotes.isEmpty, "A note without anything in it is not kept")
    storage!.draft = { $0 == note.id ? ("Draft", typed) : nil }
    for _ in 0..<30 {
      storage!.typed(in: note.id)
      try await Task.sleep(for: .milliseconds(15))
    }
    #expect(library.storedNotes == [note.id])
    #expect(library.note(note.id)?.title == "", "Lists wait until typing pauses")
    library.updateNote(note.id) { ($0.title, $0.content) = ("Draft", typed) }
    storage!.draft = { _ in nil }
    #expect(await storage!.save())
    storage = nil
    try await reopened { library, storage in
      try await storage.load(note.id)
      #expect(library.note(note.id)?.title == "Draft" && library.note(note.id)?.content == typed)
    }
  }

  @Test func pdfAndCompanionSurviveRestartAndRepair() async throws {
    let fixture = URL(filePath: #filePath).appending(path: "../../../../tests/pdf/fixtures/text.pdf").standardizedFileURL
    let reading = PDFReading(page: 3, x: 0.12, y: 0.42, zoom: .scale(1.75))
    var id = "", companion = ""
    try await reopened { library, storage in
      let item = try await storage.importPDF(fixture)
      id = item.id
      #expect(library.notes.isEmpty)
      storage.rememberPDF(id, reading: PDFReading(page: 2, zoom: .height))
      storage.rememberPDF(id, reading: reading)
      companion = try await storage.ensureCompanion(for: id)
      let note = try #require(library.note(companion))
      #expect(note.title == "text - Notes" && note.content?.plainText.contains("text.pdf") == true)
      library.updateNote(companion) { $0.title = "My own title" }
    }
    try await reopened { library, storage in
      let shelf = try await storage.listPDFs()
      #expect(shelf.companions[id] == companion && shelf.documents.first?.reading == reading)
      #expect(try await storage.ensureCompanion(for: id) == companion)
      #expect(library.note(companion)?.title == "My own title" && library.notes.count == 1)
      library.updateNote(companion) { $0.isTrashed = true }
      let url = try await storage.pdfURL(id)
      #expect(url.lastPathComponent == "\(id).pdf" && url != fixture)
      try FileManager.default.removeItem(at: url)
    }
    try await reopened { library, storage in
      #expect(try await storage.listPDFs().documents.first?.unavailable == true)
      let repaired = try await storage.importPDF(fixture)
      #expect(repaired.id == id && repaired.reading == reading)
      #expect(try await storage.ensureCompanion(for: id) == companion)
      #expect(library.note(companion)?.isTrashed == true && library.notes.count == 1)
    }
  }

  @Test func reopensZonedCalendarTimesAndPreferences() async throws {
    let name = TimeZone.current.identifier == "Asia/Tokyo" ? "Asia/Jakarta" : "Asia/Tokyo"
    let clock = CalendarClock(try #require(TimeZone(identifier: name)))
    let times = [nil, 90].map { minutes in
      var task = TaskItem(title: "Appointment")
      task.place(.time(day, minute: 1410), fromTray: true, in: clock, defaultLength: minutes)
      return task
    }
    try await reopened { library, storage in
      times.forEach(library.add)
      storage.preferences.calendar.displayZone = name
      storage.preferences.calendar.hours = CalendarHours(first: 6, last: 21)
      storage.preferences.calendar.split.isOpen = true
      storage.preferences.calendar.split.view = .days
    }
    try await reopened { library, storage in
      let options = storage.preferences.calendar
      #expect(options.displayZone == name && options.hours.first == 6 && options.hours.last == 21)
      #expect(options.split.isOpen && options.split.view == .days && options.view == .week)
      storage.preferences.calendar.displayZone = nil
      for time in times {
        let item = try #require(library.task(time.id))
        #expect(item.calendarWork == time.calendarWork && item.moment == time.moment)
        #expect(clock.span(of: item)?.from == Clock("23:30"))
        library.updateTask(time.id) { $0.title = "Updated" }
      }
    }
    try await reopened { library, storage in
      #expect(storage.preferences.calendar.displayZone == nil)
      for time in times { #expect(library.task(time.id)?.calendarWork == time.calendarWork) }
    }
  }

  @Test func overnightWorkKeepsItsDeadlineAndRemindersAcrossClockChanges() async throws {
    let zone = "America/New_York"
    let clock = CalendarClock(try #require(TimeZone(identifier: zone)))
    for (date, hours) in [("2026-03-07", 3), ("2026-10-31", 5)] {
      let start = try #require(Day(date))
      let end = try #require(start.adding(days: 1))
      let work = try #require(CalendarWork.selection(from: start, minute: 1410, through: end, minute: 195, in: clock))
      var task = TaskItem(title: "Overnight shift")
      task.due = start.adding(days: 3)
      task.setCalendarWork(CalendarWork(work.period, linked: false))
      task.reminders = [15, 60]
      task.repeats = .init(.week)
      try await reopened { library, storage in
        storage.preferences.calendar.displayZone = zone
        library.add(task)
      }
      try await reopened { library, storage in
        let saved = try #require(library.task(task.id))
        #expect(storage.preferences.calendar.displayZone == zone)
        #expect(saved.work == task.work && saved.due == task.due)
        #expect(saved.reminders == task.reminders && saved.repeats == task.repeats)
        #expect(saved.moment == clock.instant(start, minute: 1410))
        let span = try #require(clock.span(of: saved))
        #expect(span.last == end && span.until == Clock("03:30"))
        let finish = try #require(clock.instant(end, minute: 210))
        #expect(try finish.timeIntervalSince(#require(saved.moment)) == Double(hours * 3600))
      }
    }
  }

  @Test func reopensCalendarSelectionsAndResizedWork() async throws {
    let days = day.following(5)
    var timed = TaskItem(title: "Trip"), allDay = TaskItem(title: "Holiday")
    var overnight = TaskItem(title: "Same time tomorrow")
    let start = Day("2026-03-07")!, end = Day("2026-03-08")!
    overnight.setCalendarWork(try #require(CalendarWork.selection(from: start, minute: 600, through: end, minute: 585)))
    timed.setCalendarWork(try #require(CalendarWork.selection(from: days[0], minute: 720, through: days[2], minute: 525)))
    allDay.setCalendarWork(try #require(CalendarWork.selection(from: days[3], minute: nil, through: day, minute: nil)))
    try await reopened { library, _ in
      library.add(timed)
      library.add(allDay)
      library.add(overnight)
    }
    try await reopened { library, _ in
      #expect(library.task(timed.id)?.work == timed.work && library.task(timed.id)?.due == days[2])
      #expect(library.task(allDay.id)?.work == allDay.work && library.task(allDay.id)?.due == days[3])
      let reopened = try #require(library.task(overnight.id))
      #expect(reopened.work != nil && reopened.work == overnight.work && reopened.due == end)
      let shorter = try #require(timed.work?.resized(.start, to: days[1], minute: 1380))
      let longer = try #require(allDay.work?.resized(.end, to: days[4]))
      library.updateTask(timed.id) { $0.setCalendarWork(shorter) }
      library.updateTask(allDay.id) { $0.setCalendarWork(longer) }
    }
    try await reopened { library, _ in
      let trip = try #require(library.task(timed.id))
      #expect(trip.work == nil && trip.schedule == Schedule(days[1], Clock("23:00"), to: Clock("09:00")))
      #expect(library.task(allDay.id)?.work?.last == days[4] && library.task(allDay.id)?.due == days[4])
    }
  }

  @Test func keepsWorkSeparateFromTheDeadline() async throws {
    let days = day.following(7)
    var planned = TaskItem(title: "Draft article")
    planned.due = days[6]
    planned.place(.time(day, minute: 900), fromTray: true)
    planned.place(.length(90))
    var trip = TaskItem(title: "Visit")
    trip.place(.allDay(day), fromTray: true)
    try await reopened { library, _ in
      library.add(planned)
      library.add(trip)
    }
    try await reopened { library, _ in
      #expect(library.task(planned.id)?.work == planned.work)
      #expect(library.task(trip.id)?.work == trip.work && library.task(trip.id)?.due == day)
      library.updateTask(planned.id) { $0.place(.time(days[1], minute: 720)) }
    }
    try await reopened { library, _ in
      let task = try #require(library.task(planned.id))
      #expect(task.due == days[6] && task.work?.first == days[1])
      let block = try #require(CalendarLayout.blocks([task], on: days[1]).first)
      #expect(block.start == 720 && block.end == 810)
      library.updateTask(task.id) { $0.work = nil }
    }
    try await reopened { library, _ in
      #expect(library.task(planned.id)?.due == days[6] && library.task(planned.id)?.work == nil)
    }
  }

  @Test func boardPositionsSurviveReopeningTheProject() async throws {
    let project = Project(name: "Launch", tint: .blue)
    try await reopened { library, _ in
      library.add(project)
      for (index, stage) in [TaskStage.done, .cancelled, .doing, .doing, .toDo].enumerated() {
        var task = TaskItem(id: String(index), title: "Item \(index)")
        task.projectID = project.id
        task.sort = Double(index)
        task.stage = stage
        library.add(task)
      }
    }
    try await reopened { library, _ in
      _ = library.moveCard("1", to: .done, in: project.id, at: 0)
      _ = library.moveCard("4", to: .doing, in: project.id, at: 1)
    }
    try await reopened { library, _ in
      let cards = library.tasks(in: project.id)
      #expect(cards.map(\.id) == ["2", "4", "3", "1", "0"])
      #expect(cards.map(\.stage) == [.doing, .doing, .doing, .cancelled, .done])
      #expect(library.summaries().first?.total == 4)
    }
  }

  @Test func savesAndReopensCancelledTasks() async throws {
    var task = TaskItem(title: "Study the route")
    task.schedule = Schedule(day, Clock("09:30"), repeats: .init(.week))
    task.tags = ["travel"]
    task.reminders = [15]
    task.steps = [.init(title: "Get tickets", isDone: true)]
    task.stage = .done
    try await reopened { library, _ in library.add(task) }
    try await reopened { library, _ in
      #expect(library.task(task.id)?.isDone == true)
      library.updateTask(task.id) { $0.stage = .cancelled }
    }
    try await reopened { library, _ in
      let closed = try #require(library.task(task.id))
      #expect(closed.stage == .cancelled && closed.completed == nil)
      #expect(closed.schedule == task.schedule && closed.steps == task.steps && closed.reminders == [15])
      library.updateTask(task.id) { $0.title = "Check the route" }
    }
    try await reopened { library, _ in
      #expect(library.task(task.id)?.stage == .cancelled)
      library.updateTask(task.id) { $0.stage = .doing }
    }
    try await reopened { library, _ in
      let open = try #require(library.task(task.id))
      #expect(open.stage == .doing && open.title == "Check the route" && open.tags == task.tags)
      #expect(open.schedule == task.schedule && open.reminders == task.reminders)
    }
  }

  /// The current app stores more than this one shows. Editing here must not lose it.
  @Test func leavesAloneWhatItDoesNotShow() async throws {
    let noon: Int64 = 1_798_023_600_000
    func task(_ id: String, _ change: (inout TaskRecord) -> Void) -> Outgoing<TaskRecord> {
      var record = TaskRecord(
        id: id, title: id, description: "", status: "todo", projectId: nil, priority: 0, dueLinked: false, sort: 7.5, created: 0, revision: 0)
      change(&record)
      return Outgoing(record: record, revision: 0, isDeleted: false)
    }
    struct Tasks: Encodable { let projects: [Outgoing<ProjectRecord>], tasks: [Outgoing<TaskRecord>] }
    let project = ProjectRecord(id: "p", name: "Work", description: "", status: "active", color: "#123456", sort: 3, deletedAt: nil, revision: 0)
    func records() async throws -> ProjectsRecord { try await onceClosed { try await LibraryFile(folder: folder).call("projects") } }
    let _: ProjectsRecord = try await LibraryFile(folder: folder).call("save_projects", Tasks(
      projects: [Outgoing(record: project, revision: 0, isDeleted: false)],
      tasks: [
        task("trip") { ($0.schedule, $0.dueLinked, $0.reminders) = (.allDay(start: "2026-12-20", end: "2026-12-24"), true, [0, 30]) },
        task("planned") { ($0.schedule, $0.dueDate, $0.startDate) = (.range(start: noon, end: noon + 3_600_000, timeZone: "Asia/Tokyo"), "2026-12-30", "2026-12-01") },
        task("dropped") { $0.status = "cancelled" },
      ]))
    let before = try await records()
    try await reopened { library, _ in
      #expect(Set(library.tasks.map(\.id)) == ["trip", "planned", "dropped"])
      #expect(library.task("dropped")?.stage == .cancelled)
      #expect(library.task("trip")?.due == day && library.task("planned")?.due == Day("2026-12-30") && library.task("planned")?.time == nil)
      #expect(library.task("planned")?.moment == Date(milliseconds: noon) && library.task("trip")?.workStart == nil, "Reminders count from the work time")
      for id in ["trip", "planned"] { library.updateTask(id) { $0.title += "!" } }
      library.updateProject("p") { $0.name = "Job" }
    }
    var after = try await records()
    for (old, new) in zip(before.tasks.sorted { $0.id < $1.id }, after.tasks.sorted { $0.id < $1.id }) {
      var expected = old
      if old.id != "dropped" { (expected.title, expected.revision) = (old.title + "!", new.revision) }
      #expect(new == expected)
    }
    #expect(after.projects.first?.color == "#123456" && after.projects.first?.sort == 3 && after.projects.first?.name == "Job")
    // Moving to another day moves all days of the trip, and only the deadline of the planned one.
    try await reopened { library, _ in
      for id in ["trip", "planned"] { library.updateTask(id) { $0.due = Day("2026-12-26") } }
      library.updateProject("p") { $0.tint = .coral }
    }
    after = try await records()
    let tasks = Dictionary(uniqueKeysWithValues: after.tasks.map { ($0.id, $0) })
    #expect(tasks["trip"]?.schedule == .allDay(start: "2026-12-23", end: "2026-12-27") && tasks["trip"]?.reminders == [0, 30])
    #expect(tasks["planned"]?.schedule == .range(start: noon, end: noon + 3_600_000, timeZone: "Asia/Tokyo"))
    #expect(tasks["planned"]?.dueDate == "2026-12-26" && after.projects.first?.color == Tint.coral.hex)
    try await reopened { library, storage in
      library.updateTask("planned") { $0.schedule = Schedule(Day("2026-12-27"), Clock("15:30")) }
      #expect(await storage.save())
      #expect(library.task("planned")?.workStart == nil, "A new time takes the place of the old work time")
    }
  }

  @Test func keepsSavingAroundARefusedRecord() async throws {
    try await reopened { library, storage in
      library.add(TaskItem(id: "good", title: "Fine"))
      library.add(TaskItem(id: "bad", title: String(repeating: "x", count: 501)))
      library.addNote(titled: "Also fine", in: nil)
      #expect(await !storage.save())
      #expect(storage.problem != nil && library.storedNotes.count == 1)
      library.updateTask("bad") { $0.title = "Shorter" }
      #expect(await storage.save() && storage.problem == nil)
    }
    try await reopened { library, _ in #expect(Set(library.tasks.map(\.title)) == ["Fine", "Shorter"]) }
  }

  @Test func triesAgainAfterTheFileWasBusy() async throws {
    try await reopened { library, storage in
      let note = library.addNote(titled: "First", in: nil)
      #expect(await storage.save())
      let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      let database = try #require(files.first { ["db", "sqlite", "sqlite3"].contains($0.pathExtension) })
      var other: OpaquePointer?
      #expect(sqlite3_open(database.path(percentEncoded: false), &other) == SQLITE_OK)
      #expect(sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
      library.updateNote(note.id) { $0.title = "Second" }
      #expect(await !storage.save())
      #expect(storage.problem != nil && library.note(note.id)?.title == "Second")
      library.updateNote(note.id) { $0.title = "Third" }
      sqlite3_exec(other, "ROLLBACK", nil, nil, nil)
      sqlite3_close(other)
      #expect(await storage.retry() && storage.problem == nil)
    }
    try await reopened { library, _ in #expect(library.notes.map(\.title) == ["Third"]) }
  }

  /// What the interface to the shared storage promises, without the app's model in between.
  @Test func reportsConflictsAndSearches() async throws {
    let file = LibraryFile(folder: folder), content = try document("Pumpkin soup with ginger")
    func save(_ title: String, _ revision: Int) async throws -> SavedNote {
      try await file.call("save_note", {
        try JSONValue.object([
          "id": .string("soup"), "title": .string(title), "notebookIds": .array([]), "quickAccess": .bool(false), "tags": .array([]),
          "text": .string(content.plainText), "content": content.json, "pinned": .bool(false), "trashed": .bool(false), "status": .null,
          "expectedRevision": .int(revision), "operationId": .string(newID()),
        ]).data()
      }, reply: LibraryFile.decode)
    }
    let saved = try await save("Soup", 0)
    let error = await #expect(throws: StorageError.self) { _ = try await save("Late", Int(saved.revision) + 5) }
    #expect(error?.isFile == false && error?.localizedDescription.hasPrefix("REVISION") == false)
    let _: Bool = try await file.call("build_search_index")
    let found = try await file.call("search", { Data(#"{"terms":[{"field":"any","text":"ginger"}]}"#.utf8) }) { String(decoding: $0, as: UTF8.self) }
    #expect(found.contains("soup"))
  }

  @Test func opensALibraryOnlyOnce() async throws {
    try await reopened { _, _ in
      await #expect(throws: StorageError.self) { _ = try await Storage.open(folder, in: Library()) }
    }
  }

  @Test func findsTheClosestTint() {
    for tint in Tint.allCases { #expect(Tint(hex: tint.hex) == tint) }
    #expect(Tint(hex: "#3b82f6") == .blue && Tint(hex: "#808080") == .grey && Tint(hex: "nonsense") == .grey)
  }

  /// Two runs: the first saves and is killed at once, the second looks at what is left.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_CRASH"] != nil))
  func survivesBeingKilled() async throws {
    let environment = ProcessInfo.processInfo.environment
    let library = Library(), storage = try await Storage.open(URL(filePath: environment["STASH_CRASH"]!), in: library)
    if environment["STASH_CRASH_CHECK"] == nil {
      for index in 0..<200 { library.addNote(titled: "Note \(index)", in: nil) }
      #expect(await storage.save())
      kill(getpid(), SIGKILL)
    }
    #expect(library.notes.count == 200)
  }
}
