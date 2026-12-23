import AppKit
import SwiftUI

struct ShortcutSetting: View {
  let app: AppModel
  let command: MacCommand
  @State private var recording = false
  @State private var warning: String?

  var body: some View {
    let keys = app.keyLabel(command)
    Button {
      warning = nil
      recording = true
    } label: {
      Text(keys.isEmpty ? "Add" : keys)
        .font(.system(size: 13, weight: .medium)).foregroundStyle(keys.isEmpty ? Color.secondaryInk : .ink)
        .padding(.horizontal, 10).frame(minWidth: 52, minHeight: 28)
        .background(Color.raisedFill, in: .rect(cornerRadius: 7))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Change shortcut for \(command.definition.name)")
    .accessibilityValue(keys.isEmpty ? "None" : keys)
    .popover(isPresented: $recording) {
      VStack(alignment: .leading, spacing: 12) {
        Text(command.definition.name).font(.system(size: 15, weight: .semibold))
        Text(warning ?? "Press a shortcut with ⌘ or ⌃. Press Esc to cancel.").settingsNote()
        HStack {
          Button("Clear") { assign("") }.disabled(keys.isEmpty)
          Button("Use Default") { assign(command.definition.key) }
            .disabled(app.preferences.shortcuts[command.id] == nil)
          Spacer()
          Button("Cancel") { recording = false }
        }
        .buttonStyle(BlockButtonStyle(isRaised: true))
      }
      .padding(16).frame(width: 308)
      .background(ShortcutCapture { event in
        if event.keyCode == 53 { recording = false }
        else if let key = MacCommand.binding(for: event) { assign(key) }
      })
    }
  }

  private func assign(_ key: String) {
    if let problem = command.conflict(key, in: app.preferences) {
      warning = problem
    } else {
      app.preferences.shortcuts[command.id] = key == command.definition.key ? nil : key
      recording = false
    }
  }
}

/// Capture a shortcut before menu dispatch, only inside this recording popover.
private struct ShortcutCapture: NSViewRepresentable {
  let receive: (NSEvent) -> Void
  func makeNSView(context: Context) -> CaptureView { CaptureView() }
  func updateNSView(_ view: CaptureView, context: Context) { view.receive = receive }
  static func dismantleNSView(_ view: CaptureView, coordinator: ()) { view.stop() }

  final class CaptureView: NSView {
    var receive: ((NSEvent) -> Void)?
    private var monitor: Any?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard let self, let window, event.window === window, window.isVisible else { return event }
        if !event.isARepeat { receive?(event) }
        return nil
      }
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}
