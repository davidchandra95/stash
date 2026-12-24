import Foundation
import Testing

@testable import StashDocument

struct PlainTextTests {
  @Test func jsonKeepsNestedValuesAndUnknownAttributes() throws {
    let extra: JSONValue = .object([
      "ints": .array([.int(0), .int(1), .int(-31), .int(9_007_199_254_740_991)]),
      "flags": .array([.bool(false), .bool(true), .null, .double(-2.25)]),
      "line": .string("A / café\n字 👩🏽‍💻\t\u{0}"), "more": .object([:]), "empty": .array([]),
    ])
    for value in [extra, .array([extra]), .string(""), .int(1), .bool(true), .double(0.5), .null] {
      for sorted in [true, false] {
        #expect(try JSONValue(data: value.data(sortedKeys: sorted)) == value)
      }
    }
    let doc = Schema.notes.nodes["doc"]!.create(nil, Fragment(
      Schema.notes.nodes["paragraph"]!.create(["extended": extra], Fragment(Schema.notes.text("Saved")))
    ))
    let restored = try Node(json: JSONValue(data: doc.json.data()))
    #expect(restored == doc)
    #expect(restored.firstChild?.attrs["extended"] == extra)
  }

  @Test func countsWordsAcrossInlineFormatsAndUnicode() throws {
    let schema = Schema.notes
    let blocks = ["First\t  word\r\n next", "de\u{301}jà\u{a0}vu", "👩🏾‍💻\u{2003}日本語", "  ", "a\u{b}\u{c}b"]
    let paragraphs = blocks.map { schema.nodes["paragraph"]!.create(nil, Fragment(schema.text($0))) }
    let mixed = schema.nodes["paragraph"]!.create(nil, Fragment([
      schema.text("a"), schema.text("bc", [schema.marks["bold"]!.create()]),
      schema.nodes["hardBreak"]!.create(),
      schema.nodes["noteReference"]!.create(["noteId": .string("id"), "fallbackTitle": .string("Old name")]),
    ]))
    let doc = schema.nodes["doc"]!.create(nil, Fragment(paragraphs + [mixed]))
    #expect(doc.readingCounts.characters == doc.textContent.utf16.count)
    #expect(doc.wordCount == blocks.reduce(3) { $0 + $1.split(whereSeparator: \.isWhitespace).count })
  }

  /// Compares with text recorded by `fixtures/editor/text.fixtures.ts`.
  @Test func matchesTheCurrentApp() throws {
    let url = URL(filePath: #filePath).appending(path: "../../../../fixtures/editor/text.json").standardizedFileURL
    let cases = try JSONValue(data: Data(contentsOf: url)).array ?? []
    #expect(cases.count > 20)
    for item in cases { #expect(try Node(json: item["doc"]!).plainText == item["text"]!.string) }
  }
}
