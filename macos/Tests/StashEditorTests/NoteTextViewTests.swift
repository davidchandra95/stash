import AppKit
import Foundation
import Testing

@testable import StashDocument
@testable import StashEditor

/// Repeatable random numbers, so a failure can be replayed.
struct SeededRandom: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

@MainActor
struct NoteTextViewTests {
  private static func notes(_ file: String) throws -> [Node] {
    let url = URL(filePath: #filePath).appending(path: "../../../../fixtures/editor/\(file)").standardizedFileURL
    return try (JSONValue(data: Data(contentsOf: url)).array ?? []).map { try Node(json: $0["doc"]!) }
  }

  /// The view must always show exactly what the note contains.
  private func verify(_ view: NoteTextView, _ context: String) throws {
    let doc = view.editor.state.doc, selection = view.editor.state.selection
    try doc.check()
    try verify(view, showing: doc, nil, context)
    let active = view.active
    #expect(active === view.home(of: selection))
    let range =
      selection.kind == .cells ? NSRange(location: 0, length: 0) : active.projection.textRange(selection, base: active.base)
    #expect(active.selectedRange() == range, "Selection differs after \(context)")
  }
  private func verify(_ view: BlockTextView, showing node: Node, _ cell: CellStyle?, _ context: String) throws {
    let expected = Projection(node, cell: cell)
    try #require(expected.blocks.count == view.projection.blocks.count)
    #expect(view.projection.tables == expected.blocks.indices.filter { expected.blocks[$0].node.isTable })
    for (a, b) in zip(expected.blocks, view.projection.blocks) {
      try #require(a.node === b.node && a.docStart == b.docStart && a.textStart == b.textStart && a.markerPos == b.markerPos,
        "Block positions differ after \(context)")
    }
    let text = expected.attributedString(expected.blocks.indices)
    try #require(view.string == text.string, "Text differs after \(context)")
    let storage = view.textStorage!
    var same = true
    text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
      // Fonts are left out because AppKit substitutes its own for emoji and other scripts.
      for key in [.block, .attachment, .foregroundColor, .underlineStyle, .strikethroughStyle] as [NSAttributedString.Key] {
        for location in [range.location, NSMaxRange(range) - 1] {
          let actual = storage.attribute(key, at: location, effectiveRange: nil) as? NSObject
          if let table = attributes[key] as? TableAttachment {
            if (actual as? TableAttachment)?.node !== table.node { same = false }
          } else if actual != attributes[key] as? NSObject {
            same = false
          }
        }
      }
    }
    try #require(same, "Formatting differs after \(context)")
    #expect(!view.hasMarkedText())
    if view !== view.root.active { #expect(view.selectedRange().length == 0, "Two selections after \(context)") }
    for block in view.projection.blocks {
      guard let table = block.table else { continue }
      try #require(table.owner === view && table.node === block.node)
      #expect(TableMap(block.node).problems.isEmpty, "Uneven table after \(context)")
      let start = view.base + block.docStart + 1
      try #require(table.view.position == start - 1)
      var count = 0
      for row in 0..<block.node.childCount {
        for cell in block.node.child(row).content.children {
          let cells = table.view.cellViews
          try #require(count < cells.count, "Missing cell after \(context)")
          try #require(view.editor.state.doc.nodeAt(cells[count].base - 1) === cell, "Misplaced cell after \(context)")
          try verify(cells[count], showing: cell, cell.isHeaderCell ? .header : .body, context)
          count += 1
        }
      }
      #expect(table.view.cellViews.count == count)
    }
  }
  /// A text view to act on: the one with the focus, or now and then any other.
  private func pick(_ view: NoteTextView, _ random: inout SeededRandom) -> BlockTextView {
    var all: [BlockTextView] = []
    func add(_ view: BlockTextView) {
      all.append(view)
      for table in view.projection.blocks.compactMap(\.table) { table.view.cellViews.forEach(add) }
    }
    add(view)
    return all.randomElement(using: &random)!
  }

