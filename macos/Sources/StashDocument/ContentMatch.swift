/// One state of a node type's content rule, e.g. `paragraph block*`.
public final class ContentMatch {
  var next: [(type: NodeType, next: ContentMatch)] = []
  let validEnd: Bool
  private var wrapCache: [ObjectIdentifier: [NodeType]?] = [:]

  init(validEnd: Bool) { self.validEnd = validEnd }

  func matchType(_ type: NodeType) -> ContentMatch? {
    for edge in next where edge.type === type { return edge.next }
    return nil
  }

  func matchFragment(_ fragment: Fragment, _ start: Int = 0, _ end: Int? = nil) -> ContentMatch? {
    var current: ContentMatch? = self
    var index = start
    let end = end ?? fragment.childCount
    while index < end, let match = current {
      current = match.matchType(fragment.child(index).type)
      index += 1
    }
    return current
  }

  var inlineContent: Bool { next.first?.type.isInline ?? false }
  /// The first node type that can be created here without extra information.
  var defaultType: NodeType? { next.first { !$0.type.isText }?.type }
  var defaultTextblock: NodeType? { next.first { $0.type.isTextblock }?.type }

  func compatible(_ other: ContentMatch) -> Bool {
    next.contains { mine in other.next.contains { $0.type === mine.type } }
  }

  /// Nodes to insert before `after` so that it fits here.
  func fillBefore(_ after: Fragment, toEnd: Bool = false, startIndex: Int = 0) -> Fragment? {
    var seen: [ContentMatch] = [self]
    func search(_ match: ContentMatch, _ types: [NodeType]) -> Fragment? {
      if let finished = match.matchFragment(after, startIndex), !toEnd || finished.validEnd {
        return Fragment(types.map { $0.createAndFill()! })
      }
      for (type, next) in match.next where !type.isText && !seen.contains(where: { $0 === next }) {
        seen.append(next)
        if let found = search(next, types + [type]) { return found }
      }
      return nil
    }
    return search(self, [])
  }

  /// Node types that would allow `target` to appear here when wrapped around it.
  func findWrapping(_ target: NodeType) -> [NodeType]? {
    if let cached = wrapCache[ObjectIdentifier(target)] { return cached }
    let computed = computeWrapping(target)
    wrapCache[ObjectIdentifier(target)] = .some(computed)
    return computed
  }

  private func computeWrapping(_ target: NodeType) -> [NodeType]? {
    var seen = Set<String>()
    var active: [(match: ContentMatch, path: [NodeType])] = [(self, [])]
    var index = 0
    while index < active.count {
      let (match, path) = active[index]
      index += 1
      if match.matchType(target) != nil { return path }
      for (type, next) in match.next
      where !type.isLeaf && !seen.contains(type.name) && (path.isEmpty || next.validEnd) {
        active.append((type.contentMatch, path + [type]))
        seen.insert(type.name)
      }
    }
    return nil
  }

  // MARK: Compiling a content rule

  private indirect enum Expression {
    case choice([Expression]), sequence([Expression])
    case plus(Expression), star(Expression), optional(Expression)
    case name(NodeType)
  }
  private struct Edge { var term: NodeType?; var to: Int? }

