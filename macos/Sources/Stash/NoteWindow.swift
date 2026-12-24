import AppKit
import StashModel
import SwiftUI

/// A note in a window of its own. It is either there or in the main window, so there is only ever one text being edited.
@MainActor
final class NoteWindow: NSObject, NSWindowDelegate {
  let id: String
  let window: NSWindow
  private unowned let app: AppModel

  init(_ app: AppModel, _ id: String, from opener: NSWindow?) {
    (self.app, self.id) = (app, id)
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 780, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    super.init()
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    window.contentMinSize = NSSize(width: 480, height: 360)
    let content = NSHostingView(rootView: NoteWindowView(app: app, id: id))
    content.sizingOptions = []
    window.contentView = content
    window.setContentSize(NSSize(width: 780, height: 720))
    if let opener { window.setFrameTopLeftPoint(NSPoint(x: opener.frame.minX + 28, y: opener.frame.maxY - 28)) } else { window.center() }
    window.delegate = self
  }
  func windowDidBecomeKey(_ notification: Notification) { app.keyNoteID = id }
  func windowDidResignKey(_ notification: Notification) { if app.keyNoteID == id { app.keyNoteID = nil } }
  func windowWillClose(_ notification: Notification) {
    // A closed window would otherwise still follow the note, and take its text out of the main window.
    window.contentView = nil
    app.noteWindowClosed(id)
  }
}

private struct NoteWindowView: View {
  let app: AppModel
  let id: String
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @State private var window: NSWindow?

  var body: some View {
    let note = app.library.note(id), title = note?.displayTitle ?? "Untitled"
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Color.clear.frame(width: 84, height: 1)
        Text(title).font(InterfaceType.documentTitle).foregroundStyle(Color.secondaryInk).lineLimit(1)
          .frame(maxWidth: .infinity).allowsHitTesting(false)
        HStack(spacing: 0) {
          Spacer(minLength: 0)
          if let note {
            Dropdown(width: 264) { NoteItems(app: app, note: note, place: .window).choices } label: {
              ToolbarIcon(symbol: "ellipsis")
            }
            .fixedSize().accessibilityLabel("More")
          }
        }
        .frame(width: 84)
      }
      .padding(.horizontal, 14)
      .frame(height: 56)
      .background { WindowHandle().background(Color.paper) }
      .zIndex(1)
      if let open = app.openNote(id) { NoteScreen(app: app, note: open).clipped() }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .bottom) { Messages(app: app, place: .note(id)).padding(.bottom, 84) }
    .messageMotion(app, isOff: !app.preferences.hasMotion || reducesMotion)
    .font(.interface(size: NSFont.systemFontSize))
    .environment(app.reminders)
    .environment(\.calendarFirstWeekday, app.calendar.options.firstWeekday)
    .foregroundStyle(Color.ink)
    .background(Color.paper)
    .tint(.accent)
    .ignoresSafeArea()
    .background(WindowReader { window = $0 })
    // For the Window menu and Mission Control.
    .onChange(of: title, initial: true) { window?.title = title }
    .onChange(of: window) { window?.title = title }
  }
}
