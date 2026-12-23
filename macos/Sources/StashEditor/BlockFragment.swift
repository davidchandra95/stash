import AppKit

/// Lays out one paragraph and draws what surrounds its text: markers, dividers and shading.
final class BlockFragment: NSTextLayoutFragment {
  let style: BlockStyle

  init(textElement: NSTextElement, style: BlockStyle) {
    self.style = style
    super.init(textElement: textElement, range: textElement.elementRange)
  }
  required init?(coder: NSCoder) { nil }

  private var containerWidth: CGFloat { textLayoutManager?.textContainer?.size.width ?? 0 }
  private var hasDecoration: Bool {
    style.marker != nil || style.panel != nil || style.kind == .leaf("horizontalRule")
  }

  // TextKit ignores paragraphSpacingBefore at the start of the document.
  // A fragment margin keeps the code header above the first line there, too.
  override var topMargin: CGFloat {
    if style.kind == .code && style.panelStart { return style.spacingBefore + 34 }
    return super.topMargin
  }

  override var renderingSurfaceBounds: CGRect {
    let bounds = super.renderingSurfaceBounds
    guard hasDecoration else { return bounds }
    let frame = layoutFragmentFrame
    return bounds.union(CGRect(x: -frame.minX, y: -1, width: containerWidth, height: frame.height + 2))
  }

  override func draw(at point: CGPoint, in context: CGContext) {
    if hasDecoration {
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
      drawDecoration(CGPoint(x: point.x - layoutFragmentFrame.minX, y: point.y))
      NSGraphicsContext.restoreGraphicsState()
    }
    drawMatches(point, context)
    super.draw(at: point, in: context)
  }

