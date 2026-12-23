import Foundation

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
