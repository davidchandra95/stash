import Foundation

/// The shared upnote2://pdf/v1 link format. Rectangles use unrotated PDF page coordinates.
public struct PDFCitation: Equatable, Sendable {
  public struct Region: Codable, Equatable, Sendable {
    public let page: Int, rects: [[Double]]
    public init(page: Int, rects: [[Double]]) { (self.page, self.rects) = (page, rects) }
  }
  public let id: String, fingerprint: String, page: Int, regions: [Region]

  public init?(id: String, fingerprint: String, page: Int, regions: [Region] = []) {
    guard id.wholeMatch(of: #/[a-zA-Z0-9_-]{1,128}/#) != nil, fingerprint.wholeMatch(of: #/[a-f0-9]{64}/#) != nil,
      (1...100000).contains(page), regions.count <= 100, regions.isEmpty || regions.first?.page == page else { return nil }
    var previous = 0
    for region in regions {
      guard region.page > previous, region.page <= 100000, (1...2000).contains(region.rects.count),
        region.rects.allSatisfy({ r in
          r.count == 4 && r.allSatisfy { $0.isFinite && abs($0) <= 1e7 } && r[2] > r[0] && r[3] > r[1]
        }) else { return nil }
      previous = region.page
    }
    (self.id, self.fingerprint, self.page, self.regions) = (id, fingerprint, page, regions)
  }

  public init?(link: String) {
    guard link.utf8.count <= 250000, let url = URLComponents(string: link), url.scheme?.lowercased() == "upnote2",
      url.host?.lowercased() == "pdf", url.port == nil, url.user == nil, url.password == nil, url.fragment == nil,
      url.percentEncodedPath.hasPrefix("/v1/") else { return nil }
    var query: [String: String] = [:]
    for item in url.queryItems ?? [] {
      guard ["fingerprint", "page", "regions"].contains(item.name), query[item.name] == nil, let value = item.value else { return nil }
      query[item.name] = value
    }
    guard let fingerprint = query["fingerprint"], let number = query["page"], let page = Int(number), String(page) == number else { return nil }
    var regions: [Region] = []
    if let raw = query["regions"] {
      guard let decoded = try? JSONDecoder().decode([Region].self, from: Data(raw.utf8)), !decoded.isEmpty else { return nil }
      regions = decoded
    }
    self.init(id: String(url.percentEncodedPath.dropFirst(4)), fingerprint: fingerprint, page: page, regions: regions)
  }

  public var link: String? {
    var result = "upnote2://pdf/v1/\(id)?fingerprint=\(fingerprint)&page=\(page)"
    if !regions.isEmpty {
      guard let data = try? JSONEncoder().encode(regions),
        let escaped = String(decoding: data, as: UTF8.self).addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
      result += "&regions=" + escaped
    }
    return result.utf8.count <= 250000 ? result : nil
  }

  public var label: String {
    guard let last = regions.last, last.page != page else { return "(p. \(page))" }
    return "(pp. \(page)–\(last.page))"
  }
}

extension Transaction {
  /// Append one editor transaction, leaving the user's selection in place.
  public func appendCitation(_ citation: PDFCitation, quote: String?) throws -> Bool {
    guard let link = citation.link else { return false }
    let reference = schema.text(citation.label, [schema.marks["link"]!.create(["href": .string(link)])])
    let paragraph = schema.nodes["paragraph"]!
    let block: Node
    if let quote {
      let parts = quote.replacingOccurrences(of: "\r\n", with: "\n").split(separator: #/\n\s*\n/#)
      guard !parts.isEmpty else { return false }
      let paragraphs = parts.enumerated().map { index, part in
        var content: [Node] = []
        for (line, text) in part.components(separatedBy: "\n").enumerated() {
          if line > 0 { content.append(schema.nodes["hardBreak"]!.create()) }
          if !text.isEmpty { content.append(schema.text(text)) }
        }
        if index == parts.count - 1 { content += [schema.text(" "), reference] }
        return paragraph.create(nil, Fragment(content))
      }
      block = schema.nodes["blockquote"]!.create(nil, Fragment(paragraphs))
    } else { block = paragraph.create(nil, Fragment(reference)) }
    let end = doc.content.size, original = selection
    try replaceWith(end, end, Fragment([block, paragraph.create()]))
    setSelection(original)
    return true
  }
}
