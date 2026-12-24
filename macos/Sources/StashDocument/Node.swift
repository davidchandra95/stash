import Foundation

public struct Mark: Equatable {
  public let type: MarkType
  public let attrs: Attrs

  public static func == (a: Mark, b: Mark) -> Bool { a.type === b.type && a.attrs == b.attrs }

  /// Adds this mark in schema order, respecting exclusions.
  func addToSet(_ set: [Mark]) -> [Mark] {
    if set.isEmpty { return [self] }
    if set.contains(self) { return set }
    if set.contains(where: { !type.excludes($0.type) && $0.type.excludes(type) }) { return set }
    var result: [Mark] = []
    var placed = false
    for other in set where !type.excludes(other.type) {
      if !placed && other.type.rank > type.rank {
        result.append(self)
        placed = true
      }
      result.append(other)
    }
    if !placed { result.append(self) }
    return result
  }
  func removeFromSet(_ set: [Mark]) -> [Mark] { set.filter { $0 != self } }

  var json: JSONValue {
    var object: [String: JSONValue] = ["type": .string(type.name)]
    if !attrs.isEmpty { object["attrs"] = .object(attrs) }
    return .object(object)
  }
}

public struct Fragment: Equatable {
  public let children: [Node]
  public let size: Int
  public static let empty = Fragment(joined: [])

  init(joined children: [Node]) {
    self.children = children
    size = children.reduce(0) { $0 + $1.nodeSize }
  }
  /// Joins neighboring text that has the same formatting.
  public init(_ nodes: [Node]) {
    var result: [Node] = []
    result.reserveCapacity(nodes.count)
    for node in nodes { Fragment.add(node, to: &result) }
    self.init(joined: result)
  }
  public init(_ node: Node) { self.init(joined: [node]) }

  static func add(_ node: Node, to target: inout [Node]) {
    if node.isText, let last = target.last, last.sameMarkup(node) {
      target[target.count - 1] = last.withText(last.text! + node.text!)
    } else {
      target.append(node)
    }
  }

  public var childCount: Int { children.count }
  var first: Node? { children.first }
  var last: Node? { children.last }
  public func child(_ index: Int) -> Node { children[index] }
  func maybeChild(_ index: Int) -> Node? { children.indices.contains(index) ? children[index] : nil }

  func append(_ other: Fragment) -> Fragment {
    if other.children.isEmpty { return self }
    if children.isEmpty { return other }
    var result = children
    Fragment.add(other.children[0], to: &result)
    result.append(contentsOf: other.children.dropFirst())
    return Fragment(joined: result)
  }
  func cut(_ from: Int, _ to: Int? = nil) -> Fragment {
    let to = to ?? size
    if from == 0 && to == size { return self }
    var result: [Node] = []
    var position = 0
    for child in children where position < to {
      let end = position + child.nodeSize
      if end > from {
        if position < from || end > to {
          result.append(
            child.isText
              ? child.cut(max(0, from - position), min(child.nodeSize, to - position))
              : child.cut(max(0, from - position - 1), min(child.content.size, to - position - 1)))
        } else {
          result.append(child)
        }
      }
      position = end
    }
    return Fragment(joined: result)
  }
  func cutByIndex(_ from: Int, _ to: Int? = nil) -> Fragment {
    let to = to ?? children.count
    if from >= to { return .empty }
    return from == 0 && to == children.count ? self : Fragment(joined: Array(children[from..<to]))
  }
  func replaceChild(_ index: Int, _ node: Node) -> Fragment {
    if children[index] === node { return self }
    var result = children
    result[index] = node
    return Fragment(joined: result)
  }
  /// The child at or before a position, and where that child starts.
  func findIndex(_ position: Int) -> (index: Int, offset: Int) {
    if position == 0 { return (0, 0) }
    if position == size { return (children.count, position) }
    var current = 0
    for (index, child) in children.enumerated() {
      let end = current + child.nodeSize
      if end >= position { return end == position ? (index + 1, end) : (index, current) }
      current = end
    }
    preconditionFailure("Position \(position) outside of fragment")
  }

  /// Visits nodes that touch a range. Return false to skip a node's children.
  func nodesBetween(
    _ from: Int, _ to: Int, start: Int = 0, parent: Node?,
    _ visit: (_ node: Node, _ position: Int, _ parent: Node?, _ index: Int) -> Bool
  ) {
    var position = 0
    for (index, child) in children.enumerated() where position < to {
      let end = position + child.nodeSize
      if end > from, visit(child, start + position, parent, index), child.content.size > 0 {
        let inner = position + 1
        child.content.nodesBetween(
          max(0, from - inner), min(child.content.size, to - inner), start: start + inner, parent: child, visit)
      }
      position = end
    }
  }
}

