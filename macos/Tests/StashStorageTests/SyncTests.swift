import Foundation
import StashDocument
import StashModel
import Testing

@testable import StashStorage

/// Two libraries that sync through a real server. Only test-sync.sh starts one, with made-up notes.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["STASH_SYNC_TEST_URL"] != nil))
@MainActor
final class SyncTests {
  private static let environment = ProcessInfo.processInfo.environment
  private let server = environment["STASH_SYNC_TEST_URL"] ?? "", place = URL(filePath: environment["STASH_SYNC_TEST_DIR"] ?? "/nonexistent")
  private let folder = URL.temporaryDirectory.appending(path: "stash-sync-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
  deinit { try? FileManager.default.removeItem(at: folder) }

  private struct Device {
    let library: Library, storage: Storage, folder: URL
    @MainActor func sync() async {
      await storage.syncNow()
      #expect(storage.sync.problem == nil)
      #expect(storage.problem == nil)
    }
  }
  private func device(_ name: String, isConnected: Bool = true) async throws -> Device {
    let library = Library(), folder = folder.appending(path: name)
    let storage = try await Storage.open(folder, in: library, idle: .milliseconds(20), longest: .milliseconds(50))
    if isConnected {
      let key = try String(contentsOf: place.appending(path: "\(name).key"), encoding: .utf8)
      try await storage.connect(server: server, apiKey: key)
    }
    return Device(library: library, storage: storage, folder: folder)
  }
  /// While a file with this name is there, the proxy does what it says.
  private func proxy(_ name: String, _ isOn: Bool) throws {
    let url = place.appending(path: name)
    if isOn { try Data().write(to: url) } else { try? FileManager.default.removeItem(at: url) }
  }
  private func document(_ text: String) throws -> Node {
    try Node(json: .object([
      "type": .string("doc"),
      "content": .array([.object(["type": .string("paragraph"), "content": .array([.object(["type": .string("text"), "text": .string(text)])])])]),
    ]))
  }
  private func write(_ text: String, in id: String, on device: Device) throws {
    let content = try document(text)
    device.library.updateNote(id) { ($0.content, $0.updated) = (content, Date()) }
  }
  private let day = Day("2026-12-23")!

  @Test func bringsEverythingToAnotherDevice() async throws {
    let a = try await device("a"), b = try await device("b")
    let book = a.library.addNotebook(named: "Garden", tint: .teal)
    let note = a.library.addNote(titled: "Beds", in: book.id)
    try write("Front and back", in: note.id, on: a)
    let project = Project(name: "Planting", tint: .violet)
    a.library.add(project)
    var task = TaskItem(title: "Water")
    (task.projectID, task.priority) = (project.id, .high)
    task.schedule = Schedule(day, Clock("09:00"), to: Clock("09:30"))
    a.library.add(task)
    let habit = Habit(name: "Weed", tint: .lime, start: day)
    a.library.add(habit)
    a.library.setCheckIn(habit.id, day, today: day) { $0.isDone = true }
    #expect(a.storage.sync.lastSync == nil)
    await a.sync()
    #expect(a.storage.sync.lastSync != nil)
    #expect(a.storage.sync.pending == 0)

    await b.sync()
    #expect(b.library.notebook(book.id)?.name == "Garden")
    #expect(b.library.note(note.id)?.title == "Beds")
    #expect(b.library.note(note.id)?.notebookIDs == [book.id])
    try await b.storage.load(note.id)
    #expect(b.library.note(note.id)?.content?.plainText == "Front and back")
    #expect(b.library.task(task.id)?.schedule == task.schedule)
    #expect(b.library.task(task.id)?.projectID == project.id)
    #expect(b.library.checkIn(habit.id, day).isDone)

    // And back: a change, a deletion and moving to the Trash.
    try write("Only the front", in: note.id, on: b)
    b.library.deleteTask(task.id)
    b.library.updateHabit(habit.id) { $0.name = "Weeding" }
    await b.sync()
    let before = a.library.note(note.id)?.content
    var synced = 0
    a.storage.onSynced = { synced += 1 }
    await a.sync()
    #expect(synced == 1)
    #expect(before?.plainText == "Front and back")
    #expect(a.library.note(note.id)?.content?.plainText == "Only the front")
    #expect(a.library.task(task.id) == nil)
    #expect(a.library.habit(habit.id)?.name == "Weeding")
    // Nothing new keeps the very same content, and can be saved over.
    let content = a.library.note(note.id)?.content
    await a.sync()
    #expect(a.library.note(note.id)?.content === content)
    a.library.updateNote(note.id) { $0.isTrashed = true }
    await a.sync()
    await b.sync()
    #expect(b.library.note(note.id)?.isTrashed == true)
  }

  @Test func keepsBothWhenTwoDevicesWrite() async throws {
    let a = try await device("a"), b = try await device("b")
    let note = a.library.addNote(titled: "Both \(newID())", in: nil)
    try write("Start", in: note.id, on: a)
    await a.sync()
    await b.sync()
    try await b.storage.load(note.id)
    try write("From A", in: note.id, on: a)
    try write("From B", in: note.id, on: b)
    await a.sync()
    await b.sync()
    #expect(!b.storage.sync.warnings.isEmpty)
    #expect(b.library.note(note.id)?.content?.plainText == "From A")
    let copy = try #require(b.library.notes.first { $0.title == note.title + " (conflict copy)" })
    try await b.storage.load(copy.id)
    #expect(b.library.note(copy.id)?.content?.plainText == "From B")
    await a.sync()
    #expect(a.library.note(copy.id) != nil)
  }

  @Test func editsDuringASyncStay() async throws {
    let a = try await device("a"), b = try await device("b")
    let note = a.library.addNote(titled: "Busy", in: nil), other = a.library.addNote(titled: "Other", in: nil)
    try write("One", in: note.id, on: a)
    try write("One", in: other.id, on: a)
    await a.sync()
    await b.sync()
    try await b.storage.load(other.id)
    try write("From B", in: other.id, on: b)
    await b.sync()

    try proxy("hold", true)
    defer { try? proxy("hold", false) }
    try write("Two", in: note.id, on: a)
    let sync = Task { await a.sync() }
    try await Task.sleep(for: .milliseconds(150))
    #expect(a.storage.sync.isRunning)
    // Written, saved and opened while the server keeps us waiting.
    try write("Three", in: note.id, on: a)
    let task = TaskItem(title: "Meanwhile")
    a.library.add(task)
    #expect(await a.storage.save())
    try proxy("hold", false)
    // And without pause until it is done, so some of it falls into the moment it is applied.
    var count = 3
    while a.storage.sync.isRunning {
      count += 1
      try write("Number \(count)", in: note.id, on: a)
      await Task.yield()
      try await Task.sleep(for: .microseconds(200))
    }
    await sync.value
    #expect(a.library.note(note.id)?.content?.plainText == "Number \(count)")
    #expect(a.library.note(other.id)?.content?.plainText == "From B")
    #expect(a.library.task(task.id) != nil)
    #expect(await a.storage.save())
    await a.sync()
    await b.sync()
    try await b.storage.load(note.id)
    #expect(b.library.note(note.id)?.content?.plainText == "Number \(count)")
    #expect(b.library.task(task.id)?.title == "Meanwhile")
    #expect(!a.library.notes.contains { $0.title == "Busy (conflict copy)" })
  }

  @Test func recoversWhenTheServerCannotBeReached() async throws {
    let a = try await device("a"), b = try await device("b")
    let note = a.library.addNote(titled: "Offline", in: nil)
    try write("Written on a train", in: note.id, on: a)
    a.storage.setAutomaticSync(minutes: 5)
    try proxy("down", true)
    defer { try? proxy("down", false) }
    await a.storage.syncNow()
    #expect(a.storage.sync.problem?.contains("reach") == true, "\(a.storage.sync.problem ?? "")")
    #expect(!a.storage.sync.isRunning)
    #expect(a.storage.sync.pending > 0)
    #expect(!a.storage.sync.isPaused && a.storage.automaticSync != nil)
    a.storage.setAutomaticSync(minutes: 0)
    try write("Written on a slow train", in: note.id, on: a)
    #expect(await a.storage.save())
    try proxy("down", false)
    await a.sync()
    // What changed after the failed sync had begun goes with the one after it.
    await a.sync()
    await b.sync()
    try await b.storage.load(note.id)
    #expect(b.library.note(note.id)?.content?.plainText == "Written on a slow train")
    #expect(!a.library.notes.contains { $0.title == "Offline (conflict copy)" })
  }

  @Test func saysWhatIsWrong() async throws {
    let a = try await device("a", isConnected: false)
    #expect(!a.storage.sync.isConnected)
    let wrong = String(repeating: "0", count: 64)
    await #expect(throws: StorageError(message: "The sync API key is invalid or revoked. Enter a valid key in Sync settings.", code: "signedOut")) {
      try await a.storage.connect(server: self.server, apiKey: wrong)
    }
    await #expect(throws: StorageError.self) { try await a.storage.connect(server: "http://localhost", apiKey: wrong) }
    #expect(!a.storage.sync.isConnected)

    // A rejected replacement must leave the working connection intact.
    let key = try String(contentsOf: place.appending(path: "a.key"), encoding: .utf8)
    try await a.storage.connect(server: server, apiKey: key)
    await #expect(throws: StorageError.self) { try await a.storage.connect(server: self.server, apiKey: wrong) }
    await a.sync()

    // Start a fresh session so it must fetch the replaced token.
    let token = try await device("b").folder.appending(path: "test-token")
    let valid = token.appendingPathExtension("valid")
    try FileManager.default.moveItem(at: token, to: valid)
    try String(repeating: "0", count: 64).write(to: token, atomically: true, encoding: .utf8)
    let b = try await onceClosed { try await device("b", isConnected: false) }
    b.storage.setAutomaticSync(minutes: 5)
    await b.storage.syncNow()
    #expect(b.storage.sync.isPaused && b.storage.automaticSync == nil)
    try FileManager.default.removeItem(at: token)
    try FileManager.default.moveItem(at: valid, to: token)
    #expect(b.storage.sync.problem?.contains("API key") == true, "\(b.storage.sync.problem ?? "")")
    b.storage.setAutomaticSync(minutes: 0)
    await b.sync()
    #expect(!b.storage.sync.needsCredentials && b.storage.automaticSync == nil)
  }

