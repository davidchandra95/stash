import SwiftUI

// Both SwiftUI's .popover and our AppKit pickers host SwiftUI content.
// Leave system popovers with their own AppKit controllers alone.
private protocol HostedPopoverContent {}
extension NSHostingView: HostedPopoverContent {}

@MainActor
final class PopoverMotion: NSObject {
  private let enabled: () -> Bool

  init(enabled: @escaping () -> Bool) {
    self.enabled = enabled
    super.init()
    for name in [NSPopover.willShowNotification, NSPopover.didShowNotification, NSPopover.willCloseNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(update), name: name, object: nil)
    }
  }

  @objc private func update(_ notification: Notification) {
    guard let popover = notification.object as? NSPopover,
          let view = popover.contentViewController?.view, view is HostedPopoverContent else { return }
    // SwiftUI resets animates before dismissal, so turn it off at both boundaries.
    guard notification.name == NSPopover.didShowNotification else {
      popover.animates = false
      return
    }
    guard enabled(), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
          let layer = view.window?.contentView?.layer else { return }

    // Match .pop in documents/stash-2. Animate only the presentation layer so
    // the picker is ready for clicks and keyboard input at its final size.
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0.4
    fade.toValue = 1
    let move = CABasicAnimation(keyPath: "transform")
    let scale = 0.98
    let x = (0.5 - layer.anchorPoint.x) * layer.bounds.width * (1 - scale)
    let y = (0.5 - layer.anchorPoint.y) * layer.bounds.height * (1 - scale)
    let up: CGFloat = layer.superlayer?.isGeometryFlipped == true ? -5 : 5
    move.fromValue = CATransform3DMakeAffineTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x, ty: y + up))
    move.toValue = CATransform3DIdentity
    let entrance = CAAnimationGroup()
    entrance.duration = 0.16
    entrance.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
    entrance.animations = [fade, move]
    layer.add(entrance, forKey: "stash.popover")
  }
}
