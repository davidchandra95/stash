import Foundation

/// Turns notes into files for other apps, by the rules of `src/export/exportDocument.ts`. Exporting
/// never fails: what Markdown can't hold becomes the nearest thing it can.
public struct NoteExport {
  /// Where a link to a note leads.
  public var noteLink: (String) -> String = Node.link(toNote:)
  /// Where an image is, for example a file written next to the note. Its source by default.
  public var image: (String) -> String = { $0 }
  /// Original relative destinations for Markdown files with resolved note links.
  public var originalLinks: [String: String] = [:]
  public var titles: ReferenceTitle = { _ in nil }
  public init() {}

  private func target(_ node: Node) -> String {
    let id = node.referenceID ?? ""
    return node.type.name == "noteReference" ? noteLink(id) : Node.link(toTask: id)
  }
  /// A link to a note leads to its file, any other one stays.
  private func address(_ link: String) -> String { originalLinks[link] ?? Node.note(inLink: link).map(noteLink) ?? link }
  private func drawing(_ node: Node) -> String? {
    node.attrs["data"]?["preview"]?.string.flatMap { $0.hasPrefix("data:image/") ? image($0) : nil }
  }
  private static func check(_ node: Node) -> String { node.attrs["checked"]?.bool == true ? "☑" : node.attrs["doing"]?.bool == true ? "◐" : "☐" }
  /// The number of each numbered item.
  private static func numbers(_ list: Node) -> [Int?] {
    var number = list.listStart
    return list.content.children.map { item in
      guard item.listKind == .number else { return nil }
      defer { number += 1 }
      return number
    }
  }

  // MARK: Markdown

