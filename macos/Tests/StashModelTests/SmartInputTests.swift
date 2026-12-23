import Foundation
import Testing

@testable import StashModel

struct SmartInputTests {
  private static func fixture() throws -> [[String: Any]] {
    let committed = URL(filePath: #filePath).appending(path: "../../../../fixtures/tasks/input.json").standardizedFileURL
    let url = ProcessInfo.processInfo.environment["STASH_INPUT_FIXTURE"].map { URL(filePath: $0) } ?? committed
    return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
  }

  @Test func matchesTheCurrentApp() throws {
    var checked = 0, different = 0
    for entry in try Self.fixture() {
      let text = entry["text"] as! String, today = Day(entry["today"] as! String)!
      let list = { (key: String) in (entry[key] as! [[Any]]).map { $0.map { "\($0)" }.joined(separator: " ") } }
      let place = { (range: NSRange) in "\(range.location) \(NSMaxRange(range))" }
      let dates = SmartInput.dates(in: text, today: today), times = SmartInput.times(in: text)
      let tags = SmartInput.tags(in: text)
      var problems: [String] = []
      if dates.map({ "\(place($0.range)) \($0.value.text)" }) != list("dates") { problems.append("dates \(dates.map(\.text)) \(list("dates"))") }
      if times.map({ "\(place($0.range)) \($0.value.start.text) \($0.value.end?.text ?? "<null>")" }) != list("times") {
        problems.append("times \(times.map(\.text)) \(list("times"))")
      }
      if tags.map({ "\(place($0.range)) \($0.value)" }) != list("tags") { problems.append("tags \(tags.map(\.text)) \(list("tags"))") }
      if let title = entry["title"] as? String {
        let mine = SmartInput.title(text, without: [dates.last?.range, times.last?.range].compactMap { $0 } + tags.map(\.range))
        if mine != title { problems.append("title \(mine.debugDescription) \(title.debugDescription)") }
      }
      checked += 1
      if !problems.isEmpty {
        different += 1
        if different <= 15 { print("× \(text.debugDescription) \(today.text): \(problems.joined(separator: "; "))") }
      }
    }
    print("Checked \(checked) texts, \(different) different")
    #expect(different == 0)
  }
}
