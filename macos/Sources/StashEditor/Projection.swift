import AppKit
import StashDocument

/// How one block looks. Drawing code reads this from the text it is laying out.
/// Text storage shares equal styles between lines, so this must never hold a position.
final class BlockStyle: NSObject {
  enum Kind: Hashable {
    case paragraph, heading(Int), code
    /// A block shown as a single character, such as a divider.
    case leaf(String)
  }
  enum Marker: Hashable {
    case bullet(Int), label(String), task(done: Bool, doing: Bool), quote, section(open: Bool)
  }
  var kind = Kind.paragraph
  var codeLanguage: String?
  var indent: CGFloat = 0
  var marker: Marker?
  var quoted = false
  var done = false
  /// Shaded background, from its left edge.
  var panel: CGFloat?
  var panelStart = true
  var panelEnd = true
  var alignment = NSTextAlignment.natural
  var spacingBefore: CGFloat = 0
  var spacingAfter: CGFloat = Theme.blockSpacing
  /// Set for text in a table cell.
  var cell: CellStyle?

  override func isEqual(_ object: Any?) -> Bool {
    guard let other = object as? BlockStyle else { return false }
    return self === other
      || (kind == other.kind && codeLanguage == other.codeLanguage && indent == other.indent && marker == other.marker
        && quoted == other.quoted && done == other.done && panel == other.panel
        && panelStart == other.panelStart && panelEnd == other.panelEnd && alignment == other.alignment
        && spacingBefore == other.spacingBefore && spacingAfter == other.spacingAfter
        && cell == other.cell)
  }
  override var hash: Int {
    var hash = Hasher()
    hash.combine(kind)
    hash.combine(marker)
    hash.combine(indent)
    return hash.finalize()
  }
}

enum CellStyle { case body, header }

extension NSAttributedString.Key {
  static let block = NSAttributedString.Key("StashBlock")
}

/// One line-level piece of a note or table cell and where it sits. Positions in the note count
/// from the start of that note or cell, so a cell's blocks stay valid while text above it changes.
struct Block {
  var node: Node
  let style: BlockStyle
  /// For text, the position of its first character. For other blocks, the block itself.
  var docStart: Int
  /// Where the item or section that owns the marker starts in the note.
  var markerPos: Int
  var textStart = 0
  /// The view of a table, which outlives changes to the table's content.
  var table: TableAttachment?

  var isText: Bool { node.isTextblock }
  /// Characters shown, not counting the line ending every block has.
  var length: Int { isText ? node.content.size : 1 }
  /// Size in the note, not counting the block's own boundaries for text.
  var docLength: Int { isText ? node.content.size : node.nodeSize }
}

/// Turns a note or one table cell into the flat text that TextKit edits, and maps positions between them.
struct Projection {
  private(set) var blocks: [Block] = []
  private(set) var tables: [Int] = []
  private(set) var container: Node
  let cell: CellStyle?
  /// Closed sections that are shown for now, by where they start.
  private let opened: Set<Int>
  private var titles: ReferenceTitle
  private var folds: HeadingFolds
  var taskAppearance: ((String) -> TaskAppearance?)?
  var textLength: Int { blocks.last.map { $0.textStart + $0.length + 1 } ?? 0 }

  private struct Context {
    var indent: CGFloat = 0
    var listDepth = 0
    var marker: BlockStyle.Marker?
    var markerPos = 0
    var quoted = false
    var done = false
    var panel: CGFloat?
    var tight = false
  }

  init(_ container: Node, cell: CellStyle? = nil, opened: Set<Int> = [], folds: HeadingFolds = HeadingFolds(), titles: @escaping ReferenceTitle = { _ in nil }) {
    (self.container, self.cell, self.opened, self.titles) = (container, cell, opened, titles)
    self.folds = folds
    var numbers = HeadingNumbers()
    var pos = 0, hiddenUntil = 0
    for child in container.content.children {
      var context = Context()
      if cell == nil, child.type.name == "heading", let value = numbers.next(child) {
        context.marker = .label("\(value).")
        context.markerPos = pos
        context.indent = child.attrs["level"]?.int == 1 ? 40 : Theme.listIndent
      }
      if pos >= hiddenUntil {
        add(child, pos, context)
        if let folded = folds.ranges[pos] { hiddenUntil = folded.upperBound }
      }
      pos += child.nodeSize
    }
    // The cell itself has padding.
    if cell != nil { blocks.last?.style.spacingAfter = 0 }
    var text = 0
    for index in blocks.indices {
      blocks[index].textStart = text
      text += blocks[index].length + 1
    }
  }

