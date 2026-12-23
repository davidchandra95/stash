import Testing

@testable import StashDocument

/// Delete at the end of a list in a table cell must never reach another cell.
struct DeleteTests {
  private func node(_ json: String) throws -> Node { try Node(json: JSONValue(data: .init(json.utf8))) }
  private let list = #"{"type":"mixedList","attrs":{"start":1},"content":[{"type":"mixedListItem","attrs":{"kind":"bullet"},"content":[{"type":"paragraph","content":[{"type":"text","text":"Item"}]}]}]}"#
  private func paragraph(_ text: String) -> String {
    #"{"type":"paragraph","content":[{"type":"text","text":"\#(text)"}]}"#
  }
  private func cell(_ content: String) -> String { #"{"type":"tableCell","content":[\#(content)]}"# }
  private func table(_ rows: [[String]]) -> String {
    let rows = rows.map { #"{"type":"tableRow","content":[\#($0.map(cell).joined(separator: ","))]}"# }
    return #"{"type":"table","content":[\#(rows.joined(separator: ","))]}"#
  }
  /// Presses Delete right after "Item".
  private func delete(_ content: String...) throws -> (before: Node, after: Node) {
    let editor = try NoteEditor(node(#"{"type":"doc","content":[\#(content.joined(separator: ","))]}"#))
    var end: Int?
    editor.state.doc.descendants { node, pos, _, _ in
      if node.isText, node.text == "Item" { end = pos + 4 }
      return true
    }
    editor.select(.text(editor.state.doc, try #require(end)))
    let before = editor.state.doc
    try editor.perform { try $0.press(.delete) }
    try editor.state.doc.check()
    return (before, editor.state.doc)
  }

  @Test func keepsTheNextCell() throws {
    for content in [
      [table([[list, paragraph("Next")]])],
      [table([[list, list]])],
      [table([[list], [paragraph("Next")]])],
      [table([[list]]), table([[paragraph("Next")]])],
      [table([[list]]), paragraph("After")],
    ] {
      let editor = try content.count == 1 ? delete(content[0]) : delete(content[0], content[1])
      #expect(editor.after == editor.before)
    }
  }
  @Test func joinsAParagraphInTheSameCell() throws {
    for rows in [[[list + "," + paragraph("Tail"), paragraph("Next")]], [[list + "," + paragraph("Tail")], [paragraph("Next")]]] {
      let (before, after) = try delete(table(rows))
      let old = before.child(0), new = after.child(0)
      #expect(new.childCount == old.childCount && new.child(0).childCount == old.child(0).childCount, "No cells were joined")
      #expect(new.child(0).child(0).child(0).textContent == "ItemTail", "The paragraph joins the list")
      #expect(new.textContent == old.textContent)
    }
  }
}
