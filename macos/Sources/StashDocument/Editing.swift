import Foundation

/// The note, the selection, and formatting chosen for the next typed text.
public struct EditorState {
  public let doc: Node
  public let selection: Selection
  public let storedMarks: [Mark]?

  public init(doc: Node, selection: Selection? = nil, storedMarks: [Mark]? = nil) {
    self.doc = doc
    self.selection = selection ?? .atStart(doc)
    self.storedMarks = storedMarks
  }
  public var schema: Schema { doc.type.schema }
  public var transaction: Transaction { Transaction(self) }
}

/// An edit in progress, including where the selection ends up.
public final class Transaction: Transform {
  private var baseSelection: Selection
  private var selectionSteps = 0
  private var marksSteps = 0
  private var marks: [Mark]?
  public private(set) var selectionSet = false
  public let original: EditorState

  init(_ state: EditorState) {
    original = state
    baseSelection = state.selection
    marks = state.storedMarks
    super.init(state.doc)
  }
  var schema: Schema { doc.type.schema }

  public var selection: Selection {
    if selectionSteps < steps.count {
      baseSelection = baseSelection.map(doc, mapping.slice(selectionSteps))
      selectionSteps = steps.count
    }
    return baseSelection
  }
  public func setSelection(_ selection: Selection) {
    baseSelection = selection
    selectionSteps = steps.count
    selectionSet = true
    marks = nil
  }
  /// Any later step discards these, as moving on does while typing.
  public internal(set) var storedMarks: [Mark]? {
    get { marksSteps == steps.count ? marks : nil }
    set {
      marks = newValue
      marksSteps = steps.count
    }
  }
  func ensureMarks(_ marks: [Mark]) {
    if (storedMarks ?? selection.start.marks()) != marks { storedMarks = marks }
  }

  public var state: EditorState {
    EditorState(doc: doc, selection: selection, storedMarks: selection.cursor == nil ? nil : storedMarks)
  }

  /// Moves the caret to the end of whatever the last step inserted.
  func selectInsertionEnd(_ firstStep: Int, _ direction: Int) {
    guard steps.count > firstStep, let step = steps.last else { return }
    switch step {
    case .addMark, .removeMark: return
    default: break
    }
    var difference = 0
    var end = 0
    for (index, range) in step.map.ranges.enumerated() {
      if index == 0 { end = range.start + difference + range.newSize }
      difference += range.newSize - range.oldSize
    }
    setSelection(.near(doc.resolve(end), direction))
  }

  func deleteSelection() throws {
    let selection = selection, count = steps.count
    if selection.kind == .cells { return try replaceCells(with: .empty) }
    let across = selection.kind == .text ? selection.start.marksAcross(selection.end) : nil
    let range = selection.wholeTables
    try deleteRange(range.lowerBound, range.upperBound)
    selectInsertionEnd(count, 1)
    if let across { ensureMarks(across) }
  }
  func replaceSelection(with node: Node, inheritMarks: Bool = true) throws {
    let selection = selection, count = steps.count
    var node = node
    if inheritMarks {
      node = node.mark(
        storedMarks
          ?? (selection.isEmpty
            ? selection.start.marks() : selection.start.marksAcross(selection.end) ?? []))
    }
    if selection.kind == .cells { return try replaceCells(with: Slice(Fragment(node), 0, 0)) }
    let range = selection.wholeTables
    try replaceRangeWith(range.lowerBound, range.upperBound, node)
    selectInsertionEnd(count, node.isInline ? -1 : 1)
  }
  public func insertText(_ text: String) throws {
    if text.isEmpty { try deleteSelection() } else { try replaceSelection(with: schema.text(text)) }
  }
}

/// Undo history. Each entry holds the steps that reverse one user action.
struct History {
  private struct Entry {
    var steps: [Step]
    let selection: (kind: Selection.Kind, anchor: Int, head: Int)
  }
  private var done: [Entry] = []
  private var undone: [Entry] = []
  private var lastTime = Date.distantPast
  private var lastRanges: [Range<Int>] = []
  private var closed = true
  static let groupDelay = 0.5
  static let limit = 200

  var canUndo: Bool { !done.isEmpty }
  var canRedo: Bool { !undone.isEmpty }
  /// Makes the next edit its own undo step.
  mutating func close() { closed = true }

  mutating func record(_ transaction: Transaction, appended: Bool, at time: Date) throws {
    guard transaction.docChanged else {
      if transaction.selectionSet && !appended { lastRanges = [] }
      return
    }
    undone = []
    let adjacent = lastRanges.contains { range in
      transaction.steps.first.map(\.map)?.ranges.contains {
        $0.start <= range.upperBound && $0.start + $0.oldSize >= range.lowerBound
      } ?? false
    }
    let startsGroup =
      closed || done.isEmpty
      || (!appended && (time.timeIntervalSince(lastTime) > Self.groupDelay || !adjacent))
    let steps = try Self.inverted(transaction)
    if startsGroup {
      done.append(Entry(steps: steps, selection: Self.bookmark(transaction.original.selection)))
      if done.count > Self.limit { done.removeFirst(done.count - Self.limit) }
    } else {
      done[done.count - 1].steps.insert(contentsOf: steps, at: 0)
    }
    closed = false
    lastTime = time
    lastRanges = Self.changedRanges(transaction)
  }

  mutating func undo(_ state: EditorState) throws -> Transaction? { try pop(state, \.done, \.undone) }
  mutating func redo(_ state: EditorState) throws -> Transaction? { try pop(state, \.undone, \.done) }

  private mutating func pop(
    _ state: EditorState, _ from: WritableKeyPath<History, [Entry]>, _ to: WritableKeyPath<History, [Entry]>
  ) throws -> Transaction? {
    guard let entry = self[keyPath: from].last else { return nil }
    let transaction = state.transaction
    for step in entry.steps { try transaction.step(step) }
    let selection = entry.selection
    let doc = transaction.doc
    transaction.setSelection(
      selection.kind == .all ? .all(doc)
        : selection.kind == .node ? .node(doc, selection.anchor)
        : selection.kind == .cells ? .exactCells(doc, selection.anchor, selection.head)
        : .text(doc, selection.anchor, selection.head))
    self[keyPath: from].removeLast()
    self[keyPath: to].append(
      Entry(steps: try Self.inverted(transaction), selection: Self.bookmark(state.selection)))
    closed = true
    return transaction
  }

  private static func bookmark(_ selection: Selection) -> (Selection.Kind, Int, Int) {
    (selection.kind, selection.anchorCell ?? selection.anchor, selection.headCell ?? selection.head)
  }
  private static func inverted(_ transaction: Transaction) throws -> [Step] {
    try zip(transaction.steps, transaction.docs).reversed().map { try $0.inverted($1) }
  }
  private static func changedRanges(_ transaction: Transaction) -> [Range<Int>] {
    var ranges: [Range<Int>] = []
    for step in transaction.steps {
      ranges = ranges.map { step.map.map($0.lowerBound, 1)..<max(step.map.map($0.lowerBound, 1), step.map.map($0.upperBound, -1)) }
      var difference = 0
      for range in step.map.ranges {
        ranges.append(range.start + difference..<range.start + difference + range.newSize)
        difference += range.newSize - range.oldSize
      }
    }
    return ranges
  }
}