  /// A normal keystroke replaces one immutable paragraph, heading or table.
  /// Reuse the other blocks and their styles. If the structure, numbering or
  /// visibility might have changed, let the full projection handle it.
  mutating func updateOneBlock(_ next: Node, folds: HeadingFolds, titles: @escaping ReferenceTitle) -> (index: Int, old: Block)? {
    guard opened.isEmpty, cell == nil, container !== next,
      container.childCount == next.childCount, !blocks.isEmpty else { return nil }
    var a = container, b = next, position = 0
    // Lists and quotes can contain a changed paragraph too. Follow a single
    // changed branch only while every container keeps its type and attributes.
    while !a.isTextblock && !a.isTable {
      guard a.childCount == b.childCount else { return nil }
      var changed: Int?
      let before = a.content.children, after = b.content.children
      for index in before.indices {
        if before[index] !== after[index] {
          guard changed == nil else { return nil }
          changed = index
        } else if changed == nil { position += before[index].nodeSize }
      }
      guard let changed else { return nil }
      if a !== container { position += 1 }
      a = before[changed]
      b = after[changed]
      guard a.type.name == b.type.name, a.attrs == b.attrs else { return nil }
    }
    guard a.type.name == "paragraph" || a.type.name == "heading" || a.isTable else { return nil }
    let start = position + (a.isTable ? 0 : 1)
    let index = self.index(atDoc: start)
    let old = blocks[index]
    let delta = b.nodeSize - a.nodeSize
    guard old.docStart == start, old.node === a, !a.isTable || old.table != nil,
      sameVisibility(as: folds, at: position, delta: delta) else { return nil }
    container = next
    self.folds = folds
    self.titles = titles
    blocks[index].node = b
    if delta != 0 {
      // In TextKit a table is one attachment, regardless of its document size.
      for i in (index + 1)..<blocks.count {
        blocks[i].docStart += delta
        if blocks[i].markerPos > position { blocks[i].markerPos += delta }
        if !a.isTable { blocks[i].textStart += delta }
      }
    }
    return (index, old)
  }

  /// Editing a visible block moves later fold boundaries, including the end of the
  /// heading being edited. Any other change can hide or reveal whole blocks.
  private func sameVisibility(as next: HeadingFolds, at position: Int, delta: Int) -> Bool {
    guard folds.ranges.count == next.ranges.count else { return false }
    func moved(_ boundary: Int) -> Int { boundary > position ? boundary + delta : boundary }
    for (heading, range) in folds.ranges {
      guard next.ranges[moved(heading)] == moved(range.lowerBound)..<moved(range.upperBound) else { return false }
    }
    return true
  }

  /// Gives tables the views they had before, so typing in a cell never rebuilds its table.
  mutating func adoptTables(from old: [Block]) {
    guard !tables.isEmpty else { return }
    let previous = old.compactMap(\.table)
    let matches = matchNodes(previous.map(\.node), tables.map { blocks[$0].node })
    for (index, match) in zip(tables, matches) {
      blocks[index].table = match.map { previous[$0] } ?? TableAttachment(blocks[index].node)
    }
  }

