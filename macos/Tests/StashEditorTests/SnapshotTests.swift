import AppKit
import StashDocument
import Testing

@testable import StashEditor

/// Draws the sample note to PNG files for a visual check. Set `STASH_SNAPSHOTS` to a folder.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"] != nil))
func drawsTheSampleNote() async throws {
  let folder = URL(filePath: ProcessInfo.processInfo.environment["STASH_SNAPSHOTS"]!)
  let sample = URL(filePath: #filePath).appending(path: "../../../Sources/Stash/Resources/sample.json")
    .standardizedFileURL
  for (name, appearance, width) in [
    ("light", NSAppearance.Name.aqua, 1000.0), ("dark", .darkAqua, 1000), ("narrow", .aqua, 480),
  ] {
    let view = NoteTextView(try NoteEditor(Node(json: JSONValue(data: Data(contentsOf: sample)))))
    view.titleField.stringValue = "Harbour weekend"
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: width, height: 1250), styleMask: .borderless, backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    view.frame = NSRect(x: 0, y: 0, width: width, height: 1250)
    // As in the app, the note is in a scroll view, which decides how much of it is laid out.
    let scroll = NSScrollView(frame: view.frame)
    scroll.documentView = view
    window.contentView = scroll
    scroll.layoutSubtreeIfNeeded()
    // Pictures are read in the background. Draw once before that, as the app does.
    view.cacheDisplay(in: view.bounds, to: view.bitmapImageRepForCachingDisplay(in: view.bounds)!)
    try await Task.sleep(for: .seconds(0.3))
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
  }
}
