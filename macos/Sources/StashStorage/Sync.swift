import Foundation
import StashDocument
import StashModel

/// What there is to say about syncing with the user's own server.
public struct SyncState: Equatable, Sendable {
  public internal(set) var isConnected = false
  public internal(set) var isRunning = false
  /// The address of the server, kept after signing out of it.
  public internal(set) var server = ""
  public internal(set) var lastSync: Date?
  /// Changes made here that the server doesn't have yet.
  public internal(set) var pending = 0
  /// What the last sync wants to be known, such as a note that was changed on two devices.
  public internal(set) var warnings: [String] = []
  /// Why the last sync failed.
  public internal(set) var problem: String?
  /// Only for this open library. The user's saved interval stays unchanged.
  public internal(set) var needsCredentials = false
  public var isPaused: Bool { needsCredentials && minutes > 0 }
  /// Syncs every few minutes. 0 is only by hand.
  public internal(set) var minutes = 0
}

struct SyncRecord: Decodable {
  let url: String, configured: Bool, lastSuccess: Int64?, pending: Int, warnings: [String]
}

extension Storage {
  // MARK: Connecting

  /// Connects this library to a server. The password is only sent to it, never kept.
  /// Nothing syncs yet.
  public func signIn(server: String, username: String, password: String) async throws {
    try await connect("sign_in_sync", ["url": server, "username": username, "password": password])
  }
  /// Connects with a token made on the server.
  public func connect(server: String, token: String) async throws { try await connect("configure_sync", ["url": server, "token": token]) }
  private func connect(_ call: String, _ input: [String: String]) async throws {
    let status: SyncRecord = try await file.call(call, input, usesNetwork: true)
    sync.problem = nil
    sync.needsCredentials = false
    showSync(status)
    scheduleSync()
  }
  /// Counts again what waits for the next sync.
  public func refreshSync() async {
    guard sync.isConnected, !sync.isRunning, let status: SyncRecord = try? await file.call("sync_status"), !sync.isRunning else { return }
    showSync(status)
  }
  func showSync(_ status: SyncRecord) {
    (sync.isConnected, sync.server, sync.pending, sync.warnings) = (status.configured, status.url, status.pending, status.warnings)
    sync.lastSync = status.lastSuccess.map { Date(timeIntervalSince1970: Double($0) / 1000) }
    sync.minutes = stored.appearance["autoSyncMinutes"]?.int ?? 0
  }

  // MARK: Automatic

