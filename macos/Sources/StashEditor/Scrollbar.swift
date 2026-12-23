import AppKit

/// Permanent scrollbars reserve 3 pt on either side of the thumb. Overlays keep AppKit's tracking area.
final class StashScroller: NSScroller {
  override class var isCompatibleWithOverlayScrollers: Bool { true }
  override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
    scrollerStyle == .legacy ? NSScrollView.stashGutter : super.scrollerWidth(for: controlSize, scrollerStyle: scrollerStyle)
  }

  override var isOpaque: Bool { false }

  // AppKit's default knob can extend outside a narrow track. Make its full width draggable.
  override func rect(for part: NSScroller.Part) -> NSRect {
    var rect = super.rect(for: part)
    guard scrollerStyle == .legacy, !rect.isEmpty, part == .knob || part == .knobSlot else { return rect }
    if bounds.height > bounds.width {
      rect.origin.x = 0
      rect.size.width = bounds.width
    } else {
      rect.origin.y = 0
      rect.size.height = bounds.height
    }
    return rect
  }

  override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

  override func drawKnob() {
    var knob = rect(for: .knob)
    guard !knob.isEmpty else { return }
    if bounds.height > bounds.width {
      knob.origin.x = floor(bounds.midX - 2)
      knob.size.width = 4
    } else {
      knob.origin.y = floor(bounds.midY - 2)
      knob.size.height = 4
    }
    Theme.strongFill.setFill()
    NSBezierPath(roundedRect: knob, xRadius: 2, yRadius: 2).fill()
  }
}

extension NSScrollView {
  package static let stashGutter: CGFloat = 10

  public func useStashScrollbars() {
    // AppKit determines the axis from the initial frame, then sizes the control itself.
    if hasVerticalScroller, !(verticalScroller is StashScroller) {
      verticalScroller = StashScroller(frame: NSRect(x: 0, y: 0, width: Self.stashGutter, height: 100))
    }
    if hasHorizontalScroller, !(horizontalScroller is StashScroller) {
      horizontalScroller = StashScroller(frame: NSRect(x: 0, y: 0, width: 100, height: Self.stashGutter))
    }
  }
}
