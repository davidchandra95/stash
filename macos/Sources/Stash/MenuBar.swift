import AppKit
import SwiftUI

/// The icon in the menu bar. A click shows today's tasks and habits and the latest notes, a right-click a few commands.
@MainActor
final class MenuBar: NSObject {
  private unowned let app: AppModel
  private var item: NSStatusItem?
  private var outside: Any?
  private var hidden = Date.distantPast
  private(set) lazy var panel: NSPanel = makePanel()

  init(_ app: AppModel) {
    self.app = app
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(keyWindowChanged), name: NSWindow.didResignKeyNotification, object: nil)
  }
  var isInstalled: Bool { item != nil }
  private(set) var isShown = false

  /// Follows the setting.
  func update() {
    guard app.preferences.showsMenuBarIcon != isInstalled else { return }
    if app.preferences.showsMenuBarIcon {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
      item.button?.image = Self.icon
      item.button?.toolTip = "Stash"
      item.button?.setAccessibilityLabel("Stash")
      item.button?.target = self
      item.button?.action = #selector(clicked)
      item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
      self.item = item
    } else {
      hide()
      item.map(NSStatusBar.system.removeStatusItem)
      item = nil
      // Without the icon a closed window would be hard to find.
      if app.isMainClosed { app.showMain() }
    }
  }

  @objc private func clicked() {
    let event = NSApp.currentEvent
    if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true { return showMenu() }
    // The click that closed the panel by taking its focus shouldn't open it again.
    if isShown { hide() } else if Date().timeIntervalSince(hidden) > 0.25 { show() }
  }
  func contextMenu() -> NSMenu {
    let menu = NSMenu()
    func add(_ title: String, _ action: Selector) { menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self }
    add("Show Stash", #selector(showStash))
    add("Settings…", #selector(showSettings))
    menu.addItem(.separator())
    add("Hide Menu Bar Icon", #selector(hideIcon))
    add("Quit Stash", #selector(quit))
    return menu
  }
  private func showMenu() {
    hide()
    // Only for this click, or the menu would open on every one.
    item?.menu = contextMenu()
    item?.button?.performClick(nil)
    item?.menu = nil
  }
  @objc private func showStash() { app.showMain() }
  @objc private func showSettings() {
    app.showMain()
    app.showSettings()
  }
  @objc private func hideIcon() { app.preferences.showsMenuBarIcon = false }
  @objc private func quit() { NSApp.terminate(nil) }

  // MARK: Panel

  func show() {
    guard !isShown else { return }
    guard let button = item?.button, let bar = button.window, let screen = bar.screen else { return }
    let icon = bar.convertToScreen(button.convert(button.bounds, to: nil)), size = panel.frame.size, area = screen.visibleFrame
    let x = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
    panel.setFrameOrigin(NSPoint(x: x, y: icon.minY - size.height - 6))
    isShown = true
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(nil)
    button.highlight(true)
    outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
      MainActor.assumeIsolated { self?.hide() }
    }
  }
  func hide() {
    guard isShown else { return }
    (isShown, hidden) = (false, Date())
    outside.map(NSEvent.removeMonitor)
    outside = nil
    item?.button?.highlight(false)
    panel.orderOut(nil)
  }
  /// Stays while one of its own pickers has the focus.
  @objc private func keyWindowChanged(_ notification: Notification) {
    guard isShown, let old = notification.object as? NSWindow else { return }
    let wasPicker = old !== panel && isPart(old)
    DispatchQueue.main.async { [self] in
      guard isShown else { return }
      if let new = NSApp.keyWindow { if !isPart(new) { hide() } } else if wasPicker { panel.makeKey() } else { hide() }
    }
  }
  private func isPart(_ window: NSWindow) -> Bool { window === panel || window.parent.map(isPart) ?? false }

  private final class Panel: NSPanel {
    var dismiss: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { dismiss() } else { super.keyDown(with: event) } }
  }
  /// It takes typing without bringing the app's windows forward.
  private func makePanel() -> NSPanel {
    let panel = Panel(
      contentRect: NSRect(x: 0, y: 0, width: 340, height: 480), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.dismiss = { [weak self] in self?.hide() }
    panel.isReleasedWhenClosed = false
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.hidesOnDeactivate = false
    (panel.isOpaque, panel.backgroundColor, panel.hasShadow) = (false, .clear, true)
    let content = NSHostingView(rootView: MenuBarView(app: app))
    content.sizingOptions = []
    panel.contentView = content
    panel.setContentSize(NSSize(width: 340, height: 480))
    return panel
  }

  /// The stacked note cards of the current app.
  static let icon: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
      NSColor.black.set()
      let card = NSBezierPath(roundedRect: NSRect(x: 3.25, y: 2.75, width: 11.5, height: 11.5), xRadius: 2.1, yRadius: 2.1)
      card.lineWidth = 1.35
      card.stroke()
      for line in [NSRect(x: 5.9, y: 6.15, width: 6.2, height: 1.2), NSRect(x: 5.9, y: 9.15, width: 4.2, height: 1.2), NSRect(x: 4.9, y: 15.6, width: 8.2, height: 1.2)] {
        NSBezierPath(roundedRect: line, xRadius: 0.6, yRadius: 0.6).fill()
      }
      return true
    }
    image.isTemplate = true
    return image
  }()
}