  private mutating func add(_ node: Node, _ pos: Int, _ context: Context) {
    if node.isTextblock || node.isAtom || node.type.name == "table" {
      if node.isTable { tables.append(blocks.count) }
      blocks.append(Block(node: node, style: style(node, context), docStart: node.isTextblock ? pos + 1 : pos,
          markerPos: context.markerPos))
      return
    }
    var inner = context
    var number = node.listStart
    var childPos = pos + 1
    let first = blocks.count
    if node.type.name == "blockquote" {
      inner.quoted = true
      inner.indent += 32
      if inner.marker == nil {
        inner.marker = .quote
        inner.markerPos = pos
      }
    }
    let isSection = node.type.name == "collapsible"
    let isOpen = !isSection || node.attrs["collapsed"]?.bool != true || opened.contains(pos)
    if isSection {
      inner.panel = inner.panel ?? context.indent
      inner.indent += 18 + 24
      inner.marker = .section(open: isOpen)
      inner.markerPos = pos
    }
    for (index, child) in node.content.children.enumerated() {
      var item = inner
      if index > 0 { item.marker = nil }
      if let kind = child.listKind {
        item.indent += Theme.listIndent
        item.listDepth += 1
        item.markerPos = childPos
        item.tight = true
        switch kind {
        case .bullet: item.marker = .bullet(context.listDepth)
        case .number:
          item.marker = .label("\(number).")
          number += 1
        case .task:
          item.done = child.attrs["checked"]?.bool == true
          item.marker = .task(done: item.done, doing: child.attrs["doing"]?.bool == true)
        }
      }
      // A closed section shows only its title. Its content stays in the note.
      if !isOpen, index > 0 { break }
      add(child, childPos, item)
      childPos += child.nodeSize
    }
    if (isSection && context.panel == nil), blocks.count > first {
      for index in first..<blocks.count {
        blocks[index].style.panelStart = index == first
        blocks[index].style.panelEnd = index == blocks.count - 1
      }
    }
    if node.type.name == "blockquote", let last = blocks.last { last.style.spacingAfter = 20 }
    // Space after the outermost list or quote matches the space after a paragraph.
    if node.type.name == "mixedList", context.listDepth == 0, let last = blocks.last { last.style.spacingAfter = Theme.blockSpacing }
  }

  private func style(_ node: Node, _ context: Context) -> BlockStyle {
    let style = BlockStyle()
    style.indent = context.indent
    style.marker = context.marker
    style.quoted = context.quoted
    style.done = context.done
    style.panel = context.panel
    style.spacingAfter = context.tight ? 4 : Theme.blockSpacing
    style.cell = cell
    switch node.attrs["textAlign"]?.string {
    case "center": style.alignment = .center
    case "right": style.alignment = .right
    case "justify": style.alignment = .justified
    default: break
    }
    switch node.type.name {
    case "heading":
      let level = node.attrs["level"]?.int ?? 1
      style.kind = .heading(level)
      style.spacingBefore = blocks.isEmpty ? 0 : level == 1 ? 20 : 14
      style.spacingAfter = 6
    case "codeBlock":
      style.kind = .code
      style.codeLanguage = CodeHighlight.language(node)
      style.panel = context.panel ?? context.indent
      style.indent += 18
      style.spacingBefore = 4
    default:
      if !node.isTextblock { style.kind = .leaf(node.type.name) }
      if style.marker == .quote { style.spacingBefore = 10 }
    }
    return style
  }

  // MARK: Positions

  /// Index of the block that holds a text location, including its line ending.
  func index(atText location: Int) -> Int {
    var low = 0, high = blocks.count - 1
    while low < high {
      let middle = (low + high + 1) / 2
      if blocks[middle].textStart <= location { low = middle } else { high = middle - 1 }
    }
    return low
  }
  func index(atDoc pos: Int) -> Int {
    var low = 0, high = blocks.count - 1
    while low < high {
      let middle = (low + high + 1) / 2
      if blocks[middle].docStart <= pos { low = middle } else { high = middle - 1 }
    }
    return low
  }
  func docPosition(_ location: Int) -> Int {
    let block = blocks[index(atText: location)]
    if !block.isText { return location > block.textStart ? block.docStart + block.docLength : block.docStart }
    return block.docStart + min(max(location - block.textStart, 0), block.length)
  }
  func textLocation(_ pos: Int) -> Int {
    let block = blocks[index(atDoc: pos)]
    return block.textStart + min(max(pos - block.docStart, 0), block.length)
  }
  /// `base` is where the container's content starts in the note.
  func textRange(_ selection: Selection, base: Int = 0) -> NSRange {
    if selection.kind == .all { return NSRange(location: 0, length: max(0, textLength - 1)) }
    let range = selection.wholeTables
    let from = textLocation(range.lowerBound - base), to = textLocation(range.upperBound - base)
    return NSRange(location: from, length: max(0, to - from))
  }

  // MARK: Text

