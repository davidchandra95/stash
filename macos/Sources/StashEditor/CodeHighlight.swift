import AppKit
import JavaScriptCore
import StashDocument

/// The same grammars as src/editor/extensions.ts. Only the bundled, offline grammar code
/// runs in JavaScriptCore. The source of the note is always a string argument.
public enum CodeHighlight {
  public static let languages = ["plaintext", "bash", "css", "go", "javascript", "json", "markdown", "python", "rust", "sql", "typescript", "xml", "yaml"]

  static func language(_ node: Node) -> String? {
    guard let name = node.attrs["language"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
      !name.isEmpty, name != "plaintext", name != "mermaid", name.utf16.count <= 40,
      !name.contains(where: \.isNewline) else { return nil }
    return name
  }

  private static let spans: JSValue? = {
    guard let url = Bundle.module.url(forResource: "highlight", withExtension: "js"),
      let script = try? String(contentsOf: url, encoding: .utf8), let context = JSContext() else { return nil }
    context.evaluateScript(script, withSourceURL: url)
    return context.objectForKeyedSubscript("StashCode")?.forProperty("spans")
  }()
  private static let keyword = NSColor.adaptive(0xad3da4, 0xfc5fa3)
  private static let string = NSColor.adaptive(0xc41a16, 0xfc6a5d)
  private static let title = NSColor.adaptive(0x3f6e74, 0x67b7a4)
  private static let number = NSColor.adaptive(0x1c00cf, 0xd0bf69)

  static func apply(to text: NSMutableAttributedString, language: String) {
    // Don't block the typing path on huge pastes. Leave the source and its font intact.
    guard text.length > 0, text.length <= 65536,
      let runs = spans?.call(withArguments: [language, text.string])?.toArray() as? [[Any]] else { return }
    for run in runs {
      guard run.count == 3, let start = run[0] as? Int, let length = run[1] as? Int,
        start >= 0, length > 0, length <= text.length - start, let scope = run[2] as? String else { continue }
      let range = NSRange(location: start, length: length)
      let color: NSColor
      switch scope.split(separator: ".").first {
      case "keyword", "selector-tag", "built_in", "meta", "name", "tag": color = keyword
      case "string", "attr", "regexp", "symbol", "bullet": color = string
      case "title", "section", "type", "attribute", "selector-class", "property": color = title
      case "number", "literal", "variable": color = number
      case "comment":
        color = Theme.secondary
        if let font = text.attribute(.font, at: start, effectiveRange: nil) as? NSFont {
          text.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask), range: range)
        }
      default: continue
      }
      text.addAttribute(.foregroundColor, value: color, range: range)
    }
  }
}
