import Foundation
import Testing

@testable import StashDocument

/// Replays edits recorded from the TipTap editor and compares every result.
///
/// Set `STASH_FIXTURE` to replay a larger recording made with `fixtures/editor/edits.fixtures.ts`.
struct ReplayTests {
  @Test func matchesTheCurrentEditor() throws {
    try replay("edits.json", "STASH_FIXTURE")
  }
  @Test func matchesTypedShortcuts() throws { try replay("typing.json", "STASH_TYPING_FIXTURE") }
  @Test func matchesTagsAndLinks() throws { try replay("words.json", "STASH_WORDS_FIXTURE") }
  @Test func matchesTableEdits() throws { try replay("tables.json", "STASH_TABLES_FIXTURE") }

  private func replay(_ file: String, _ override: String) throws {
    let committed = URL(filePath: #filePath).appending(path: "../../../../fixtures/editor/\(file)")
    let url = ProcessInfo.processInfo.environment[override].map { URL(filePath: $0) } ?? committed
    let cases = try JSONValue(data: Data(contentsOf: url.standardizedFileURL)).array ?? []
    #expect(!cases.isEmpty)

    var steps = 0
    var failures: [String: (count: Int, example: String)] = [:]
    for (index, item) in cases.enumerated() {
      var operation = "open"
      do {
        let editor = try NoteEditor(Node(json: item["doc"]!))
        for step in item["steps"]!.array! {
          if let selection = step["select"] {
            editor.select(Self.selection(selection, editor.state.doc))
            continue
          }
          operation = step["op"]!.string!
          let before = editor.state
          editor.closeUndoGroup()
          if operation == "paste" {
            let slice = try Slice(json: step["slice"]!)
            try editor.perform { try $0.paste(slice) }
          } else {
            try Self.run(operation, editor)
          }
          steps += 1
          let expected = try step["doc"].map { try Node(json: $0) } ?? before.doc
          let sameDoc = editor.state.doc == expected
          if !sameDoc || Self.describe(editor.state.selection) != Self.describe(step["selection"]!) {
            throw Mismatch(
              what: sameDoc ? "selection" : "document",
              detail: """
                before   \(Self.outline(before.doc)) \(Self.describe(before.selection))
                expected \(Self.outline(expected)) \(Self.describe(step["selection"]!))
                actual   \(Self.outline(editor.state.doc)) \(Self.describe(editor.state.selection))
                """)
          }
          try editor.state.doc.check()
        }
      } catch {
        let mismatch = error as? Mismatch
        let key = "\(operation): \(mismatch?.what ?? "\(error)")"
        let example = "case \(index)\n\(mismatch?.detail ?? "")"
        let previous = failures[key]
        // Keep the shortest example. It is the easiest to read.
        let shorter = previous.map { $0.example.count < example.count ? $0.example : example } ?? example
        failures[key] = ((previous?.count ?? 0) + 1, shorter)
      }
    }
    let report = failures.sorted { $0.value.count > $1.value.count }
      .map { "\($0.value.count)× \($0.key)\n\($0.value.example)" }.joined(separator: "\n\n")
    print("Replayed \(file): \(steps) edits in \(cases.count) notes")
    #expect(failures.isEmpty, "\(report)")
  }

  private struct Mismatch: Error {
    let what: String
    let detail: String
  }

  private static func run(_ operation: String, _ editor: NoteEditor) throws {
    if operation.hasPrefix("key:") {
      let selection = editor.state.selection
      try editor.type(String(operation.dropFirst(4)), replacing: selection.from, selection.to)
      return
    }
    if operation.hasPrefix("tag:") {
      guard let query = editor.state.tagQuery else { throw Mismatch(what: "no tag to choose", detail: outline(editor.state.doc)) }
      try editor.perform { try $0.chooseTag(String(operation.dropFirst(4)), for: query) }
      return
    }
    switch operation {
    case "enter": try editor.press(.enter)
    case "backspace": if try !editor.press(.backspace) { try editor.perform { try $0.deleteCharacter(-1) } }
    case "undo": try editor.undo()
    case "redo": try editor.redo()
    default:
      try editor.perform { edit in
        switch operation {
        case "delete": return try edit.press(.delete) || edit.deleteCharacter(1)
        case "type":
          try edit.insertText("zed")
          return true
        case "bullet", "number", "task": return try edit.toggleListKind(ListKind(rawValue: operation)!)
        case "heading1": return try edit.toggleHeading(1)
        case "heading2": return try edit.toggleHeading(2)
        case "paragraph": return try edit.setBlock("paragraph")
        case "quote": return try edit.toggleQuote()
        case "rowBefore": return try edit.addRow(after: false)
        case "rowAfter": return try edit.addRow(after: true)
        case "columnBefore": return try edit.addColumn(after: false)
        case "columnAfter": return try edit.addColumn(after: true)
        case "deleteRow": return try edit.deleteRow()
        case "deleteColumn": return try edit.deleteColumn()
        case "deleteTable": return try edit.deleteTable()
        case "mergeCells": return try edit.mergeCells()
        case "splitCell": return try edit.splitCell()
        case "headerRow": return try edit.toggleHeader(.row)
        case "headerColumn": return try edit.toggleHeader(.column)
        case "headerCell": return try edit.toggleHeader(.cell)
        case "cellColor": return try edit.setCellColor("#ddeeff")
        case "insertTable": return try edit.insertTable(rows: 2, columns: 3, headerRow: true)
        case "bold", "italic", "code": return try edit.toggleMark(operation)
        default: return try edit.press(EditorKey(rawValue: operation)!)
        }
      }
    }
  }

  private static func selection(_ json: JSONValue, _ doc: Node) -> Selection {
    if json["all"] != nil { return .all(doc) }
    if let anchor = json["anchorCell"]?.int { return .cells(doc, anchor, json["headCell"]!.int!) }
    if let pos = json["node"]?.int { return .node(doc, pos) }
    return .text(doc, json["anchor"]!.int!, json["head"]!.int!)
  }
  private static func describe(_ json: JSONValue) -> String {
    if json["all"] != nil { return "all" }
    if let anchor = json["anchorCell"]?.int { return "cells \(anchor)-\(json["headCell"]!.int!)" }
    if let pos = json["node"]?.int { return "node \(pos)" }
    return "\(json["anchor"]!.int!)-\(json["head"]!.int!)"
  }
  private static func describe(_ selection: Selection) -> String {
    switch selection.kind {
    case .all: "all"
    case .cells: "cells \(selection.anchorCell!)-\(selection.headCell!)"
    case .node: "node \(selection.anchor)"
    case .text: "\(selection.anchor)-\(selection.head)"
    }
  }
  private static func outline(_ node: Node) -> String {
    let marks = node.marks.map(\.type.name).joined(separator: ",")
    if let text = node.text { return "\"\(text)\"" + (marks.isEmpty ? "" : "{\(marks)}") }
    let attrs = node.attrs.filter { $0.value != .null && $0.value != .bool(false) && $0.value != .int(1) }
      .sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.any)" }.joined(separator: " ")
    let names = ["paragraph": "p", "mixedList": "list", "mixedListItem": "li", "heading": "h", "blockquote": "quote", "tableRow": "tr", "tableCell": "td", "tableHeader": "th"]
    return "\(names[node.type.name] ?? node.type.name)\(attrs.isEmpty ? "" : "[\(attrs)]")"
      + "(\(node.content.children.map(outline).joined(separator: " ")))"
  }
}