  @Test func doesNotReadCredentialsAgainWhileOpen() async throws {
    let a = try await device("a")
    await a.sync()
    // The test build uses this file instead of Keychain. Further reads will fail.
    try FileManager.default.removeItem(at: a.folder.appending(path: "test-token"))
    await a.storage.syncNow()
    #expect(a.storage.sync.problem == nil)
    a.storage.setAutomaticSync(minutes: 5)
    let last = a.storage.sync.lastSync
    a.storage.scheduleSync(minute: .milliseconds(10), pause: .zero)
    for _ in 0..<80 where last == a.storage.sync.lastSync && a.storage.sync.problem == nil {
      try await Task.sleep(for: .milliseconds(25))
    }
    a.storage.setAutomaticSync(minutes: 0)
    #expect(a.storage.sync.lastSync != last)
    #expect(a.storage.sync.problem == nil)
  }

  @Test func onlyManualSyncCanAskForAccess() async throws {
    // On a fresh open, the test credential is readable only with interaction.
    let token = try await device("a").folder.appending(path: "test-token")
    try Data().write(to: token.appendingPathExtension("needs-approval"))
    let a = try await onceClosed { try await device("a", isConnected: false) }
    a.storage.setAutomaticSync(minutes: 5)
    a.storage.scheduleSync(minute: .milliseconds(10), pause: .zero)
    for _ in 0..<80 where !a.storage.sync.isPaused && a.storage.sync.lastSync == nil {
      try await Task.sleep(for: .milliseconds(25))
    }
    #expect(a.storage.sync.isPaused && a.storage.sync.lastSync == nil)
    for _ in 0..<80 where a.storage.sync.isRunning { try await Task.sleep(for: .milliseconds(25)) }
    await a.sync()
    #expect(a.storage.sync.lastSync != nil && !a.storage.sync.isPaused)
    let last = a.storage.sync.lastSync
    a.storage.scheduleSync(minute: .milliseconds(10), pause: .zero)
    for _ in 0..<80 where last == a.storage.sync.lastSync && a.storage.sync.problem == nil {
      try await Task.sleep(for: .milliseconds(25))
    }
    a.storage.setAutomaticSync(minutes: 0)
    #expect(a.storage.sync.lastSync != last && a.storage.sync.problem == nil)
  }