  func attributedString(_ range: Range<Int>) -> NSMutableAttributedString {
    let result = NSMutableAttributedString()
    // Identical paragraphs can share immutable rendering attributes. Scope them to
    // this render so changing the font or appearance always picks up the new look.
    var bases: [BlockStyle: [NSAttributedString.Key: Any]] = [:]
    result.beginEditing()
    for index in range {
      let block = blocks[index]
      if block.length == 0 {
        result.append(render(block))
      } else {
        let base: [NSAttributedString.Key: Any]
        if let existing = bases[block.style] {
          base = existing
        } else {
          base = Self.attributes(block.style, marks: [])
          bases[block.style] = base
        }
        result.append(render(block, base: base))
      }
    }
    result.endEditing()
    return result
  }

  func render(_ block: Block) -> NSAttributedString {
    render(block, base: Self.attributes(block.style, marks: [], isEmpty: block.length == 0))
  }

  private func render(_ block: Block, base: [NSAttributedString.Key: Any]) -> NSAttributedString {
    if block.isText, block.style.kind != .code {
      if block.length == 0 { return NSAttributedString(string: "\n", attributes: base) }
      if block.node.childCount == 1, let child = block.node.content.children.first,
        let text = child.text, child.marks.isEmpty {
        return NSAttributedString(string: text + "\n", attributes: base)
      }
    }
    guard block.isText else {
      let result = NSMutableAttributedString(string: "\u{FFFC}\n", attributes: base)
      let attachment: NSTextAttachment
      if block.node.isTable { attachment = block.table ?? TableAttachment(block.node) }
      else if block.node.type.name == "drawing" { attachment = ImageAttachment(block.node) }
      else { attachment = LeafAttachment(block.node) }
      result.addAttribute(
        .attachment, value: attachment, range: NSRange(location: 0, length: 1))
      return result
    }
    let result = NSMutableAttributedString()
    for child in block.node.content.children {
      let attributes = child.marks.isEmpty ? base : Self.attributes(block.style, marks: child.marks)
      if let text = child.text {
        result.append(NSAttributedString(string: text, attributes: attributes))
      } else if child.type.name == "hardBreak" {
        result.append(NSAttributedString(string: "\u{2028}", attributes: attributes))
      } else {
        let attachment = NSMutableAttributedString(string: "\u{FFFC}", attributes: attributes)
        let item =
          child.type.name == "image" ? ImageAttachment(child) : InlineAttachment(child, title: child.label(titles), attributes, task: child.attrs["taskId"]?.string.flatMap { taskAppearance?($0) })
        attachment.addAttribute(
          .attachment, value: item,
          range: NSRange(location: 0, length: 1))
        result.append(attachment)
      }
    }
    if let language = block.style.codeLanguage {
      CodeHighlight.apply(to: result, language: language)
    }
    result.append(NSAttributedString(string: "\n", attributes: base))
    // Code is one block here but several paragraphs to TextKit, so its lines must not spread apart.
    if block.style.kind == .code, block.node.textContent.contains("\n") {
      let text = result.string as NSString
      var start = 0
      while start < text.length {
        let line = text.paragraphRange(for: NSRange(location: start, length: 0))
        let style = Self.lineStyle(block.style, first: start == 0, last: NSMaxRange(line) == text.length)
        let paragraph = Self.paragraphStyle(style, isEmpty: line.length == 1)
        result.addAttributes([.block: style, .paragraphStyle: paragraph], range: line)
        start = NSMaxRange(line)
      }
    }
    return result
  }
  private static func lineStyle(_ style: BlockStyle, first: Bool, last: Bool) -> BlockStyle {
    let line = BlockStyle()
    line.kind = style.kind
    line.codeLanguage = first ? style.codeLanguage : nil
    line.indent = style.indent
    line.panel = style.panel
    line.marker = first ? style.marker : nil
    line.panelStart = first && style.panelStart
    line.panelEnd = last && style.panelEnd
    line.spacingBefore = first ? style.spacingBefore : 0
    line.spacingAfter = last ? style.spacingAfter : 0
    line.cell = style.cell
    return line
  }

  static func fontSize(_ style: BlockStyle) -> CGFloat {
    let size = style.cell == nil ? Theme.size : Theme.cellSize
    return switch style.kind {
    case .heading(1): size * 1.6
    case .heading(2): size * 1.36
    case .heading(3): size * 1.1
    case .code: 14
    default: style.quoted ? size * 1.16 : size
    }
  }

