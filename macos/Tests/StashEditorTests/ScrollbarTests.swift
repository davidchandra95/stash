import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashDocument
@testable import StashEditor

@MainActor @Suite(.serialized)
struct ScrollbarTests {
  private func scrollViews(in view: NSView) -> [NSScrollView] {
    (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrollViews(in: $0) }
  }

  @Test(arguments: [false, true])
  func noteListAndSlashMenu(dark: Bool) async throws {
    let app = AppModel.sample()
    app.show(.notes)
    app.open("week")
    let note = try #require(app.note)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 650), styleMask: .titled, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let screen = NSHostingView(rootView: MainWindow(app: app))
    screen.sizingOptions = []
    window.contentView = screen
    screen.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(150))
    note.view.focus()
    note.view.editor.select(note.doc.firstChild!.nodeSize - 1)
    note.view.press(.enter)
    note.view.insertText("/", replacementRange: NSRange(location: NSNotFound, length: 0))
    try await Task.sleep(for: .milliseconds(150))
    let menu = try #require(note.linkList)
    let side = try #require(scrollViews(in: screen).first { $0.frame.width == 280 })
    let popup = try #require(scrollViews(in: menu).first)
    for view in [side, popup, note.scroll] {
      #expect(view.verticalScroller is StashScroller)
    }
    for view in [side, popup] {
      let clip = view.contentView
      let before = clip.bounds.minY
      clip.scroll(to: NSPoint(x: 0, y: before + 40))
      view.reflectScrolledClipView(clip)
      #expect(clip.bounds.minY > before)
      #expect((view.verticalScroller?.doubleValue ?? 0) > 0)
    }
  }

  @Test(arguments: [false, true])
  func defaultSpacingFollowsOverflow(horizontal: Bool) async throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: .titled, backing: .buffered, defer: false)
    var contentSize = CGSize.zero
    let host = NSHostingView(rootView: StashScrollView(horizontal ? .horizontal : .vertical) {
      Color.blue
        .frame(width: horizontal ? 500 : nil, height: horizontal ? nil : 500)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { contentSize = $0 }
    })
    host.sizingOptions = []
    window.contentView = host
    for side in [300, 600, 350] {
      window.setContentSize(NSSize(width: side, height: side))
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
      let scroll = try #require(scrollViews(in: host).first)
      let bar = try #require(horizontal ? scroll.horizontalScroller : scroll.verticalScroller)
      #expect(bar is StashScroller)
      let gutter: CGFloat = side < 500 && scroll.scrollerStyle == .legacy ? 10 : 0
      #expect((horizontal ? contentSize.height : contentSize.width) == CGFloat(side) - gutter)
    }
  }

  @Test func fullGutterTracksTheThumb() throws {
    let frame = NSRect(x: 0, y: 0, width: 280, height: 400)
    let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
    let scroll = NSScrollView(frame: frame)
    scroll.scrollerStyle = .legacy
    scroll.hasVerticalScroller = true
    scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 800))
    scroll.useStashScrollbars()
    window.contentView = scroll
    scroll.tile()
    let bar = try #require(scroll.verticalScroller)
    #expect(scroll.contentSize.width == 270)
    #expect(bar.frame.width == 10)
    for x in [0.5, 9.5] {
      let point = NSPoint(x: x, y: bar.rect(for: .knob).midY)
      #expect(bar.testPart(bar.convert(point, to: nil)) == .knob)
    }
  }

  @Test func keepsHiddenAxesAndOverlayTracking() throws {
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    scroll.scrollerStyle = .overlay
    scroll.hasHorizontalScroller = true
    scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 80))
    scroll.useStashScrollbars()
    scroll.tile()
    let bar = try #require(scroll.horizontalScroller as? StashScroller)
    #expect(!scroll.hasVerticalScroller)
    #expect(scroll.scrollerStyle == .overlay)
    #expect(bar.frame.width > bar.frame.height)
    #expect(!bar.isOpaque)
    scroll.useStashScrollbars()
    #expect(scroll.horizontalScroller === bar)
  }

  @Test func transcript() async throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: .titled, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: TextEditor(text: .constant(String(repeating: "Hello world ", count: 100)))
      .background(ScrollbarInstaller(forTextEditor: true)))
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(100))
    #expect(scrollViews(in: host).first?.verticalScroller is StashScroller)
  }
}
