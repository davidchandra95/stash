import AppKit
import SwiftUI

/// Handle keys before AppKit dispatches them, only inside the window containing this view.
struct WindowKeyCapture: NSViewRepresentable {
  let receive: (NSEvent) -> Bool
  func makeNSView(context: Context) -> CaptureView { CaptureView() }
  func updateNSView(_ view: CaptureView, context: Context) { view.receive = receive }
  static func dismantleNSView(_ view: CaptureView, coordinator: ()) { view.stop() }

  final class CaptureView: NSView {
    var receive: ((NSEvent) -> Bool)?
    private var monitor: Any?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self, let window, event.window === window else { return event }
        return receive?(event) == true ? nil : event
      }
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}
