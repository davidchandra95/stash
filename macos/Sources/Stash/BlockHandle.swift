import AppKit
import StashDocument
import StashEditor
import SwiftUI

extension OpenNote {
  func hoverBlock(_ point: CGPoint?) {
    if handle?.busy == true { return }
    guard let point, picker == nil, selectionBar == nil, let target = view.writingBlock(at: point) else {
      view.hoverHeading(at: nil)
      handle?.removeFromSuperview()
      handle = nil
      return
    }
    if handle?.block.position != target.block.position || handle?.block.node !== target.block.node {
      handle?.removeFromSuperview()
      handle = BlockHandle(self, target.block)
      if let handle { view.addSubview(handle) }
    }
    let foldable = handle?.foldable == true
    if let copy = handle?.copyButton, let top = target.codeTop {
      copy.frame = NSRect(x: target.frame.maxX - 71, y: top + 6, width: 60, height: 21).integral
      if copy.superview == nil { view.addSubview(copy) }
    }
    view.hoverHeading(at: foldable ? target.block.position : nil)
    let right = target.frame.minX - (foldable ? 22 : 5)
    let width: CGFloat = right >= 49 ? 44 : min(right, 30)
    handle?.frame = NSRect(x: right - width, y: target.frame.minY - 2, width: width, height: 24).integral
  }
}

/// Keep the original block while the pointer travels to the menu or the drop gap.
final class BlockHandle: NSButton, NSPopoverDelegate {
  weak var note: OpenNote?
  let block: WritingBlock
  let foldable: Bool
  private(set) var copyButton: NSButton?
  private var popup: NSPopover?
  private final class CopyButton: NSButton {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
  }

  private var dragging = false
  var busy: Bool { dragging || popup?.isShown == true }

  init(_ note: OpenNote, _ block: WritingBlock) {
    self.note = note
    self.block = block
    foldable = block.node.type.name == "heading" && HeadingFolds.section(in: note.doc, at: block.position) != nil
    super.init(frame: .zero)
    title = ""
    isBordered = false
    toolTip = "Click for block actions or drag to move"
    setAccessibilityLabel("Block actions")
    target = self
    action = #selector(showActions)
    if block.node.type.name == "codeBlock" {
      let copy = CopyButton(title: "Copy", target: self, action: #selector(copyCode))
      copy.isBordered = false
      copy.font = .interface(size: 12, weight: .medium)
      copy.contentTintColor = Theme.secondary
      copy.setAccessibilityLabel("Copy code")
      copyButton = copy
    }
  }
  required init?(coder: NSCoder) { nil }
  override func removeFromSuperview() {
    copyButton?.removeFromSuperview()
    super.removeFromSuperview()
  }
  @objc private func copyCode() {
    Self.copySource(block)
    copyButton?.title = "Copied"
  }
  private static func copySource(_ block: WritingBlock) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(block.node.textContent, forType: .string)
  }

  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