/// An immutable piece of a note. Edits build new nodes and reuse unchanged ones.
///
/// Positions count UTF-16 units inside text and one unit for each node boundary,
/// matching both ProseMirror and `NSString`.
public final class Node: Equatable {
  public let type: NodeType
  public let attrs: Attrs
  public let content: Fragment
  public let marks: [Mark]
  public let text: String?
  public let nodeSize: Int

  init(type: NodeType, attrs: Attrs, content: Fragment, marks: [Mark]) {
    self.type = type
    self.attrs = attrs
    self.content = content
    self.marks = marks
    text = nil
    nodeSize = type.isLeaf ? 1 : content.size + 2
  }
  init(type: NodeType, text: String, marks: [Mark]) {
    self.type = type
    attrs = [:]
    content = .empty
    self.marks = marks
    self.text = text
    nodeSize = text.utf16.count
  }

  public static func == (a: Node, b: Node) -> Bool {
    a === b
      || (a.nodeSize == b.nodeSize && a.sameMarkup(b) && a.text == b.text && a.content == b.content)
  }
  func sameMarkup(_ other: Node) -> Bool { hasMarkup(other.type, other.attrs, other.marks) }
  func hasMarkup(_ type: NodeType, _ attrs: Attrs, _ marks: [Mark] = []) -> Bool {
    self.type === type && self.attrs == attrs && self.marks == marks
  }

  public var isText: Bool { text != nil }
  public var isTextblock: Bool { type.isTextblock }
  public var isInline: Bool { type.isInline }
  public var isBlock: Bool { type.isBlock }
  public var isLeaf: Bool { type.isLeaf }
  public var isAtom: Bool { type.isAtom }
  public var inlineContent: Bool { type.inlineContent }
  public var childCount: Int { content.childCount }
  public func child(_ index: Int) -> Node { content.children[index] }
  func maybeChild(_ index: Int) -> Node? { content.maybeChild(index) }
  var firstChild: Node? { content.first }
  var lastChild: Node? { content.last }
  var isSelectable: Bool { !isText && type.selectable }

  public var textContent: String {
    if let text { return text }
    if childCount == 1 { return content.child(0).textContent }
    return content.children.map(\.textContent).joined()
  }

  func copy(_ content: Fragment) -> Node { Node(type: type, attrs: attrs, content: content, marks: marks) }
  func withText(_ text: String) -> Node { Node(type: type, text: text, marks: marks) }
  func mark(_ marks: [Mark]) -> Node {
    if marks == self.marks { return self }
    if let text { return Node(type: type, text: text, marks: marks) }
    return Node(type: type, attrs: attrs, content: content, marks: marks)
  }
  func cut(_ from: Int, _ to: Int? = nil) -> Node {
    guard let text else { return copy(content.cut(from, to)) }
    let to = to ?? nodeSize
    if from == 0 && to == nodeSize { return self }
    return withText((text as NSString).substring(with: NSRange(location: from, length: to - from)))
  }

  func slice(_ from: Int, _ to: Int) -> Slice {
    if from == to { return .empty }
    let start = resolve(from), end = resolve(to)
    let depth = start.sharedDepth(to)
    let base = start.start(depth)
    return Slice(
      start.node(depth).content.cut(from - base, to - base), start.depth - depth, end.depth - depth)
  }
  public func nodeAt(_ position: Int) -> Node? {
    var node = self
    var position = position
    while true {
      let (index, offset) = node.content.findIndex(position)
      guard let child = node.maybeChild(index) else { return nil }
      if offset == position || child.isText { return child }
      position -= offset + 1
      node = child
    }
  }
  public func nodesBetween(
    _ from: Int, _ to: Int, _ visit: (_ node: Node, _ position: Int, _ parent: Node?, _ index: Int) -> Bool
  ) {
    content.nodesBetween(from, to, parent: self, visit)
  }
  public func descendants(
    _ visit: (_ node: Node, _ position: Int, _ parent: Node?, _ index: Int) -> Bool
  ) {
    nodesBetween(0, content.size, visit)
  }

  func contentMatchAt(_ index: Int) -> ContentMatch {
    guard let match = type.contentMatch.matchFragment(content, 0, index) else {
      preconditionFailure("Called contentMatchAt on a node with invalid content")
    }
    return match
  }
  /// Whether children `from..<to` can be replaced by part of a fragment.
  func canReplace(_ from: Int, _ to: Int, _ replacement: Fragment = .empty) -> Bool {
    guard let one = contentMatchAt(from).matchFragment(replacement),
      let two = one.matchFragment(content, to), two.validEnd
    else { return false }
    return replacement.children.allSatisfy { type.allowsMarks($0.marks) }
  }
  func canReplaceWith(_ from: Int, _ to: Int, _ type: NodeType, _ marks: [Mark] = []) -> Bool {
    guard self.type.allowsMarks(marks) else { return false }
    return contentMatchAt(from).matchType(type)?.matchFragment(content, to)?.validEnd ?? false
  }