  @Test(arguments: ["edits.json", "tables.json"])
  func staysInStepWithTheNote(_ file: String) throws {
    var random = SeededRandom(state: UInt64(ProcessInfo.processInfo.environment["STASH_SEED"] ?? "") ?? 42)
    var edits = 0
    let arrows = [
      #selector(NSResponder.moveLeft(_:)), #selector(NSResponder.moveRight(_:)), #selector(NSResponder.moveUp(_:)),
      #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveLeftAndModifySelection(_:)),
      #selector(NSResponder.moveRightAndModifySelection(_:)), #selector(NSResponder.moveUpAndModifySelection(_:)),
      #selector(NSResponder.moveDownAndModifySelection(_:)),
    ]
    for (index, note) in try Self.notes(file).enumerated() {
      let root = NoteTextView(try NoteEditor(note))
      var errors: [String] = []
      root.onError = { errors.append($0) }
      try verify(root, "opening note \(index)")
      for step in 0..<25 {
        if Bool.random(using: &random) {
          let view = pick(root, &random)
          let length = (view.string as NSString).length
          let location = Int.random(in: 0...length, using: &random)
          let end = Int.random(in: 0..<4, using: &random) == 0 ? Int.random(in: location...length, using: &random) : location
          let range = (view.string as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: location, length: end - location))
          view.setSelectedRange(end == location ? NSRange(location: range.location, length: 0) : range)
          try verify(root, "selecting in note \(index), step \(step)")
        }
        let view = root.active
        let before = view.editor.state.doc
        let none = NSRange(location: NSNotFound, length: 0)
        let action = Int.random(in: 0..<30, using: &random)
        switch action {
        case 0, 1: view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        case 2, 3: view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        case 4: view.doCommand(by: #selector(NSResponder.deleteForward(_:)))
        case 5: view.doCommand(by: #selector(NSResponder.insertTab(_:)))
        case 6: view.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        case 7: view.doCommand(by: #selector(NSResponder.insertLineBreak(_:)))
        case 8: view.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
        case 9: view.doCommand(by: #selector(NSResponder.deleteWordForward(_:)))
        case 10: view.doCommand(by: #selector(NSResponder.deleteToEndOfParagraph(_:)))
        case 11, 12: view.insertText("né🙂", replacementRange: none)
        case 13:
          // Compose a word, change it, then accept it.
          view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
          view.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: none)
          view.insertText("日本", replacementRange: none)
        case 14:
          view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
          view.unmarkText()
        case 15:
          view.setMarkedText("abc", selectedRange: NSRange(location: 3, length: 0), replacementRange: none)
          view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: none)
        case 16: view.undo(nil)
        case 17: view.redo(nil)
        case 19, 20, 21:
          let typed = ["- ", "1. ", "[x] ", "# ", "> ", "``` ", "---", " **bold**", " ~~old~~", "\"hi\"", "1/2 "]
          for character in typed.randomElement(using: &random)! {
            view.insertText(String(character), replacementRange: none)
          }
        case 18: view.perform { try $0.toggleListKind(ListKind.allCases.randomElement(using: &random)!) }
        case 22, 23: view.doCommand(by: arrows.randomElement(using: &random)!)
        case 24, 25: view.perform(TableCommand.allCases.randomElement(using: &random)!.run)
        case 26: view.perform { try $0.insertTable(rows: 2, columns: 2, headerRow: true) }
        case 27: view.perform { try $0.pasteRows([["a", "b"], ["c"], ["", "d", "e"]]) }
        case 28:
          let slice = view.editor.state.doc.copySlice(view.editor.state.selection)
          view.perform { try $0.press(.enter) }
          view.perform { try $0.paste(slice) }
        default: view.perform { try $0.insertPlainText("one\ntwo\n\nthree") }
        }
        edits += 1
        try verify(root, "action \(action) in note \(index), step \(step), from \(before.json)")
        #expect(errors.isEmpty, "Action \(action) in note \(index), step \(step) failed: \(errors) \(before.json) \(view.selectedRange())")
        errors = []
      }
      // Undoing everything returns to the note as it was opened.
      while root.editor.canUndo { root.undo(nil) }
      try verify(root, "undoing everything in note \(index)")
      #expect(root.editor.state.doc == (try NoteEditor(note)).state.doc)
    }
    print("Checked \(edits) native edits")
  }
}
