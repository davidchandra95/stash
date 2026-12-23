import Foundation

/// Saves one thing after another, once changes pause for a moment and at the latest every 2 seconds.
/// The rules are those of `src/storage/saveQueue.ts`: a save that failed is kept exactly as it was
/// and goes first when saving is tried again. Newer changes wait behind it.
@MainActor
final class SaveQueue<Key: Hashable> {
  typealias Job = () async throws -> Void
  enum Status: Equatable { case saved, saving, failed }

  private var waiting: [Key: Job] = [:]
  private var order: [Key] = []
  private var failed: Job?
  private var running: Task<Void, Error>?
  private var timer: Task<Void, Never>?
  private var firstChange = ContinuousClock.now, lastChange = ContinuousClock.now
  private let idle: Duration, longest: Duration
  /// Goes before everything else.
  private let urgent: Key?
  private(set) var status = Status.saved { didSet { if status != oldValue { onStatus(status) } } }
  var onStatus: (Status) -> Void = { _ in }

  init(idle: Duration = .milliseconds(750), longest: Duration = .seconds(2), urgent: Key? = nil) {
    (self.idle, self.longest, self.urgent) = (idle, longest, urgent)
  }
  /// What was changed and isn't being saved yet.
  var keys: Set<Key> { Set(waiting.keys) }
  func remove(_ key: Key) {
    waiting[key] = nil
    order.removeAll { $0 == key }
  }
  /// Replaces what waits under the same key, and moves behind anything it may depend on.
  func add(_ key: Key, _ job: @escaping Job) {
    if waiting.updateValue(job, forKey: key) != nil { order.removeAll { $0 == key } }
    order.append(key)
    if status == .failed { return }
    status = .saving
    lastChange = .now
    if timer == nil {
      firstChange = lastChange
      wait()
    }
  }
  /// One timer that looks again when it ends, so that typing only has to note the time.
  private func wait() {
    timer = Task { [weak self] in
      while let due = self?.due, due > .now {
        try? await Task.sleep(until: due)
        if Task.isCancelled { return }
      }
      self?.timer = nil
      try? await self?.flush()
    }
  }
  private var due: ContinuousClock.Instant { min(lastChange + idle, firstChange + longest) }

  /// Saves everything now, including what failed before.
  func flush() async throws {
    timer?.cancel()
    timer = nil
    if let running { return try await running.value }
    guard failed != nil || !waiting.isEmpty else { return }
    status = .saving
    let task = Task { try await drain() }
    running = task
    try await task.value
  }
  private func drain() async throws {
    // Not left to whoever waits for it: something may be added before they get to run.
    defer { running = nil }
    do {
      while let job = next() {
        failed = job
        try await job()
        failed = nil
      }
      status = .saved
    } catch {
      status = .failed
      throw error
    }
  }
  private func next() -> Job? {
    if let failed { return failed }
    guard let key = urgent.flatMap({ waiting[$0] == nil ? nil : $0 }) ?? order.first else { return nil }
    order.removeAll { $0 == key }
    return waiting.removeValue(forKey: key)
  }
}
