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
    image = Self.pill("Unsupported block (kept as is)", size: 14, height: 34)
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

/// Display data only. The document saves the task ID and fallback title.
public struct TaskAppearance: Equatable {
  let done: Bool
  let doing: Bool
  let cancelled: Bool
  let detail: String
  let mark: NSImage?
  public init(done: Bool, doing: Bool, cancelled: Bool = false, detail: String, mark: NSImage? = nil) {
    self.mark = mark
    (self.done, self.doing, self.cancelled, self.detail) = (done, doing, cancelled, detail)
  }
}

/// An item inside a line of text: a checkbox, or a link to a note or task.
final class InlineAttachment: NSTextAttachment {
  let node: Node
  /// What the link is called now.
  private(set) var title: String
  private let font: NSFont

  private(set) var task: TaskAppearance?
  init(_ node: Node, title: String, _ attributes: [NSAttributedString.Key: Any], task: TaskAppearance? = nil) {
    self.task = task
    (self.node, self.title) = (node, title)
    font = attributes[.font] as? NSFont ?? .systemFont(ofSize: Theme.size)
    super.init(data: nil, ofType: nil)
    if node.type.name == "inlineCheckbox" {
      let done = node.attrs["checked"]?.bool == true, doing = node.attrs["doing"]?.bool == true
      let side = font.pointSize + 1
      image = NSImage(size: NSSize(width: side, height: side), flipped: true) { bounds in
        drawCheckbox(bounds.insetBy(dx: 1, dy: 1), done: done, doing: doing)
        return true
      }
      bounds = NSRect(x: 0, y: -3, width: side, height: side)
    } else {
      draw()
    }
  }
  required init?(coder: NSCoder) { nil }
  override func isEqual(_ object: Any?) -> Bool { (object as? InlineAttachment)?.node === node }
  override var hash: Int { ObjectIdentifier(node).hashValue }

  /// Returns whether it now looks different.
  func rename(_ title: String, task: TaskAppearance? = nil) -> Bool {
    guard node.referenceID != nil, title != self.title || task != self.task else { return false }
    self.task = task
    self.title = title
    draw()
    return true
  }
  /// Looks like any other link.
  private var label: NSAttributedString {
    let line = NSMutableParagraphStyle()
    line.lineBreakMode = .byTruncatingTail
    if node.type.name == "taskReference" {
      let closed = task?.done == true || task?.cancelled == true
      let result = NSMutableAttributedString(string: title, attributes: [
        .font: NSFont.systemFont(ofSize: font.pointSize * 0.88, weight: .medium),
        .foregroundColor: task == nil || closed ? Theme.secondary : Theme.ink,
        .strikethroughStyle: closed ? NSUnderlineStyle.single.rawValue : 0, .paragraphStyle: line,
      ])
      if let task, !task.detail.isEmpty {
        result.append(NSAttributedString(string: "  " + task.detail, attributes: [
          .font: NSFont.systemFont(ofSize: font.pointSize * 0.75), .foregroundColor: Theme.secondary, .paragraphStyle: line]))
      }
      return result
    }
    return NSAttributedString(
      string: title,
      attributes: [
        .font: font, .foregroundColor: Theme.accent, .underlineStyle: NSUnderlineStyle.single.rawValue,
        .underlineColor: Theme.accent.withAlphaComponent(0.4), .paragraphStyle: line,
      ])
  }
  private func draw() {
    let chip = node.type.name == "taskReference"
    let size = NSSize(width: ceil(label.size().width) + (chip ? font.pointSize + 18 : 1),
      height: ceil(font.ascender - font.descender) + (chip ? 4 : 0))
    image = picture(size)
    image?.accessibilityDescription = title
    bounds = NSRect(origin: NSPoint(x: 0, y: font.descender - (chip ? 2 : 0)), size: size)
  }
  private func picture(_ size: NSSize) -> NSImage {
    let chip = node.type.name == "taskReference"
    return NSImage(size: size, flipped: true) { [label, font, task] bounds in
      if chip {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        Theme.line.setStroke()
        if task == nil { outline.setLineDash([3, 2], count: 2, phase: 0) }
        outline.stroke()
        let side = font.pointSize
        let icon = NSRect(x: 5, y: bounds.midY - side / 2, width: side, height: side)
        if let mark = task?.mark {
          mark.draw(in: icon, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
          drawCheckbox(icon, done: task?.done == true, doing: task?.doing == true, cancelled: task?.cancelled == true)
        }
        let text = NSRect(x: side + 10, y: bounds.midY - label.size().height / 2,
          width: max(0, bounds.width - side - 17), height: label.size().height + 1)
        label.draw(with: text, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        return true
      }
      label.draw(with: NSRect(x: 0, y: font.ascender, width: bounds.width, height: 0), options: [])
      return true
    }
  }
  /// A long title ends at the edge of the page.
  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
    proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    var bounds = bounds
    let style = attributes[.block] as? BlockStyle
    let room = (textContainer?.size.width ?? 0) - (style?.indent ?? 0) - (style?.panel == nil ? 0 : 18)
    if node.referenceID != nil, room > 40 { bounds.size.width = min(bounds.width, room) }
    return bounds
  }
  override func image(
    for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?
  ) -> NSImage? {
    node.referenceID != nil && bounds.width < self.bounds.width ? picture(bounds.size) : image
  }
}
/// Draws a round checkbox. Expects a flipped context.
func drawCheckbox(_ rect: NSRect, done: Bool, doing: Bool, cancelled: Bool = false) {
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
  if cancelled {
    let cross = NSBezierPath(), d = rect.width * 0.15
    cross.move(to: .init(x: rect.midX - d, y: rect.midY - d))
    cross.line(to: .init(x: rect.midX + d, y: rect.midY + d))
    cross.move(to: .init(x: rect.midX + d, y: rect.midY - d))
    cross.line(to: .init(x: rect.midX - d, y: rect.midY + d))
    cross.lineCapStyle = .round
    cross.lineWidth = 1.5
    cross.stroke()
  } else if doing {
    Theme.done.setFill()
    let center = NSPoint(x: rect.midX, y: rect.midY)
    let half = NSBezierPath()
    half.appendArc(withCenter: center, radius: rect.width / 2 - 4, startAngle: 90, endAngle: 270)
    half.close()
    half.fill()
  }
}