  /// Shades what was found in this paragraph. The current one stands out.
  private func drawMatches(_ point: CGPoint, _ context: CGContext) {
    guard let layout = textLayoutManager, let view = layout.textContainer?.textView as? BlockTextView, !view.root.matches.isEmpty else { return }
    let projection = view.projection, base = view.base
    let start = layout.offset(from: layout.documentRange.location, to: rangeInElement.location)
    guard start < projection.textLength else { return }
    let block = projection.blocks[projection.index(atText: start)]
    let place = (base + block.docStart)...(base + block.docStart + block.docLength)
    for (index, match) in view.root.matches.enumerated() where place.contains(match.from) && place.contains(match.to) {
      let from = projection.textLocation(match.from - base) - start, to = projection.textLocation(match.to - base) - start
      context.setFillColor((index == view.root.currentMatch ? Theme.currentMatch : Theme.highlight).cgColor)
      for line in textLineFragments {
        let first = max(from, line.characterRange.location), last = min(to, NSMaxRange(line.characterRange))
        guard last > first else { continue }
        let bounds = line.typographicBounds, left = line.locationForCharacter(at: first).x
        let right = last < NSMaxRange(line.characterRange) ? line.locationForCharacter(at: last).x : bounds.maxX - bounds.minX
        let size = Projection.fontSize(style), baseline = bounds.minY + line.glyphOrigin.y
        let rect = CGRect(x: point.x + bounds.minX + left - 1, y: point.y + baseline - size * 1.02, width: right - left + 2, height: size * 1.34)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil))
        context.fillPath()
      }
    }
  }

  /// The marker's area, measured from the text container's left edge and this fragment's top.
  var markerRect: CGRect? {
    guard let marker = style.marker, let line = textLineFragments.first else { return nil }
    let bounds = line.typographicBounds
    // Spacing is part of the line, so center on the letters instead.
    let baseline = bounds.minY + line.glyphOrigin.y
    let size = Projection.fontSize(style)
    let middle = baseline - size * 0.36
    switch marker {
    case .task, .section:
      let side: CGFloat = 19
      let gap: CGFloat = marker.isSection ? 5 : 11
      return CGRect(x: style.indent - side - gap, y: middle - side / 2, width: side, height: side)
    default:
      return CGRect(
        x: style.indent - Theme.listIndent, y: baseline - size, width: Theme.listIndent, height: size * 1.2)
    }
  }

  private func drawDecoration(_ origin: CGPoint) {
    if let panel = style.panel { drawPanel(panel, origin) }
    if style.panelStart, let language = style.codeLanguage {
      let label = NSRect(x: origin.x + style.indent, y: origin.y + style.spacingBefore + 9,
        width: max(0, containerWidth - style.indent - 86), height: 16)
      (language as NSString).draw(in: label, withAttributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium), .foregroundColor: Theme.secondary,
      ])
    }
    if style.kind == .leaf("horizontalRule") {
      Theme.line.setFill()
      let y = (origin.y + layoutFragmentFrame.height / 2).rounded()
      NSRect(x: origin.x + style.indent, y: y, width: containerWidth - style.indent, height: 1).fill()
    }
    guard let marker = style.marker, let line = textLineFragments.first,
      let rect = markerRect?.offsetBy(dx: origin.x, dy: origin.y)
    else { return }
    let baseline = origin.y + line.typographicBounds.minY + line.glyphOrigin.y
    let size = Projection.fontSize(style)
    switch marker {
    case .task(let done, let doing): drawCheckbox(rect, done: done, doing: doing)
    case .bullet(let depth):
      let side: CGFloat = 6
      let dot = NSRect(
        x: origin.x + style.indent - 15 - side / 2, y: baseline - size * 0.27 - side / 2, width: side, height: side)
      Theme.secondary.set()
      if depth % 3 == 1 {
        let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.5, dy: 0.5))
        ring.lineWidth = 1.3
        ring.stroke()
      } else if depth % 3 == 2 {
        NSBezierPath(rect: dot.insetBy(dx: 0.5, dy: 0.5)).fill()
      } else {
        NSBezierPath(ovalIn: dot).fill()
      }
    case .label(let text):
      var font = Theme.font(size: size, weight: .regular)
      var color = Theme.secondary
      if case .heading = style.kind {
        font = Theme.font(size: size, weight: .bold)
        color = Theme.ink
      }
      let label = NSAttributedString(
        string: text,
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: style.kind == .paragraph ? .regular : .bold),
          .foregroundColor: color,
        ])
      label.draw(
        at: NSPoint(x: origin.x + style.indent - label.size().width - 8, y: baseline - font.ascender))
    case .quote:
      let font = Theme.font(size: size * 2.1, weight: .bold)
      NSAttributedString(string: "\u{201C}", attributes: [.font: font, .foregroundColor: Theme.ink])
        .draw(at: NSPoint(x: origin.x + style.indent - 32, y: baseline + size * 0.75 - font.ascender))
    case .section(let open):
      let chevron = NSBezierPath()
      let center = NSPoint(x: rect.midX, y: rect.midY), arm: CGFloat = 4
      if open {
        chevron.move(to: NSPoint(x: center.x - arm, y: center.y - arm / 2))
        chevron.line(to: NSPoint(x: center.x, y: center.y + arm / 2))
        chevron.line(to: NSPoint(x: center.x + arm, y: center.y - arm / 2))
      } else {
        chevron.move(to: NSPoint(x: center.x - arm / 2, y: center.y - arm))
        chevron.line(to: NSPoint(x: center.x + arm / 2, y: center.y))
        chevron.line(to: NSPoint(x: center.x - arm / 2, y: center.y + arm))
      }
      chevron.lineWidth = 2
      chevron.lineCapStyle = .round
      chevron.lineJoinStyle = .round
      Theme.ink.setStroke()
      chevron.stroke()
    }
  }

  private func drawPanel(_ left: CGFloat, _ origin: CGPoint) {
    var rect = NSRect(
      x: origin.x + left, y: origin.y, width: containerWidth - left, height: layoutFragmentFrame.height)
    if style.panelStart {
      rect.origin.y += style.spacingBefore
      rect.size.height -= style.spacingBefore
    }
    if style.panelEnd { rect.size.height -= style.spacingAfter }
    // Overlap neighbors slightly so no seam shows between lines.
    if !style.panelStart {
      rect.origin.y -= 1
      rect.size.height += 1
    }
    if !style.panelEnd { rect.size.height += 1 }
    let radius: CGFloat = 12
    Theme.fill.setFill()
    // Middle parts extend past the clip so only the outer corners are rounded.
    var shape = rect
    if !style.panelStart {
      shape.origin.y -= radius
      shape.size.height += radius
    }
    if !style.panelEnd { shape.size.height += radius }
    NSGraphicsContext.saveGraphicsState()
    rect.clip()
    NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
  }
}

extension BlockStyle.Marker {
  var isSection: Bool { if case .section = self { true } else { false } }
}
