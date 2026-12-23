import Foundation
import Testing

@testable import StashDocument

struct FindingTests {
  private func node(_ json: String) throws -> Node { try Node(json: JSONValue(data: .init(json.utf8))) }
  private func doc(_ blocks: String...) throws -> Node { try node(#"{"type":"doc","content":[\#(blocks.joined(separator: ","))]}"#) }
  private func text(_ text: String, _ marks: String = "") -> String {
    let marks = marks.isEmpty ? "" : #","marks":[\#(marks.split(separator: " ").map { #"{"type":"\#($0)"}"# }.joined(separator: ","))]"#
    return #"{"type":"text","text":"\#(text)"\#(marks)}"#
  }
  private func p(_ parts: String...) -> String { #"{"type":"paragraph","content":[\#(parts.joined(separator: ","))]}"# }
  private func link(_ id: String, _ title: String) -> String { #"{"type":"noteReference","attrs":{"noteId":"\#(id)","fallbackTitle":"\#(title)"}}"# }
  private let lineBreak = #"{"type":"hardBreak"}"#
  private func found(_ note: Node, _ query: String, _ titles: ReferenceTitle = { _ in nil }) -> [String] {
    note.matches(of: query, titles: titles).map { $0.isLabel ? "label" : note.slice($0.from, $0.to).content.children.map(\.textContent).joined() }
  }

  @Test func findsTextAcrossFormatting() throws {
    let note = try doc(p(text("Go"), text("lden gol", "bold"), text("den")), p(text("gol"), lineBreak, text("den GOLDEN")), p(text("a.b [x] 日本語")))
    #expect(found(note, "golden") == ["Golden", "golden", "GOLDEN"])
    #expect(found(note, ".b [") == [".b ["] && found(note, "日本") == ["日本"] && found(note, "") == [])
  }
  @Test func findsLinksByTheirCurrentName() throws {
    let note = try doc(p(text("See "), link("n1", "Old plan"), text(" for old")))
    #expect(found(note, "old") == ["label", "old"])
    #expect(found(note, "new") { $0.referenceID == "n1" ? "New plan" : nil } == ["label"])
  }
  @Test func replacesAndKeepsFormatting() throws {
    let editor = try NoteEditor(doc(p(text("cat "), text("cat", "bold"), text(" cat "), link("n1", "cat"))))
    let matches = editor.state.doc.matches(of: "cat")
    try editor.perform { try $0.replace(matches, with: "horse") }
    let line = editor.state.doc.firstChild!
    #expect(line.textContent == "horse horse horse " && line.content.children.count == 4 && line.child(1).marks.map(\.type.name) == ["bold"])
    #expect(try editor.undo() && editor.state.doc.firstChild!.textContent == "cat cat cat ")
    try editor.perform { try $0.replace(matches, with: "") }
    #expect(editor.state.doc.firstChild!.textContent == "   ")
  }

  private func query(_ note: Node, at end: Int? = nil) throws -> String? {
    let editor = try NoteEditor(note)
    editor.select(end ?? 1 + note.firstChild!.content.size)
    return editor.state.linkQuery?.text
  }
  @Test func seesWhereALinkIsTyped() throws {
    #expect(try query(doc(p(text("Read [[gard")))) == "gard")
    #expect(try query(doc(p(text("Read [[Garden plan]]")))) == "Garden plan")
    #expect(try query(doc(p(text("[[")))) == "")
    #expect(try query(doc(p(text("[[one]] two")))) == nil)
    #expect(try query(doc(p(text(#"\\[[no"#)))) == nil && query(doc(p(text(#"\\\\[[yes"#)))) == "yes")
    #expect(try query(doc(p(text("[[no", "code")))) == nil)
    #expect(try query(doc(#"{"type":"codeBlock","content":[\#(text("[[no"))]}"#)) == nil)
    #expect(try query(doc(p(link("n1", "x"), text("[[a")))) == "a", "Something inline before it is not text")
    #expect(try query(doc(p(text("[[garden"))), at: 5) == "ga", "Only what is before the cursor counts")
  }
  @Test func insertsALink() throws {
    let editor = try NoteEditor(doc(p(text("Read [[gard]] now"))))
    editor.select(12)
    let query = try #require(editor.state.linkQuery)
    #expect(try editor.perform { try $0.insertNoteLink(to: "n2", title: "Garden", replacing: query.from, query.to) })
    let line = editor.state.doc.firstChild!
    #expect(line.content.children.map { $0.text ?? $0.label() } == ["Read ", "Garden", " now"] && editor.state.selection.from == 7)
    #expect(editor.state.doc.linkedNotes == ["n2"])
    #expect(try !editor.perform { try $0.insertNoteLink(to: "no/such", title: "", replacing: 1, 1) })
    #expect(Node.note(inLink: "upnote2://note/abc-1#top") == "abc-1" && Node.note(inLink: "upnote2://note/a b") == nil && Node.note(inLink: "https://a.b") == nil)
  }
  @Test func listsHeadings() throws {
    func h(_ level: Int, _ title: String, _ more: String = "") -> String { #"{"type":"heading","attrs":{"level":\#(level)\#(more)},"content":[\#(title.isEmpty ? "" : text(title))]}"# }
    let note = try doc(h(1, "One", #","numbered":true"#), p(text("two words")), h(2, ""), h(1, "Two", #","numbered":true"#))
    #expect(note.outline.map { "\($0.level) \($0.number ?? 0) \($0.title)" } == ["1 1 One", "2 0 Untitled heading", "1 2 Two"])
    #expect(note.wordCount == 4)
  }

  // MARK: Export

  private func list(_ items: (kind: String, more: String, content: String)...) -> String {
    let items = items.map { #"{"type":"mixedListItem","attrs":{"kind":"\#($0.kind)"\#($0.more)},"content":[\#($0.content)]}"# }
    return #"{"type":"mixedList","attrs":{"start":3},"content":[\#(items.joined(separator: ","))]}"#
  }
  @Test func writesMarkdown() throws {
    let nested = list((kind: "bullet", more: "", content: p(text("deep"))))
    let note = try doc(
      p(text("Some "), text("bold ", "bold"), text("and "), text("both", "bold italic"), text(" 2*3 [x]")), p(text("# not a heading")), p(text("1. nor a list")),
      list(
        (kind: "number", more: "", content: p(text("three")) + "," + nested), (kind: "number", more: "", content: p(text("four"))),
        (kind: "task", more: #","checked":true"#, content: p(text("done")) + "," + p(text("more"))), (kind: "task", more: #","doing":true"#, content: p(text("doing")))),
      #"{"type":"codeBlock","attrs":{"language":"swift"},"content":[\#(text("let a = 1"))]}"#,
      #"{"type":"blockquote","content":[\#(p(text("One"), lineBreak, text("two"))),\#(p(text("Three")))]}"#,
      #"{"type":"collapsible","content":[{"type":"collapsibleHeader","content":[\#(p(text("Head")))]},{"type":"collapsibleBody","content":[\#(p(text("Body")))]}]}"#,
      #"{"type":"table","content":[{"type":"tableRow","content":[{"type":"tableHeader","attrs":{"colspan":2},"content":[\#(p(text("Wide")))]}]},{"type":"tableRow","content":[{"type":"tableCell","content":[\#(p(text("a|b"))),\#(p(text("c")))]},{"type":"tableCell","content":[\#(p(text("d")))]}]}]}"#,
      p(link("n1", "Old")), p(#"{"type":"image","attrs":{"src":"data:image/png;base64,AAAA","alt":"Pic"}}"#))
    var export = NoteExport()
    export.titles = { $0.referenceID == "n1" ? "New" : nil }
    export.image = { _ in "Trip images/1.png" }
    #expect(export.markdown(title: "Trip", note) == """
      # Trip

      Some **bold** and ***both*** 2\\*3 \\[x\\]

      \\# not a heading

      1\\. nor a list

      3. three
         - deep
      4. four
      - [x] done

        more
      - [/] doing

      ```swift
      let a = 1
      ```

      > One\\
      > two
      >
      > Three

      **Head**

      Body

      | Wide |  |
      | --- | --- |
      | a\\|b c | d |

      [New](upnote2://note/n1)

      ![Pic](<Trip images/1.png>)

      """)
    let titled = try doc(#"{"type":"heading","attrs":{"level":1},"content":[\#(text("Trip"))]}"#, p(text("Hi")))
    #expect(NoteExport().markdown(title: "Trip ", titled) == "# Trip\n\nHi\n")
  }
  @Test func writesSafeHTML() throws {
    let note = try doc(
      p(#"{"type":"text","text":"bad","marks":[{"type":"link","attrs":{"href":"javascript:alert(1)"}}]}"#, #"{"type":"text","text":"<b>","marks":[{"type":"textStyle","attrs":{"color":"red\"onload=x"}}]}"#),
      list((kind: "task", more: #","checked":true"#, content: p(text("done")))))
    let html = NoteExport().html(title: "A <b>", note)
    #expect(html.contains("<title>A &lt;b&gt;</title>") && html.contains("&lt;b&gt;</span>") && !html.contains("javascript:") && !html.contains("onload"))
    #expect(html.contains(#"<li class="task"><p data-box="☑">done</p></li>"#))
  }
  @Test func namesFiles() {
    #expect(NoteExport.fileName("a/b: c?") == "a-b- c-" && NoteExport.fileName("  ...hidden ") == "hidden" && NoteExport.fileName(" ") == "Untitled")
    #expect(NoteExport.fileName(String(repeating: "x", count: 300)).count == 120)
    var names = FileNames()
    #expect([names.add("Note", ".md"), names.add("note", ".md"), names.add("Note")] == ["Note.md", "note 2.md", "Note"])
  }
}
