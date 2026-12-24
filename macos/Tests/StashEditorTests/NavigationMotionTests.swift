import AppKit
import SwiftUI
import Testing

@testable import Stash

@MainActor @Suite(.serialized)
struct NavigationMotionTests {
  @Test func rapidTabChangesKeepTheEditorAndSelection() async throws {
    let app = AppModel.sample()
    app.open("garden")
    let window = try await ShellTests.window(app, NSSize(width: 900, height: 650))
    defer { window.close() }
    let first = try #require(app.note)
    first.view.setSelectedRange(NSRange(location: 2, length: 2))
    let selection = first.view.selectedRange()
    for enabled in [true, false] {
      app.preferences.hasMotion = enabled
      app.open("harbour", inNewTab: true)
      try await Task.sleep(for: .milliseconds(50))
      app.open("garden")
      try await Task.sleep(for: .milliseconds(60))
      #expect(app.note === first)
      #expect(first.view.window === window)
      #expect(first.view.selectedRange() == selection)
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
  func drawsTabChanges() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
    let app = AppModel.sample()
    let window = try await ShellTests.window(app, NSSize(width: 1280, height: 800))
    defer { window.close() }
    let view = try #require(window.contentView)
    func draw(_ name: String, _ delay: Int) async throws {
      try await Task.sleep(for: .milliseconds(delay))
      let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name + ".png"))
    }
    app.show(.tasks)
    try await draw("enter-tasks", 50)
    try await draw("today", 300)
    app.taskList = .completed
    try await draw("enter-completed", 40)
    try await draw("completed", 350)
    app.show(.projects)
    try await draw("cards", 350)
    app.projectLayout = .timeline
    try await draw("enter-timeline", 45)
    try await draw("timeline", 330)
    app.preferences.hasMotion = false
    app.projectLayout = .cards
    try await draw("motion-off", 45)
  }
}
