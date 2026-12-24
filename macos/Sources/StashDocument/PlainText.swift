import Foundation

extension String {
  /// Previews and counts use the same whitespace rules. For plain ASCII paragraphs
  /// the UTF-8 bytes already give us word boundaries. Otherwise keep Swift's full
  /// character handling, including non-breaking spaces and combining characters.
  package func forEachWord(_ visit: (Substring.UTF8View) -> Void) {
    if utf8.allSatisfy({ $0 < 0x80 }) {
      for word in utf8.split(whereSeparator: { $0 == 0x20 || (9...13).contains($0) }) { visit(word) }
    } else {
      for word in split(whereSeparator: \.isWhitespace) { visit(word.utf8) }
    }
  }
}

extension Node {
  /// The text saved next to a note, which search reads. Blocks are a blank line apart, like in the current app.
  public var plainText: String {
    var result = ""
    for (index, block) in content.children.enumerated() {
      if index > 0 { result += "\n\n" }
      block.appendText(to: &result)
    }
    return result
  }
  private func appendText(to result: inout String) {
    if let text { return result += text }
    switch type.name {
    case "hardBreak": result += "\n"
    case "noteReference", "taskReference": result += attrs["fallbackTitle"]?.string ?? ""
    case "drawing": result += "[Drawing]"
    default:
      for child in content.children {
        if child.isBlock { result += "\n\n" }
        child.appendText(to: &result)
      }
    }
  }
}