  public func markdown(title: String, _ doc: Node) -> String {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines), first = doc.firstChild
    let hasTitle = first?.type.name == "heading" && first?.textContent.trimmingCharacters(in: .whitespacesAndNewlines) == title
    let heading = hasTitle || title.isEmpty ? "" : "# \(Self.escaped(title))\n\n"
    let text = heading + blocks(doc.content.children)
    return text.replacing(#/\s*$/#, with: "") + "\n"
  }
  private func blocks(_ nodes: [Node], separator: String = "\n\n") -> String {
    nodes.map(block).filter { !$0.isEmpty }.joined(separator: separator)
  }
  public func markdownBlock(_ node: Node) -> String { block(node) }
  private func block(_ node: Node) -> String {
    switch node.type.name {
    case "paragraph": return Self.guarded(inline(node.content.children))
    case "heading":
      let text = inline(node.content.children, breaks: " ")
      return String(repeating: "#", count: node.attrs["level"]?.int ?? 1) + (text.isEmpty ? "" : " " + text)
    case "blockquote": return Self.prefixed(blocks(node.content.children), "> ", "> ")
    case "horizontalRule": return "---"
    case "codeBlock":
      let text = node.textContent, language = node.attrs["language"]?.string ?? ""
      let longest = text.matches(of: #/`{3,}/#).map { $0.output.count }.max() ?? 2
      let fence = String(repeating: "`", count: longest + 1)
      return "\(fence)\(language == "plaintext" ? "" : language)\n\(text)\n\(fence)"
    case "mixedList":
      return zip(node.content.children, Self.numbers(node)).map { item, number in
        let marker = number.map { "\($0). " } ?? "- "
        let box = item.listKind != .task ? "" : item.attrs["checked"]?.bool == true ? "[x] " : item.attrs["doing"]?.bool == true ? "[/] " : "[ ] "
        var text = ""
        for (index, child) in item.content.children.enumerated() {
          let part = block(child)
          if part.isEmpty { continue }
          text += (index == 0 || text.isEmpty ? "" : child.type.name == "mixedList" ? "\n" : "\n\n") + part
        }
        return Self.prefixed(box + text, marker, String(repeating: " ", count: marker.count))
      }.joined(separator: "\n")
    case "collapsible":
      let header = Self.textblocks(node.firstChild!).flatMap(\.content.children)
      let bold = node.type.schema.marks["bold"]!.create()
      let title = inline(header.map { $0.isText && !$0.marks.contains { $0.type.name == "bold" } ? $0.mark($0.marks + [bold]) : $0 }, breaks: " ")
      return [title, blocks(node.lastChild!.content.children)].filter { !$0.isEmpty }.joined(separator: "\n\n")
    case "table": return table(node)
    case "drawing": return drawing(node).map { "![Drawing](\(Self.destination($0)))" } ?? "Drawing"
    default: return blocks(node.content.children)
    }
  }
  private func table(_ node: Node) -> String {
    var rows = node.content.children.map { row in
      row.content.children.flatMap { cell -> [String] in
        let text = Self.textblocks(cell).map { inline($0.content.children, breaks: " ") }.joined(separator: " ").replacing("|", with: "\\|")
        return [text] + Array(repeating: "", count: max(0, (cell.attrs["colspan"]?.int ?? 1) - 1))
      }
    }
    let width = max(1, rows.map(\.count).max() ?? 1)
    rows = rows.map { $0 + Array(repeating: "", count: width - $0.count) }
    let lines = rows.map { "| " + $0.joined(separator: " | ") + " |" }
    return ([lines[0], "|" + String(repeating: " --- |", count: width)] + lines.dropFirst()).joined(separator: "\n")
  }
  private static func textblocks(_ node: Node) -> [Node] {
    node.isTextblock ? [node] : node.content.children.flatMap(textblocks)
  }

  private static let marks: [(name: String, sign: String)] = [("link", "["), ("bold", "**"), ("italic", "*"), ("strike", "~~"), ("code", "`")]
  private func inline(_ nodes: [Node], breaks: String = "\\\n") -> String {
    var text = "", open: [Mark] = []
    func close(to count: Int) {
      // A closing mark can't follow a space, so the space goes behind it.
      let trimmed = open.count > count ? String(text.reversed().drop { $0 == " " }.reversed()) : text
      let spaces = text.dropFirst(trimmed.count)
      text = trimmed
      while open.count > count {
        let mark = open.removeLast()
        text += mark.type.name == "link" ? "](\(Self.destination(address(mark.attrs["href"]?.string ?? ""))))" : Self.marks.first { $0.name == mark.type.name }!.sign
      }
      text += spaces
    }
    for node in nodes {
      let isCode = node.marks.contains { $0.type.name == "code" }
      var value: String, wanted: [Mark] = []
      if let own = node.text {
        wanted = Self.marks.compactMap { kind in node.marks.first { $0.type.name == kind.name && (kind.name != "code" || !own.contains("`")) } }
        value = isCode && !own.contains("`") ? own : isCode ? "`` \(own) ``" : Self.escaped(own)
      } else {
        switch node.type.name {
        case "hardBreak": value = breaks
        case "inlineCheckbox": value = Self.check(node) + " "
        case "image": value = "![\(Self.escaped(node.attrs["alt"]?.string ?? ""))](\(Self.destination(image(node.attrs["src"]?.string ?? ""))))"
        default: value = "[\(Self.escaped(node.label(titles)))](\(Self.destination(target(node))))"
        }
      }
      // Marks around nothing but spaces mean nothing.
      if !isCode, value.allSatisfy({ $0 == " " }) { wanted = Array(wanted.prefix { open.contains($0) }) }
      var shared = 0
      while shared < min(open.count, wanted.count), open[shared] == wanted[shared] { shared += 1 }
      close(to: shared)
      if shared < wanted.count {
        if !isCode {
          let spaces = value.prefix { $0 == " " }
          text += spaces
          value.removeFirst(spaces.count)
        }
        for mark in wanted[shared...] {
          text += Self.marks.first { $0.name == mark.type.name }!.sign
          open.append(mark)
        }
      }
      text += value
    }
    close(to: 0)
    return text
  }
  private static func escaped(_ text: String) -> String {
    text.replacing(#/[\\`*_\[\]<~]|&(?=#?\w+;)/#) { "\\" + $0.output }
  }
  /// Text that would start a heading, list or quote stays text.
  private static func guarded(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      if line.firstMatch(of: #/^\s*(#{1,6}(\s|$)|>|[-+](\s|$)|-{3,}\s*$|={3,}\s*$)/#) != nil {
        let start = line.firstIndex { $0 != " " }!
        return line[..<start] + "\\" + line[start...]
      }
      if let match = line.firstMatch(of: #/^(\s*\d+)([.)])(?=\s|$)/#) { return match.1 + "\\" + line[match.1.endIndex...] }
      return String(line)
    }.joined(separator: "\n")
  }
  private static func destination(_ link: String) -> String {
    link.contains { " ()<>".contains($0) } ? "<" + link.replacing("<", with: "%3C").replacing(">", with: "%3E") + ">" : link
  }
  private static func prefixed(_ text: String, _ first: String, _ rest: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
      .map { index, line in
        let prefix = index == 0 ? first : rest
        return line.isEmpty ? String(prefix.reversed().drop { $0 == " " }.reversed()) : prefix + line
      }.joined(separator: "\n")
  }

  // MARK: HTML

  /// One page that needs no other files.
  public func html(title: String, _ doc: Node) -> String {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines), name = Self.html(title.isEmpty ? "Untitled" : title)
    return """
      <!doctype html>
      <html>
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>\(name)</title>
      <style>
        :root { color-scheme: light dark; }
        body { max-width: 720px; margin: 40px auto; padding: 0 20px; font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; }
        img { max-width: 100%; height: auto; }
        pre { padding: 12px; overflow-x: auto; border-radius: 6px; background: rgba(127, 127, 127, 0.12); }
        code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.9em; }
        blockquote { margin-left: 0; padding-left: 16px; border-left: 3px solid rgba(127, 127, 127, 0.4); }
        table { border-collapse: collapse; }
        th, td { padding: 6px 10px; border: 1px solid rgba(127, 127, 127, 0.35); vertical-align: top; text-align: left; }
        ul { padding-left: 24px; }
        li.number { list-style: decimal; }
        li.task { list-style: none; }
        li.task > p:first-of-type::before { content: attr(data-box); display: inline-block; width: 1.4em; margin-left: -1.4em; }
        li > p, td > p, th > p { margin: 0; }
      </style>
      </head>
      <body>
      <h1>\(name)</h1>
      \(doc.content.children.map(page).joined(separator: "\n"))
      </body>
      </html>

      """
  }
  private func page(_ node: Node) -> String {
    func inside(_ node: Node) -> String { node.content.children.map(page).joined() }
    func element(_ name: String, _ more: String = "") -> String { "<\(name)\(more)\(Self.style(node))>\(inside(node))</\(name)>" }
    switch node.type.name {
    case "text": return marked(node)
    case "hardBreak": return "<br>"
    case "paragraph": return node.content.children.isEmpty ? "<p><br></p>" : element("p")
    case "heading": return element("h\(node.attrs["level"]?.int ?? 1)")
    case "blockquote": return element("blockquote")
    case "horizontalRule": return "<hr>"
    case "codeBlock": return "<pre><code>\(Self.html(node.textContent))</code></pre>"
    case "mixedList":
      return "<ul>" + zip(node.content.children, Self.numbers(node)).map { item, number in
        let kind = number != nil ? " class=\"number\" value=\"\(number!)\"" : item.listKind == .task ? " class=\"task\"" : ""
        // The box goes in front of the item's first line.
        return "<li\(kind)>" + inside(item).replacing("<p", with: kind.contains("task") ? "<p data-box=\"\(Self.check(item))\"" : "<p", maxReplacements: 1) + "</li>"
      }.joined() + "</ul>"
    case "collapsible": return "<details open><summary>\(inside(node.firstChild!))</summary>\(inside(node.lastChild!))</details>"
    case "table": return "<table>\(inside(node))</table>"
    case "tableRow": return "<tr>\(inside(node))</tr>"
    case "tableCell", "tableHeader":
      let spans = ["colspan", "rowspan"].map { name in (node.attrs[name]?.int).map { $0 > 1 ? " \(name)=\"\($0)\"" : "" } ?? "" }.joined()
      return element(node.type.name == "tableCell" ? "td" : "th", spans)
    case "inlineCheckbox": return Self.check(node) + " "
    case "image": return picture(node.attrs["src"]?.string ?? "", node.attrs["alt"]?.string ?? "", node.attrs["width"]?.int)
    case "drawing": return "<p>\(drawing(node).map { picture($0, "Drawing", nil) } ?? "Drawing")</p>"
    case "noteReference", "taskReference": return "<a href=\"\(Self.html(target(node)))\">\(Self.html(node.label(titles)))</a>"
    default: return inside(node)
    }
  }
  private func picture(_ source: String, _ text: String, _ width: Int?) -> String {
    guard source.hasPrefix("data:image/") || Self.isSafe(source) else { return Self.html(text) }
    return "<img src=\"\(Self.html(source))\" alt=\"\(Self.html(text))\"\(width.map { " width=\"\($0)\"" } ?? "")>"
  }
  private func marked(_ node: Node) -> String {
    node.marks.reversed().reduce(Self.html(node.text ?? "")) { text, mark in
      switch mark.type.name {
      case "bold": return "<strong>\(text)</strong>"
      case "italic": return "<em>\(text)</em>"
      case "strike": return "<s>\(text)</s>"
      case "underline": return "<u>\(text)</u>"
      case "code": return "<code>\(text)</code>"
      case "subscript": return "<sub>\(text)</sub>"
      case "superscript": return "<sup>\(text)</sup>"
      case "highlight": return "<mark\(Self.style([("background-color", mark.attrs["color"])]))>\(text)</mark>"
      case "textStyle":
        return "<span\(Self.style([("color", mark.attrs["color"]), ("background-color", mark.attrs["backgroundColor"]), ("font-size", mark.attrs["fontSize"])]))>\(text)</span>"
      case "link":
        let link = address(mark.attrs["href"]?.string ?? "")
        return Self.isSafe(link) ? "<a href=\"\(Self.html(link))\">\(text)</a>" : text
      default: return text
      }
    }
  }
  private static func isSafe(_ link: String) -> Bool { link.firstMatch(of: #/^(https?:|mailto:|upnote2:|stash:|#)/#.ignoresCase()) != nil }
  private static func style(_ node: Node) -> String { style([("text-align", node.attrs["textAlign"]), ("background-color", node.attrs["backgroundColor"])]) }
  private static func style(_ values: [(name: String, value: JSONValue?)]) -> String {
    let safe = values.compactMap { name, value in value?.string.flatMap { $0.wholeMatch(of: #/[#\w(),.%\s-]+/#) == nil ? nil : "\(name): \($0)" } }
    return safe.isEmpty ? "" : " style=\"\(safe.joined(separator: "; "))\""
  }
  private static func html(_ text: String) -> String {
    text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
  }

  // MARK: File names

  /// Without what other systems don't allow in the name of a file.
  public static func fileName(_ title: String) -> String {
    let name = title.replacing(#/[\\\/:*?"<>|\x00-\x1f\x7f]/#, with: "-").replacing(#/\s+/#, with: " ")
      .trimmingCharacters(in: .whitespaces).replacing(#/^\.+/#, with: "").prefix(120).trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? "Untitled" : name
  }
}
/// Names in one folder, told apart as the Mac does: without looking at case.
public struct FileNames {
  private var used: Set<String> = []
  public init() {}
  public mutating func add(_ name: String, _ ending: String = "") -> String {
    var number = 1, full = name + ending
    while !used.insert(full.lowercased()).inserted {
      number += 1
      full = "\(name) \(number)\(ending)"
    }
    return full
  }
}
