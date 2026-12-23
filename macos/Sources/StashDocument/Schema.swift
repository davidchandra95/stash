import Foundation

public enum DocumentError: Error, Equatable, CustomStringConvertible {
  case invalidSchema(String)
  case unknownNode(String)
  case unknownMark(String)
  case invalidContent(String)
  case invalidReplacement(String)

  public var description: String {
    switch self {
    case .invalidSchema(let detail): "Invalid schema: \(detail)"
    case .unknownNode(let name): "This note contains an unsupported block: \(name)"
    case .unknownMark(let name): "This note contains unsupported formatting: \(name)"
    case .invalidContent(let detail): "Invalid content: \(detail)"
    case .invalidReplacement(let detail): "Invalid edit: \(detail)"
    }
  }
}

public final class NodeType {
  public let name: String
  let groups: Set<String>
  let inlineSpec: Bool
  let atomSpec: Bool
  let selectable: Bool
  public let code: Bool
  let defining: Bool
  let isolating: Bool
  let preservesNewlines: Bool
  let defaults: Attrs
  let contentRule: String
  let marksRule: String?
  public internal(set) unowned var schema: Schema!
  var contentMatch: ContentMatch!
  /// Nil when every mark is allowed.
  var markSet: [MarkType]?

  init(_ json: JSONValue) throws {
    guard let name = json["name"]?.string else { throw DocumentError.invalidSchema("Unnamed node") }
    self.name = name
    groups = Set((json["group"]?.string ?? "").split(separator: " ").map(String.init))
    inlineSpec = json["inline"]?.bool ?? false
    atomSpec = json["atom"]?.bool ?? false
    selectable = json["selectable"]?.bool ?? true
    code = json["code"]?.bool ?? false
    defining = json["defining"]?.bool ?? false
    isolating = json["isolating"]?.bool ?? false
    preservesNewlines = (json["whitespace"]?.string ?? (code ? "pre" : "normal")) == "pre"
    contentRule = json["content"]?.string ?? ""
    marksRule = json["marks"]?.string
    defaults = defaultAttributes(json)
  }

  public var isText: Bool { name == "text" }
  public var isBlock: Bool { !isInline }
  public var isInline: Bool { inlineSpec || isText }
  public var isLeaf: Bool { contentRule.isEmpty }
  public var isAtom: Bool { isLeaf || atomSpec }
  public var inlineContent: Bool { contentMatch.inlineContent }
  public var isTextblock: Bool { isBlock && inlineContent }

  /// Missing attributes get their defaults. Unknown ones are kept, so newer data survives a save.
  func attributes(_ given: Attrs?) -> Attrs {
    guard let given, !given.isEmpty else { return defaults }
    return defaults.merging(given) { $1 }
  }
  /// As above, but drops attributes that belong to another node type.
  func ownAttributes(_ given: Attrs) -> Attrs {
    attributes(given.filter { defaults[$0.key] != nil })
  }

  public func create(_ attrs: Attrs? = nil, _ content: Fragment = .empty, marks: [Mark] = []) -> Node {
    Node(type: self, attrs: attributes(attrs), content: content, marks: marks)
  }

  /// Like `create`, but adds whatever the content rule still requires.
  func createAndFill(_ attrs: Attrs? = nil, _ content: Fragment = .empty) -> Node? {
    var content = content
    if content.size > 0 {
      guard let before = contentMatch.fillBefore(content) else { return nil }
      content = before.append(content)
    }
    guard let after = contentMatch.matchFragment(content)?.fillBefore(.empty, toEnd: true) else { return nil }
    return Node(type: self, attrs: attributes(attrs), content: content.append(after), marks: [])
  }

  func compatibleContent(_ other: NodeType) -> Bool {
    self === other || contentMatch.compatible(other.contentMatch)
  }
  func validContent(_ content: Fragment) -> Bool {
    guard let result = contentMatch.matchFragment(content), result.validEnd else { return false }
    return content.children.allSatisfy { allowsMarks($0.marks) }
  }
  func allowsMark(_ type: MarkType) -> Bool { markSet?.contains { $0 === type } ?? true }
  func allowsMarks(_ marks: [Mark]) -> Bool { marks.allSatisfy { allowsMark($0.type) } }
  func allowedMarks(_ marks: [Mark]) -> [Mark] {
    markSet == nil ? marks : marks.filter { allowsMark($0.type) }
  }
}

public final class MarkType {
  public let name: String
  let rank: Int
  let inclusive: Bool
  let excludesRule: String?
  let defaults: Attrs

  init(_ json: JSONValue, rank: Int) throws {
    guard let name = json["name"]?.string else { throw DocumentError.invalidSchema("Unnamed mark") }
    self.name = name
    self.rank = rank
    inclusive = json["inclusive"]?.bool ?? true
    excludesRule = json["excludes"]?.string
    defaults = defaultAttributes(json)
  }

  public func create(_ attrs: Attrs? = nil) -> Mark {
    Mark(type: self, attrs: attrs.map { defaults.merging($0) { $1 } } ?? defaults)
  }
  /// Marks exclude their own type unless the schema says otherwise.
  func excludes(_ other: MarkType) -> Bool {
    guard let excludesRule else { return self === other }
    return excludesRule == "_" || excludesRule.split(separator: " ").contains { $0 == other.name }
  }
}

private func defaultAttributes(_ json: JSONValue) -> Attrs {
  var result: Attrs = [:]
  for attribute in json["attrs"]?.array ?? [] {
    if let name = attribute["name"]?.string { result[name] = attribute["default"] ?? .null }
  }
  return result
}

public final class Schema {
  public let nodes: [String: NodeType]
  public let marks: [String: MarkType]
  let topType: NodeType
  let linebreak: NodeType?

  init(_ json: JSONValue) throws {
    let types = try (json["nodes"]?.array ?? []).map(NodeType.init)
    let markTypes = try (json["marks"]?.array ?? []).enumerated().map { try MarkType($1, rank: $0) }
    nodes = Dictionary(uniqueKeysWithValues: types.map { ($0.name, $0) })
    marks = Dictionary(uniqueKeysWithValues: markTypes.map { ($0.name, $0) })
    guard let top = json["top"]?.string.flatMap({ [nodes] in nodes[$0] }), nodes["text"] != nil,
      nodes["paragraph"] != nil
    else { throw DocumentError.invalidSchema("Missing required nodes") }
    topType = top
    linebreak = json["linebreakReplacement"]?.string.flatMap { [nodes] in nodes[$0] }
    for type in types {
      type.schema = self
      type.contentMatch = try ContentMatch.parse(type.contentRule, types: types)
    }
    for type in types {
      switch type.marksRule {
      case "_": type.markSet = nil
      case "": type.markSet = []
      case let rule?: type.markSet = rule.split(separator: " ").compactMap { marks[String($0)] }
      case nil: type.markSet = type.inlineContent ? nil : []
      }
    }
  }

  /// The format shared with the TipTap editor, generated by `fixtures/editor/schema.fixtures.ts`.
  public static let notes: Schema = {
    do {
      let url = Bundle.module.url(forResource: "schema", withExtension: "json")!
      return try Schema(JSONValue(data: Data(contentsOf: url)))
    } catch {
      fatalError("The bundled note format is damaged: \(error)")
    }
  }()

  public func text(_ text: String, _ marks: [Mark] = []) -> Node {
    Node(type: nodes["text"]!, text: text, marks: marks)
  }
  public var emptyDocument: Node { topType.createAndFill()! }
}