  /// Throws when this node or anything inside it breaks the note format.
  public func check() throws {
    guard type.validContent(content) else {
      throw DocumentError.invalidContent("\(type.name) containing \(content.children.map(\.type.name))")
    }
    for child in content.children { try child.check() }
  }

  public func resolve(_ position: Int) -> ResolvedPos { ResolvedPos(self, position) }

  // MARK: JSON

  public convenience init(json: JSONValue, schema: Schema = .notes) throws {
    guard let name = json["type"]?.string else { throw DocumentError.invalidContent("A block has no type") }
    guard let type = schema.nodes[name] else { throw DocumentError.unknownNode(name) }
    let marks = try (json["marks"]?.array ?? []).map { mark -> Mark in
      let name = mark["type"]?.string ?? ""
      guard let type = schema.marks[name] else { throw DocumentError.unknownMark(name) }
      return type.create(mark["attrs"]?.object)
    }
    if type.isText {
      guard let text = json["text"]?.string, !text.isEmpty else {
        throw DocumentError.invalidContent("Empty text")
      }
      self.init(type: type, text: text, marks: marks)
    } else {
      let children = try (json["content"]?.array ?? []).map { try Node(json: $0, schema: schema) }
      self.init(
        type: type, attrs: type.attributes(json["attrs"]?.object), content: Fragment(children), marks: marks)
    }
  }

  public var json: JSONValue {
    var object: [String: JSONValue] = ["type": .string(type.name)]
    if !attrs.isEmpty { object["attrs"] = .object(attrs) }
    if content.childCount > 0 { object["content"] = .array(content.children.map(\.json)) }
    if !marks.isEmpty { object["marks"] = .array(marks.map(\.json)) }
    if let text { object["text"] = .string(text) }
    return .object(object)
  }
}

/// A piece cut out of a note. Open depths count the nodes that were cut through at each side.
public struct Slice: Equatable {
  public let content: Fragment
  let openStart: Int
  let openEnd: Int
  public static let empty = Slice(.empty, 0, 0)

  init(_ content: Fragment, _ openStart: Int, _ openEnd: Int) {
    self.content = content
    self.openStart = openStart
    self.openEnd = openEnd
  }
  var size: Int { content.size - openStart - openEnd }

  func insertAt(_ position: Int, _ fragment: Fragment) -> Slice? {
    Slice.insert(content, position + openStart, fragment, openStart + 1, openEnd + 1, nil)
      .map { Slice($0, openStart, openEnd) }
  }
  func removeBetween(_ from: Int, _ to: Int) throws -> Slice {
    Slice(try Slice.remove(content, from + openStart, to + openStart), openStart, openEnd)
  }

  private static func remove(_ content: Fragment, _ from: Int, _ to: Int) throws -> Fragment {
    let (index, offset) = content.findIndex(from)
    let (indexTo, offsetTo) = content.findIndex(to)
    let child = content.maybeChild(index)
    if offset == from || child?.isText == true {
      guard offsetTo == to || content.child(indexTo).isText else {
        throw DocumentError.invalidReplacement("Removing non-flat range")
      }
      return content.cut(0, from).append(content.cut(to))
    }
    guard index == indexTo, let child else {
      throw DocumentError.invalidReplacement("Removing non-flat range")
    }
    return content.replaceChild(
      index, child.copy(try remove(child.content, from - offset - 1, to - offset - 1)))
  }
  private static func insert(
    _ content: Fragment, _ distance: Int, _ insert: Fragment, _ openStart: Int, _ openEnd: Int,
    _ parent: Node?
  ) -> Fragment? {
    let (index, offset) = content.findIndex(distance)
    let child = content.maybeChild(index)
    if offset == distance || child?.isText == true {
      if let parent, openStart <= 0, openEnd <= 0, !parent.canReplace(index, index, insert) { return nil }
      return content.cut(0, distance).append(insert).append(content.cut(distance))
    }
    guard let child,
      let inner = Slice.insert(
        child.content, distance - offset - 1, insert, index == 0 ? openStart - 1 : 0,
        index == content.childCount - 1 ? openEnd - 1 : 0, child)
    else { return nil }
    return content.replaceChild(index, child.copy(inner))
  }
}
