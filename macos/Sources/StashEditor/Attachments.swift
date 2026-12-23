import AppKit
import StashDocument

/// A block without editable text: a divider, or a block this editor cannot edit yet.
final class LeafAttachment: NSTextAttachment {
  let node: Node
  init(_ node: Node) {
    self.node = node
    super.init(data: nil, ofType: nil)
    guard node.type.name != "horizontalRule" else {
      image = NSImage(size: NSSize(width: 1, height: 1))
      return
    }
    let name = node.type.name == "drawing" ? "Drawing" : "Unsupported block"
    image = Self.pill("\(name) (kept as is, not editable here yet)", size: 14, height: 34)
  }
  required init?(coder: NSCoder) { nil }
  override func isEqual(_ object: Any?) -> Bool { (object as? LeafAttachment)?.node === node }
  override var hash: Int { ObjectIdentifier(node).hashValue }

  static func pill(_ text: String, size: CGFloat, height: CGFloat, color: NSColor = Theme.secondary) -> NSImage {
    let label = NSAttributedString(
      string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
    let width = ceil(label.size().width) + 20
    return NSImage(size: NSSize(width: width, height: height), flipped: false) { bounds in
      Theme.fill.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
      label.draw(at: NSPoint(x: 10, y: (height - label.size().height) / 2))
      return true
    }
  }
}

/// An item inside a line of text: a checkbox, or a link to a note or task.
final class InlineAttachment: NSTextAttachment {
  let node: Node
  init(_ node: Node, size: CGFloat) {
    self.node = node
    super.init(data: nil, ofType: nil)
    switch node.type.name {
    case "inlineCheckbox":
      let done = node.attrs["checked"]?.bool == true, doing = node.attrs["doing"]?.bool == true
      let side = size + 1
      image = NSImage(size: NSSize(width: side, height: side), flipped: true) { bounds in
        drawCheckbox(bounds.insetBy(dx: 1, dy: 1), done: done, doing: doing)
        return true
      }
      bounds = NSRect(x: 0, y: -3, width: side, height: side)
    default:
      let title = node.attrs["fallbackTitle"]?.string ?? "Untitled"
      image = LeafAttachment.pill(title, size: size * 0.88, height: size * 1.4, color: Theme.ink)
      bounds = NSRect(origin: NSPoint(x: 0, y: -size * 0.33), size: image!.size)
    }
  }
  required init?(coder: NSCoder) { nil }
  override func isEqual(_ object: Any?) -> Bool { (object as? InlineAttachment)?.node === node }
  override var hash: Int { ObjectIdentifier(node).hashValue }
}

/// Draws a round checkbox. Expects a flipped context.
func drawCheckbox(_ rect: NSRect, done: Bool, doing: Bool) {
  let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
  if done {
    Theme.done.setFill()
    circle.fill()
    let check = NSBezierPath()
    let point = { (x: CGFloat, y: CGFloat) in
      NSPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
    }
    check.move(to: point(0.29, 0.52))
    check.line(to: point(0.44, 0.67))
    check.line(to: point(0.72, 0.36))
    check.lineWidth = rect.width * 0.115
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor.white.setStroke()
    check.stroke()
    return
  }
  circle.lineWidth = 2
  (doing ? Theme.done : Theme.secondary).setStroke()
  circle.stroke()
  if doing {
    Theme.done.setFill()
    let center = NSPoint(x: rect.midX, y: rect.midY)
    let half = NSBezierPath()
    half.appendArc(withCenter: center, radius: rect.width / 2 - 4, startAngle: 90, endAngle: 270)
    half.close()
    half.fill()
  }
}
