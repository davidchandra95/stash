import Foundation
import Testing

@testable import StashDocument

struct PlainTextTests {
  /// Compares with text recorded by `fixtures/editor/text.fixtures.ts`.
  @Test func matchesTheCurrentApp() throws {
    let url = URL(filePath: #filePath).appending(path: "../../../../fixtures/editor/text.json").standardizedFileURL
    let cases = try JSONValue(data: Data(contentsOf: url)).array ?? []
    #expect(cases.count > 20)
    for item in cases { #expect(try Node(json: item["doc"]!).plainText == item["text"]!.string) }
  }
}