  static func attributes(_ style: BlockStyle, marks: [Mark], isEmpty: Bool = false) -> [NSAttributedString.Key: Any] {
    var size = fontSize(style)
    var weight: NSFont.Weight = style.quoted || style.cell == .header ? .semibold : .regular
    if case .heading = style.kind { weight = .bold }
    var italic = false, code = style.kind == .code
    var result: [NSAttributedString.Key: Any] = [
      .foregroundColor: style.done ? Theme.secondary : Theme.ink, .block: style,
      .paragraphStyle: paragraphStyle(style, isEmpty: isEmpty),
    ]
    for mark in marks {
      switch mark.type.name {
      case "bold": weight = .bold
      case "italic": italic = true
      case "underline": result[.underlineStyle] = NSUnderlineStyle.single.rawValue
      case "strike": result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
      case "code":
        code = true
        size *= 0.9
        result[.backgroundColor] = Theme.fill
      case "highlight": result[.backgroundColor] = color(mark.attrs["color"]) ?? Theme.highlight
      case "subscript", "superscript":
        size *= 0.75
        result[.baselineOffset] = size * (mark.type.name == "subscript" ? -0.2 : 0.45)
      case "bodyTag":
        let tag = mark.attrs["tag"]?.string ?? ""
        result[.foregroundColor] = Theme.tag(tag)
        result[.backgroundColor] = Theme.tagFill(tag)
      case "link":
        result[.foregroundColor] = Theme.accent
        result[.underlineStyle] = NSUnderlineStyle.single.rawValue
        result[.underlineColor] = Theme.accent.withAlphaComponent(0.4)
      case "textStyle":
        if let color = color(mark.attrs["color"]) { result[.foregroundColor] = color }
        if let color = color(mark.attrs["backgroundColor"]) { result[.backgroundColor] = color }
      default: break
      }
    }
    if style.done { result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
    result[.font] = Theme.font(size: size, weight: weight, italic: italic, code: code)
    return result
  }

  private static func paragraphStyle(_ style: BlockStyle, isEmpty: Bool) -> NSParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    paragraph.firstLineHeadIndent = style.indent
    paragraph.headIndent = style.indent
    if style.panel != nil { paragraph.tailIndent = -18 }
    paragraph.alignment = style.alignment
    paragraph.paragraphSpacingBefore = style.spacingBefore + (style.panel != nil && style.panelStart ? 12 : 0)
    if style.kind == .code && style.panelStart { paragraph.paragraphSpacingBefore = 0 } // BlockFragment reserves the header.
    paragraph.paragraphSpacing = style.spacingAfter + (style.panel != nil && style.panelEnd ? 16 : 0)
    let size = fontSize(style)
    let height: CGFloat =
      switch style.kind {
      case .heading: 1.3
      case .code: 1.6
      default: style.quoted || style.cell != nil ? 1.5 : Theme.lineHeight
      }
    // On a line containing only a newline, TextKit includes line spacing in the caret.
    // Keep that space above the line so the first character doesn't move or shrink the caret.
    let spacing = max(0, size * height - size * 1.2)
    if isEmpty {
      paragraph.paragraphSpacingBefore += spacing
    } else {
      paragraph.lineSpacing = spacing
    }
    paragraph.tabStops = []
    paragraph.defaultTabInterval = size * 2
    return paragraph
  }

  /// Reads `#rrggbb` and `#rrggbbaa`.
  static func color(_ value: JSONValue?) -> NSColor? {
    guard let text = value?.string, text.hasPrefix("#"), text.count == 7 || text.count == 9,
      let hex = UInt32(text.dropFirst(), radix: 16)
    else { return nil }
    return text.count == 7 ? NSColor(hex: hex) : NSColor(hex: hex >> 8).withAlphaComponent(CGFloat(hex & 0xff) / 255)
  }
}

/// Pairs changed nodes with the ones they replaced. Untouched nodes pair by identity. The rest pair
/// in order when nothing was added or removed, and count as new otherwise.
func matchNodes(_ old: [Node], _ new: [Node]) -> [Int?] {
  var unused: [ObjectIdentifier: [Int]] = [:]
  for (index, node) in old.enumerated().reversed() { unused[ObjectIdentifier(node), default: []].append(index) }
  var result = new.map { unused[ObjectIdentifier($0)]?.popLast() }
  let left = Set(old.indices).subtracting(result.compactMap { $0 }).sorted()
  let open = result.indices.filter { result[$0] == nil }
  if left.count == open.count { for (index, match) in zip(open, left) { result[index] = match } }
  return result
}