  private var icon: String {
    switch block.node.type.name {
    case "heading": "heading-2"
    case "mixedListItem": block.node.listKind == .task ? "list-checks" : block.node.listKind == .number ? "list-ordered" : "list"
    case "blockquote": "quote"
    case "codeBlock": "code"
    case "table": "table"
    case "horizontalRule": "minus"
    case "collapsible": "chevrons-down-up"
    default: "pilcrow"
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.labelColor.withAlphaComponent(0.06).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    for (index, name) in (bounds.width > 35 ? [icon, "grip-vertical"] : ["grip-vertical"]).enumerated() {
      let x = bounds.width > 35 ? CGFloat(5 + 18 * index) : bounds.midX - 8
      let rect = NSRect(x: x, y: 4, width: 16, height: 16)
      guard let image = Icons.image(name, size: 16) else { continue }
      let cell = NSImageCell(imageCell: image)
      cell.backgroundStyle = .normal
      cell.draw(withFrame: rect, in: self)
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard let note, let window else { return }
    let view = note.view, start = event.locationInWindow
    let line = NSView()
    line.wantsLayer = true
    line.layer?.backgroundColor = Theme.accent.cgColor
    var drop: Int?
    defer {
      if dragging { NSCursor.pop() }
      dragging = false
      line.removeFromSuperview()
    }
    while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      let point = next.locationInWindow
      if next.type == .leftMouseUp {
        if !dragging { showActions() }
        else if let drop { note.runWriting { try $0.moveBlock(self.block, to: drop) } }
        return
      }
      guard dragging || hypot(point.x - start.x, point.y - start.y) > 6 else { continue }
      if !dragging { NSCursor.closedHand.push() }
      dragging = true
      view.autoscroll(with: next)
      let location = view.convert(point, from: nil)
      guard let target = view.writingBlock(at: location) else { drop = nil; line.removeFromSuperview(); continue }
      let above = location.y < target.frame.midY
      var boundary = above ? target.block.position : target.block.end
      if target.block.isItem && !block.isItem {
        let parent = note.doc.resolve(target.block.position)
        boundary = above ? parent.before(1) : parent.after(1)
      }
      if (block.position...block.end).contains(boundary) { drop = nil; line.removeFromSuperview(); continue }
      drop = boundary
      line.frame = NSRect(x: target.frame.minX, y: (above ? target.frame.minY : target.frame.maxY) + (above ? -4 : 4),
        width: target.frame.width, height: 2)
      if line.superview == nil { view.addSubview(line) }
    }
  }

  @objc private func showActions() {
    guard let note, note.doc.nodeAt(block.position) === block.node else { return }
    let popover = NSPopover()
    popover.behavior = .transient
    popover.delegate = self
    popover.contentViewController = NSHostingController(rootView: DropdownList(items: actions(note), width: 224) { [weak popover] in popover?.close() })
    popup = popover
    popover.show(relativeTo: bounds, of: self, preferredEdge: .maxX)
  }
  func popoverDidClose(_ notification: Notification) { popup = nil }

  func actions(_ note: OpenNote) -> [MenuChoice] {
    let place = note.doc.resolve(block.position)
    let block = self.block
    func change(_ name: String, _ icon: String, _ action: WritingBlock.Action, enabled: Bool = true) -> MenuChoice {
      MenuChoice(name, icon, enabled: enabled, destructive: action == .delete) { [weak note] in
        note?.runWriting { try $0.changeBlock(block, action) }
      }
    }
    func clipboard(_ cut: Bool) -> MenuChoice {
      MenuChoice(cut ? "Cut" : "Copy", cut ? "file-text" : "copy") { [weak note] in
        guard let note, note.doc.nodeAt(block.position) === block.node else { return }
        let editor = note.view.editor, previous = editor.state.selection
        editor.select(.node(note.doc, block.position))
        note.view.copy(nil)
        editor.select(previous)
        if cut { note.runWriting { try $0.changeBlock(block, .delete) } }
      }
    }
    var items: [MenuChoice] = []
    if foldable {
      let folded = note.view.folds.ranges[block.position] != nil
      items.append(MenuChoice(folded ? "Expand heading" : "Fold heading", folded ? "chevron-right" : "chevron-down") { [weak note] in
        guard let note, note.doc.nodeAt(block.position) === block.node else { return }
        note.view.toggleHeading(at: block.position)
      })
    }
    if block.node.type.name == "codeBlock" {
      let current = block.node.attrs["language"]?.string ?? "plaintext"
      items.append(.group("Language", "code") { [weak note] in
        CodeHighlight.languages.map { language in
          MenuChoice(language == "plaintext" ? "Plain text" : language, "code", selected: language == current) { [weak note] in
            guard let note, note.doc.nodeAt(block.position) === block.node else { return }
            note.runWriting { try $0.setAttributes(at: block.position, ["language": .string(language)]) }
          }
        }
      })
      items.append(MenuChoice("Copy code", "copy") { Self.copySource(block) })
    }
    if let selection = block.textSelection(in: note.doc), block.node.type.name != "table" {
      func apply(_ source: MenuChoice) -> MenuChoice {
        MenuChoice(source.title, source.icon, tint: source.tint) { [weak note] in
          guard let note, note.doc.nodeAt(block.position) === block.node else { return }
          let editor = note.view.editor
          editor.select(selection)
          source.action()
          editor.placeCursor(near: editor.state.selection.to)
        }
      }
      let menu = WritingMenu(note: note)
      items += [
        .group("Turn into", "type") {
          let section = menu.command("Collapsible section", "chevrons-down-up") { try $0.insertSection(wrapping: true) }
          return (menu.headings + menu.lists.prefix(3) + menu.blocks.prefix(2) + [section]).map(apply)
        },
        .group("Align and indent", "text-align-start") { (menu.alignment + menu.lists[3...4]).map(apply) },
        .group("Text color", "baseline") { menu.colors(highlight: false).map(apply) },
        .group("Highlight", "highlighter") { menu.colors(highlight: true).map(apply) },
        .divider,
      ]
    }
    items += [
      change("Move up", "arrow-up", .up, enabled: place.index() > 0),
      change("Move down", "arrow-down", .down, enabled: place.index() + 1 < place.parent.childCount),
      change("Insert below", "plus", .below), change("Duplicate", "copy", .duplicate),
      .divider, clipboard(true), clipboard(false), change("Delete", "trash", .delete),
    ]
    return items
  }
}
