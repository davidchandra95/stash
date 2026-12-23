import Foundation
import Testing

@testable import StashDocument

struct TagTests {
  /// Every word that the current app links, and what it leads to.
  @Test func findsTheSameAddresses() throws {
    let url = URL(filePath: #filePath).appending(path: "../../../../fixtures/editor/links.json").standardizedFileURL
    let words = try JSONValue(data: Data(contentsOf: url))
    var wrong: [String] = []
    for item in words["links"]!.array! {
      let word = item.array![0].string!, found = Address.find(in: word)
      let expected = NSRange(location: item.array![1].int!, length: item.array![2].int! - item.array![1].int!)
      if found?.range != expected || found?.href != item.array![3].string {
        wrong.append("\(word) leads to \(item.array![3].string!), not \(found?.href ?? "nothing")")
      }
    }
    for word in words["text"]!.array! { if let found = Address.find(in: word.string!) { wrong.append("\(word.string!) is text, not \(found.href)") } }
    #expect(wrong.isEmpty, "\(wrong.count) differ\n\(wrong.sorted { $0.count < $1.count }.prefix(40).joined(separator: "\n"))")
  }
}