  /// Kept with the settings of the current app, under the name it has there.
  public func setAutomaticSync(minutes: Int) {
    var settings = (stored.appearance.isNull ? Self.firstAppearance : stored.appearance).object!
    settings["autoSyncMinutes"] = .int(minutes)
    (stored.appearance, sync.minutes) = (.object(settings), minutes)
    changed(.notebooks)
    scheduleSync()
  }
  /// Waits for a pause in what the user does, so that nothing changes in front of them while they work.
  func scheduleSync(minute: Duration = .seconds(60), pause: Duration = .seconds(30)) {
    automaticSync?.cancel()
    guard sync.isConnected, sync.minutes > 0, !sync.needsCredentials else { return automaticSync = nil }
    let interval = minute * sync.minutes
    automaticSync = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: interval)
        while let last = self?.lastChange, last + pause > .now, !Task.isCancelled { try? await Task.sleep(until: last + pause) }
        if !Task.isCancelled { await self?.runSync(automatic: true) }
      }
    }
  }

  // MARK: Syncing

  /// Sends what changed here and takes in what changed elsewhere. Editing and saving go on meanwhile.
  public func syncNow() async { await runSync(automatic: false) }

  private func runSync(automatic: Bool) async {
    guard !workingOnFolder, conflicts.isEmpty, sync.isConnected, !sync.isRunning, !automatic || !sync.needsCredentials else { return }
    (sync.isRunning, sync.problem) = (true, nil)
    defer { sync.isRunning = false }
    do {
      guard await save() else { throw StorageError(message: Self.unsaved) }
      if automatic && Task.isCancelled { return }
      let call = automatic ? "transfer_changes_automatically" : "transfer_changes"
      let transferred: Transferred
      do {
        transferred = try await file.call(call, usesNetwork: true)
      } catch let error as StorageError {
        // A network failure can retry normally. Only credentials need a person.
        setCredentialPause(error.code == "keychain" || error.code == "signedOut")
        throw error
      }
      setCredentialPause(false)
      try await takeChanges(transferred)
    } catch {
      sync.problem = error.localizedDescription
      if let status: SyncRecord = try? await file.call("sync_status") { showSync(status) }
    }
  }
  private func setCredentialPause(_ paused: Bool) {
    guard sync.needsCredentials != paused else { return }
    sync.needsCredentials = paused
    scheduleSync()
  }

  private struct Transferred: Codable, Sendable { let `protocol`: Int64 }
  private static let unsaved = "Some changes on this Mac could not be saved, so they can’t be synced yet."

  /// Runs between two saves, so that no save is based on what the sync replaces.
  private func takeChanges(_ transferred: Transferred) async throws {
    var result: Result<Void, Error>?
    func add() {
      queue.add(.synced) { [self] in
        // What was changed here goes first. The library then knows it as a change of its own and
        // leaves it alone, and the server compares it with the next sync.
        if !queue.keys.isEmpty { return add() }
        do { result = .success(try await apply(transferred)) } catch { result = .failure(error) }
      }
    }
    add()
    do {
      while result == nil { try await queue.flush() }
    } catch {
      queue.remove(.synced)
      throw StorageError(message: Self.unsaved)
    }
    try result!.get()
  }
  private func apply(_ transferred: Transferred) async throws {
    guard problem == nil else { throw StorageError(message: Self.unsaved) }
    let status: SyncRecord = try await file.call("apply_changes", transferred)
    try await takeStored()
    showSync(status)
  }
  /// Shows what the file holds after it was changed by more than a save.
  func takeStored() async throws {
    let places = Dictionary(uniqueKeysWithValues: library.tasks.compactMap { task in task.dayOrder.map { (task.id, $0) } })
    var (new, loaded) = try await Self.read(file, places: places)
    // The contents that are in use here and may have changed.
    for index in loaded.notes.indices {
      let id = loaded.notes[index].id
      guard let old = stored.notes[id], let content = old.note?.content else { continue }
      var latest = content
      if old.revision != new.notes[id]?.revision || old.source?.fingerprint != new.notes[id]?.source?.fingerprint
          || old.source?.relativePath != new.notes[id]?.source?.relativePath
          || (old.source != nil && old.markdown == nil) {
        let loadedNote = try await file.loadedNote(id)
        let read = loadedNote.content
        new.notes[id]?.source = loadedNote.record.source
        new.notes[id]?.revision = loadedNote.record.revision
        new.notes[id]?.markdown = loadedNote.markdown
        // An unchanged note stays the same one, so an open editor keeps its place.
        if read != content { latest = read }
      } else {
        new.notes[id]?.markdown = old.markdown
      }
      loaded.notes[index].content = latest
      new.notes[id]?.note?.content = latest
    }
    merge(&new, &loaded)
    library.load(loaded.library())
    library.storedNotes = Set(new.notes.keys)
    stored = new
    (roots, conflicts) = (new.roots, new.conflicts)
    onSynced()
  }

  /// Keeps what was changed in the moment the sync took to apply. It is saved next, over the synced records.
  private func merge(_ new: inout Contents, _ loaded: inout Loaded) {
    if queue.keys.contains(.notebooks) {
      let changed = library.notebooks.filter { book in stored.notebooks[book.id].map { Notebook($0) != book } ?? true }.map(\.id)
      let deleted = stored.notebooks.keys.filter { library.notebook($0) == nil }
      Self.keep(Set(changed + deleted), of: library.notebooks, in: &loaded.notebooks)
      new.appearance = stored.appearance
    }
    Self.keep(changedProjects, of: library.projects, in: &loaded.projects)
    Self.keep(changedTasks, of: library.tasks, in: &loaded.tasks)
    Self.keep(changedHabits, of: library.habits, in: &loaded.habits)
    for key in changedCheckIns { loaded.checkIns[key.habit, default: [:]][key.day] = library.checkIn(key.habit, key.day) }

    for note in library.notes where stored.notes[note.id] == nil || queue.keys.contains(.note(note.id)) {
      var mine = note
      if let draft = draft(note.id) { (mine.title, mine.content) = (draft.title, draft.content) }
      let before = stored.notes[note.id]?.note
      guard let index = loaded.notes.firstIndex(where: { $0.id == note.id }) else {
        // New here, or deleted elsewhere while it was being written in.
        if before == nil || mine.content != nil { loaded.notes.append(mine) }
        continue
      }
      let theirs = loaded.notes[index]
      if let content = mine.content, theirs.content != before?.content, content != before?.content {
        // Both wrote in it. As on the server, theirs stays and mine becomes a copy.
        var copy = Note(id: newID(), title: mine.title + " (conflict copy)", notebookIDs: mine.isLinked ? [] : mine.notebookIDs, content: content, updated: mine.updated)
        (copy.status, copy.tags) = (mine.status, mine.tags)
        loaded.notes.append(copy)
        changed(.note(copy.id))
      } else {
        if mine.content == before?.content { mine.content = theirs.content }
        loaded.notes[index] = mine
      }
    }
  }
  private static func keep<Item: Identifiable>(_ ids: Set<String>, of mine: [Item], in all: inout [Item]) where Item.ID == String {
    for id in ids {
      let item = mine.first { $0.id == id }, index = all.firstIndex { $0.id == id }
      switch (item, index) {
      case (let item?, let index?): all[index] = item
      case (let item?, nil): all.append(item)
      case (nil, let index?): all.remove(at: index)
      case (nil, nil): break
      }
    }
  }
}
