import Foundation
import StashDocument

/// Editor nodes are immutable. Unchanged nodes keep their source, even when
/// inserting a paragraph shifts every subsequent block down by one.
struct MarkdownSource {
  let doc: Node
  let prefix: String, originals: [String], newline: String, hrefs: [String: String]
  var assets: [String: String]

  init?(_ record: NoteRecord, _ content: Node) throws {
    guard let source = record.source else { return nil }
    guard let prefix = record.prefix, let originals = record.originals, let markdown = source.markdown,
      content.childCount == originals.count, (prefix + originals.joined()).utf8.elementsEqual(markdown.utf8)
    else { throw StorageError(message: "Couldn’t verify the original Markdown. The file hasn’t been changed.") }
    self.doc = content
    self.prefix = prefix
    self.originals = originals
    newline = markdown.contains("\r\n") ? "\r\n" : "\n"
    assets = record.assets ?? [:]
    hrefs = record.hrefs ?? [:]
  }

  /// Existing image references keep their href. For pasted images in a saved
  /// file the shared service chooses a content-based name inside its assets folder.
  mutating func saveImages(in updated: Node, id: String, file: LibraryFile) async throws {
    let known = Set(doc.content.children.map(ObjectIdentifier.init))
    var pending = Set<String>()
    func collect(_ node: Node) {
      if node.type.name == "image", let src = node.attrs["src"]?.string, src.hasPrefix("data:image/"),
        assets[src] == nil { pending.insert(src) }
      for child in node.content.children { collect(child) }
    }
    for block in updated.content.children where !known.contains(ObjectIdentifier(block)) {
      try Self.validate(block)
      collect(block)
    }
    for src in pending {
      guard let comma = src.firstIndex(of: ","), src[..<comma].hasSuffix(";base64") else { continue }
      let mime = src[..<comma].dropFirst("data:image/".count).dropLast(";base64".count)
      let ext = mime == "svg+xml" ? "svg" : String(mime)
      let href: String = try await file.call("write_note_asset", [
        "id": id, "name": "image." + ext, "data": String(src[src.index(after: comma)...]),
      ])
      assets[src] = href
    }
  }

  static func write(_ doc: Node, over source: MarkdownSource?) throws -> String {
    let old = source?.doc.content.children ?? [], originals = source?.originals ?? []
    let indices = Dictionary(old.enumerated().map { (ObjectIdentifier($0.element), $0.offset) }, uniquingKeysWith: min)
    let newline = source?.newline ?? "\n"
    var export = NoteExport()
    export.originalLinks = source?.hrefs ?? [:]
    export.image = { source?.assets[$0] ?? $0 }
    var result = source?.prefix ?? ""
    for (index, node) in doc.content.children.enumerated() {
      // NoteEditor appends a typing position after a final non-paragraph.
      if index > 0, index == doc.childCount - 1, node.type.name == "paragraph",
        node.childCount == 0, doc.child(index - 1).type.name != "paragraph" { continue }
      let match = indices[ObjectIdentifier(node)] ?? (old.indices.contains(index) && old[index] == node ? index : nil)
      // A same-position edit preserves a single newline between a heading
      // and its body. Only new boundaries need a blank paragraph separator.
      if index > 0, (match ?? index) != index || !originals.indices.contains(index) || result.last?.isNewline != true {
        let count = result.reversed().prefix(2).prefix { $0.isNewline }.count
        result += String(repeating: newline, count: 2 - count)
      }
      if let match {
        result += originals[match]
        continue
      }
      try validate(node)
      let literal = node.type.name == "codeBlock" && node.attrs["language"]?.string == "markdown-source"
      let block = literal ? node.textContent : export.markdownBlock(node)
      result += block.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: newline)
      if originals.indices.contains(index) {
        result += String(originals[index].reversed().prefix { $0.isNewline }.reversed())
      } else if index == doc.childCount - 1 { result += newline }
    }
    return result
  }

  private static func validate(_ node: Node) throws {
    guard !["drawing", "collapsible", "inlineCheckbox"].contains(node.type.name),
      node.marks.allSatisfy({ ["bold", "italic", "strike", "code", "link"].contains($0.type.name) }),
      node.attrs["backgroundColor"]?.string == nil, node.attrs["textAlign"]?.string == nil,
      (node.attrs["colspan"]?.int ?? 1) == 1, (node.attrs["rowspan"]?.int ?? 1) == 1
    else { throw StorageError(message: "Markdown can’t keep this formatting. Undo the change or save a copy in Stash.") }
    for child in node.content.children { try validate(child) }
  }
}
