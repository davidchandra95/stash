import Foundation
import Testing

@testable import StashStorage

@MainActor
struct SaveQueueTests {
  private struct Broken: Error {}
  private final class Log { var saves: [String] = [], isBroken = false }
  private let log = Log()
  private func job(_ name: String) -> SaveQueue<String>.Job {
    { [log] in
      log.saves.append(name)
      if log.isBroken { throw Broken() }
    }
  }

  @Test func savesOnceTypingPauses() async throws {
    let queue = SaveQueue<String>(idle: .milliseconds(60), longest: .seconds(10))
    for index in 0..<5 {
      queue.add("note", job("\(index)"))
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(log.saves.isEmpty && queue.status == .saving)
    try await Task.sleep(for: .milliseconds(200))
    #expect(log.saves == ["4"] && queue.status == .saved)
  }
  @Test func savesDuringLongTyping() async throws {
    let queue = SaveQueue<String>(idle: .milliseconds(150), longest: .milliseconds(200))
    for index in 0..<40 {
      queue.add("note", job("\(index)"))
      try await Task.sleep(for: .milliseconds(15))
    }
    #expect(log.saves.count >= 1)
  }
  @Test func repeatsAFailedSaveBeforeNewerOnes() async throws {
    let queue = SaveQueue<String>(idle: .milliseconds(10), urgent: "notebooks")
    log.isBroken = true
    queue.add("note", job("old"))
    await #expect(throws: Broken.self) { try await queue.flush() }
    #expect(queue.status == .failed)
    queue.add("note", job("new"))
    queue.add("task", job("task"))
    queue.add("notebooks", job("notebooks"))
    try await Task.sleep(for: .milliseconds(80))
    #expect(log.saves == ["old"], "Nothing is tried again by itself")
    log.isBroken = false
    try await queue.flush()
    #expect(log.saves == ["old", "old", "notebooks", "new", "task"] && queue.status == .saved)
  }
}