  @Test func pausesUntilManualSyncAfterDeniedAccess() async throws {
    let token = try await device("a").folder.appending(path: "test-token")
    let unavailable = token.appendingPathExtension("unavailable")
    try FileManager.default.moveItem(at: token, to: unavailable)
    let a = try await onceClosed { try await device("a", isConnected: false) }
    a.storage.setAutomaticSync(minutes: 5)
    a.storage.scheduleSync(minute: .milliseconds(10), pause: .zero)
    for _ in 0..<80 where a.storage.sync.problem == nil || a.storage.sync.isRunning {
      try await Task.sleep(for: .milliseconds(25))
    }
    #expect(a.storage.sync.problem?.contains("Keychain") == true)
    #expect(a.storage.automaticSync == nil)
    #expect(a.storage.sync.isPaused && a.storage.sync.minutes == 5)
    await a.storage.refreshSync()
    a.storage.scheduleSync(minute: .milliseconds(10), pause: .zero)
    #expect(a.storage.automaticSync == nil)
    try FileManager.default.moveItem(at: unavailable, to: token)
    try await Task.sleep(for: .milliseconds(200))
    #expect(a.storage.sync.lastSync == nil)
    await a.sync()
    #expect(a.storage.sync.lastSync != nil)
    #expect(a.storage.automaticSync != nil)
    a.storage.setAutomaticSync(minutes: 0)
  }

  @Test func syncsByItselfOncePaused() async throws {
    let a = try await device("a")
    a.storage.setAutomaticSync(minutes: 5)
    #expect(await a.storage.save())
    #expect(a.storage.sync.minutes == 5)
    a.storage.scheduleSync(minute: .milliseconds(20), pause: .milliseconds(500))
    let note = a.library.addNote(titled: "Automatic", in: nil)
    for number in 1...10 {
      try write("Typing \(number)", in: note.id, on: a)
      try await Task.sleep(for: .milliseconds(50))
      #expect(a.storage.sync.lastSync == nil)
    }
    for _ in 0..<100 where a.storage.sync.lastSync == nil { try await Task.sleep(for: .milliseconds(50)) }
    #expect(a.storage.sync.lastSync != nil)
    a.storage.setAutomaticSync(minutes: 0)
    #expect(a.storage.automaticSync == nil)
  }
}
