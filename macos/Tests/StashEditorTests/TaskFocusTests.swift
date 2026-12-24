import AppKit
import SwiftUI
import Testing

@testable import Stash
@testable import StashModel

@MainActor
struct TaskFocusTests {
  @Test func dismissingTaskPickersLeavesTitleUnselected() throws {
    let app = AppModel.sample()
    let task = try #require(app.library.tasks.first { $0.title == "Call the shelf supplier" })
    let window = NSWindow(contentRect: NSRect(x: -5000, y: 50, width: TaskPanel.width, height: 720), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = NSHostingView(rootView: TaskPanel(app: app, task: task).environment(app.reminders))

    func click(_ x: CGFloat, _ y: CGFloat) {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: type, location: NSPoint(x: x, y: 720 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        NSApp.sendEvent(event)
      }
      settle()
    }

    func settle() {
      RunLoop.main.run(until: Date().addingTimeInterval(0.25))
      NSApp.updateWindows()
    }

    window.alphaValue = 0
    window.orderFront(nil)
    settle()
    for (name, y) in [("Project", 150), ("Date", 194), ("Repeat", 238), ("Reminder", 282), ("Priority", 326), ("Status", 370), ("Tags", 414)] {
      window.makeFirstResponder(nil)
      click(152, CGFloat(y))
      let picker = try #require(window.childWindows?.first, "\(name)")
      picker.performClose(nil)
      settle()
      #expect(window.childWindows?.isEmpty != false, "\(name)")
      #expect((window.firstResponder as? NSTextView)?.string != task.title, "\(name)")
    }

    // A direct click must still start title editing.
    click(60, 75)
    #expect((window.firstResponder as? NSTextView)?.string == task.title)
  }
}