  static func parse(_ rule: String, types: [NodeType]) throws -> ContentMatch {
    var tokens: [String] = []
    for character in rule {
      if character.isLetter || character.isNumber || character == "_" {
        if let last = tokens.last, last.last!.isLetter || last.last!.isNumber || last.last == "_" {
          tokens[tokens.count - 1].append(character)
        } else {
          tokens.append(String(character))
        }
      } else {
        // A space ends a word and is dropped below.
        tokens.append(String(character))
      }
    }
    tokens.removeAll { $0 == " " }
    if tokens.isEmpty { return ContentMatch(validEnd: true) }

    var position = 0
    func eat(_ token: String) -> Bool {
      guard position < tokens.count, tokens[position] == token else { return false }
      position += 1
      return true
    }
    func parseChoice() throws -> Expression {
      var parts = [try parseSequence()]
      while eat("|") { parts.append(try parseSequence()) }
      return parts.count == 1 ? parts[0] : .choice(parts)
    }
    func parseSequence() throws -> Expression {
      var parts: [Expression] = []
      repeat { parts.append(try parseSuffix()) } while position < tokens.count
        && tokens[position] != ")" && tokens[position] != "|"
      return parts.count == 1 ? parts[0] : .sequence(parts)
    }
    func parseSuffix() throws -> Expression {
      var expression = try parseAtom()
      while true {
        if eat("+") { expression = .plus(expression) }
        else if eat("*") { expression = .star(expression) }
        else if eat("?") { expression = .optional(expression) }
        else { return expression }
      }
    }
    func parseAtom() throws -> Expression {
      if eat("(") {
        let expression = try parseChoice()
        guard eat(")") else { throw DocumentError.invalidSchema("Missing ) in \(rule)") }
        return expression
      }
      guard position < tokens.count else { throw DocumentError.invalidSchema(rule) }
      let name = tokens[position]
      position += 1
      let matches = types.first { $0.name == name }.map { [$0] } ?? types.filter { $0.groups.contains(name) }
      guard !matches.isEmpty else { throw DocumentError.invalidSchema("No node named \(name)") }
      return matches.count == 1 ? .name(matches[0]) : .choice(matches.map(Expression.name))
    }
    let expression = try parseChoice()
    guard position == tokens.count else { throw DocumentError.invalidSchema(rule) }
    return dfa(nfa(expression))
  }

  private static func nfa(_ expression: Expression) -> [[Edge]] {
    var states: [[Edge]] = [[]]
    typealias Reference = (state: Int, edge: Int)
    func node() -> Int { states.append([]); return states.count - 1 }
    func edge(_ from: Int, _ to: Int? = nil, _ term: NodeType? = nil) -> Reference {
      states[from].append(Edge(term: term, to: to))
      return (from, states[from].count - 1)
    }
    func connect(_ edges: [Reference], _ to: Int) {
      for edge in edges { states[edge.state][edge.edge].to = to }
    }
    func compile(_ expression: Expression, _ from: Int) -> [Reference] {
      switch expression {
      case .choice(let parts): return parts.flatMap { compile($0, from) }
      case .sequence(let parts):
        var from = from
        for part in parts.dropLast() {
          let next = compile(part, from)
          from = node()
          connect(next, from)
        }
        return compile(parts.last!, from)
      case .star(let inner):
        let loop = node()
        _ = edge(from, loop)
        connect(compile(inner, loop), loop)
        return [edge(loop)]
      case .plus(let inner):
        let loop = node()
        connect(compile(inner, from), loop)
        connect(compile(inner, loop), loop)
        return [edge(loop)]
      case .optional(let inner): return [edge(from)] + compile(inner, from)
      case .name(let type): return [edge(from, nil, type)]
      }
    }
    let end = compile(expression, 0)
    connect(end, node())
    return states
  }

  private static func dfa(_ nfa: [[Edge]]) -> ContentMatch {
    func reachable(_ start: Int) -> [Int] {
      var result: [Int] = []
      func scan(_ node: Int) {
        let edges = nfa[node]
        if edges.count == 1, edges[0].term == nil { return scan(edges[0].to!) }
        result.append(node)
        for edge in edges where edge.term == nil && !result.contains(edge.to!) { scan(edge.to!) }
      }
      scan(start)
      return result.sorted(by: >)
    }
    var labeled: [[Int]: ContentMatch] = [:]
    func explore(_ states: [Int]) -> ContentMatch {
      var out: [(type: NodeType, states: [Int])] = []
      for node in states {
        for edge in nfa[node] {
          guard let term = edge.term else { continue }
          for target in reachable(edge.to!) {
            if let index = out.firstIndex(where: { $0.type === term }) {
              if !out[index].states.contains(target) { out[index].states.append(target) }
            } else {
              out.append((term, [target]))
            }
          }
        }
      }
      let state = ContentMatch(validEnd: states.contains(nfa.count - 1))
      labeled[states] = state
      for item in out {
        let states = item.states.sorted(by: >)
        state.next.append((item.type, labeled[states] ?? explore(states)))
      }
      return state
    }
    return explore(reachable(0))
  }
}
