import AppKit
import Combine
import StashDocument
import StashEditor
import StashModel
import SwiftUI
import UniformTypeIdentifiers

enum BlockFormat: String, CaseIterable, Identifiable {
  case heading, bullet, number, task, quote
  var id: Self { self }
  var title: String {
    switch self {
    case .heading: "Heading"
    case .bullet: "Bullets"
    case .number: "Numbers"
    case .task: "Checklist"
    case .quote: "Quote"
    }
  }
  var symbol: String {
    switch self {
    case .heading: "heading-2"
    case .bullet: "list"
    case .number: "list-ordered"
    case .task: "list-checks"
    case .quote: "quote"
    }
  }
}

/// A note that is being edited. It keeps its place and undo steps while its tab is open.
@MainActor @Observable
final class OpenNote: Identifiable {
  let id: String
  @ObservationIgnored let view: NoteTextView
  @ObservationIgnored let scroll = NSScrollView()
  @ObservationIgnored private var viewportChanges: AnyCancellable?
  var title: String { didSet { if title != oldValue { changed() } } }
  private(set) var active: Set<BlockFormat> = []
  private(set) var canUndo = false
  private(set) var canRedo = false
  private(set) var isInTable = false
  private(set) var error: String?
  @ObservationIgnored var focusesTitle = false
  /// Whether typing goes here as soon as the note is on screen.
  @ObservationIgnored var takesFocus = true

  /// Called once typing pauses. Lists and counts wait for this, so they never slow typing down.
  @ObservationIgnored var onSettle: ((OpenNote) -> Void)?
  /// Called on every change, so that saving doesn't have to wait for a pause.
  @ObservationIgnored var onEdit: (() -> Void)?
  @ObservationIgnored private var settling: Task<Void, Never>?
  /// The note when typing last paused, for what is shown about it elsewhere.
  private(set) var settledDoc: Node
  /// Shared by the header and info pane, including across unrelated library updates.
  private(set) var counts: (words: Int, characters: Int)
  /// True while typing, and for a moment after. The toolbar steps back meanwhile.
  private(set) var isTyping = false
  @ObservationIgnored private var typedDoc: Node
  @ObservationIgnored private var typing: Task<Void, Never>?
  static let pause = Duration.milliseconds(600)

  /// Set while something is looked for in the note.
  private(set) var finder: Finder?
  var dictation: Dictation?
  // Links to other notes and tags, see LinkPicker.swift.
  @ObservationIgnored var linkOptions: ((String) -> [LinkPicker.Option])?
  @ObservationIgnored var tagOptions: ((String) -> [LinkPicker.Option])?
  /// Makes a note to link to and returns its ID.
  @ObservationIgnored var createLinked: ((String) -> String)?
  @ObservationIgnored weak var writingApp: AppModel?
  @ObservationIgnored var handle: BlockHandle?
  @ObservationIgnored var selectionBar: NSHostingView<SelectionBar>?
  @ObservationIgnored var writingPanel: NSPopover?
  @ObservationIgnored var picker: LinkPicker?
  @ObservationIgnored var linkList: NSHostingView<LinkList>?
  @ObservationIgnored var dismissedLink: Int?

  convenience init(id: String, title: String, doc: Node) throws { self.init(id: id, title: title, try NoteEditor(doc)) }
  /// The same note in the look that was chosen since. It keeps its undo steps.
  convenience init(again old: OpenNote) {
    self.init(id: old.id, title: old.title, old.view.editor)
    dictation = old.dictation
    if !old.view.folds.ranges.isEmpty { view.restoreFolds(Set(old.view.folds.ranges.keys)) }
    takePlace(of: old)
    refresh()
  }
  private init(id: String, title: String, _ editor: NoteEditor) {
    self.id = id
    self.title = title
    view = NoteTextView(editor)
    settledDoc = editor.state.doc
    counts = editor.state.doc.readingCounts
    typedDoc = editor.state.doc
    scroll.hasVerticalScroller = true
    scroll.useStashScrollbars()
    scroll.backgroundColor = Theme.background
    scroll.automaticallyAdjustsContentInsets = false
    view.toolbarInset = WritingDock.inset
    scroll.documentView = view
    // Wait for TextKit to wrap lines at the new width before measuring their positions.
    scroll.contentView.postsBoundsChangedNotifications = true
    viewportChanges = NotificationCenter.default.publisher(for: NSView.boundsDidChangeNotification, object: scroll.contentView)
      .sink { [weak self] _ in
        guard let self, self.picker != nil || !self.view.editor.state.selection.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          if let picker = self.picker, let host = self.linkList { self.placeLinks(host, picker, afterScroll: true) }
          if !self.view.editor.state.selection.isEmpty { self.updateSelectionBar(repositionOnly: true) }
        }
      }
    view.titleField.stringValue = title
    view.onTitleChange = { [weak self] in self?.title = $0 }
    view.onBlockHover = { [weak self] in self?.hoverBlock($0) }
    view.onUpdate = { [weak self] in self?.refresh() }
    view.onError = { [weak self] in self?.error = $0 }
  }

  /// The note with every kind of content, used for the sample library and the tests.
  static func sample() -> OpenNote {
    let note = sampleNote()
    do { return try OpenNote(id: note.id, title: note.title, doc: note.content!) } catch {
      fatalError("The bundled sample note is damaged: \(error)")
    }
  }
  static func sampleNote(updated: Date = Date()) -> Note {
    do {
      let url = Bundle.module.url(forResource: "sample", withExtension: "json")!
      return Note(
        id: "harbour", title: "Harbour weekend", notebookIDs: ["personal"],
        content: try Node(json: JSONValue(data: Data(contentsOf: url))), updated: updated)
    } catch {
      fatalError("The bundled sample note is damaged: \(error)")
    }
  }

  var doc: Node { view.editor.state.doc }
  func focus() {
    if focusesTitle {
      focusesTitle = false
      view.window?.makeFirstResponder(view.titleField)
    } else {
      view.focus()
    }
  }

  func apply(_ format: BlockFormat) {
    view.perform { edit in
      switch format {
      case .heading: try edit.toggleHeading(2)
      case .quote: try edit.toggleQuote()
      default: try edit.toggleListKind(ListKind(rawValue: format.rawValue)!)
      }
    }
    view.focus()
  }
  func insertTable() {
    view.perform { try $0.insertTable(rows: 3, columns: 3, headerRow: true) }
    view.focus()
  }
  func insertDivider() {
    view.perform { try $0.insertDivider() }
    view.focus()
  }
  func chooseImages(replacing query: WritingQuery? = nil) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = true
    panel.prompt = "Insert"
    panel.begin { [view] response in
      if response == .OK { view.insertImages(from: panel.urls, replacing: query) }
    }
  }
  func run(_ command: TableCommand) {
    view.perform(command.run)
    view.focus()
  }
  func setCellColor(_ color: CellColor?) {
    view.perform { try $0.setCellColor(color?.rawValue) }
    view.focus()
  }
  func dismissError() { error = nil }
  func jump(to heading: Node.Heading) {
    // The headings are from the last pause, so look where this one is now.
    let now = doc.outline, same = now.filter { $0.title == heading.title }
    guard let place = same.min(by: { abs($0.position - heading.position) < abs($1.position - heading.position) }) else { return }
    view.reveal(place.position, atTop: true)
    view.editor.placeCursor(near: place.position)
    view.focus()
    view.reveal(place.position, atTop: true)
  }
  /// An edit like any other, which can be undone.
  func replace(title: String, content: Node) throws {
    view.editor.closeUndoGroup()
    try view.editor.perform { try $0.replaceAll(with: content) }
    view.editor.closeUndoGroup()
    view.setTitle(title)
  }
  func find(replacing: Bool = false) {
    let selected = view.editor.state.selection
    if finder == nil { finder = Finder(view) }
    guard let finder else { return }
    if replacing { finder.replaces = true }
    // A few selected words are what to look for.
    if !selected.isEmpty, selected.kind == .text, selected.start.parent === selected.end.parent, selected.to - selected.from <= 100 {
      let text = selected.start.parent.textContent as NSString, start = selected.start.parentOffset
      if selected.start.parent.content.children.allSatisfy(\.isText) {
        finder.query = text.substring(with: NSRange(location: start, length: selected.to - selected.from))
      }
    }
    finder.focus()
  }
  func endFind() {
    finder?.end()
    finder = nil
    view.focus()
  }
  /// Continues where another version of the same note was.
  func takePlace(of old: OpenNote) {
    let responder = old.view.window?.firstResponder as? NSView
    takesFocus = responder?.isDescendant(of: old.view) == true
    if view.editor !== old.view.editor { view.editor.placeCursor(near: old.view.editor.state.selection.head) }
    let place = old.scroll.contentView.bounds.origin
    old.closeLinks()
    if let finder = old.finder {
      find(replacing: finder.replaces)
      self.finder?.replacement = finder.replacement
      self.finder?.query = finder.query
    }
    // The text has its height once it is laid out in the window.
    DispatchQueue.main.async { [scroll, view] in
      scroll.layoutSubtreeIfNeeded()
      if let manager = view.textLayoutManager { manager.ensureLayout(for: manager.documentRange) }
      view.scroll(place)
      scroll.reflectScrolledClipView(scroll.contentView)
    }
  }

  // MARK: Settling

  /// What was typed and isn't handed over yet.
  var draft: (title: String, content: Node)? { settling == nil ? nil : (title, doc) }

  private func changed() {
    onEdit?()
    settling?.cancel()
    settling = Task { [weak self] in
      try? await Task.sleep(for: Self.pause)
      if !Task.isCancelled { self?.settle() }
    }
  }
  /// Hands over what was typed now, for example before the note closes.
  func settle() {
    guard settling != nil else { return }
    settling?.cancel()
    settling = nil
    if settledDoc !== doc {
      settledDoc = doc
      counts = doc.readingCounts
    }
    if !view.folds.ranges.isEmpty { view.onFoldsChanged?() }
    onSettle?(self)
  }

  /// Forgets what isn't handed over, because another version takes its place.
  func discard() {
    settling?.cancel()
    settling = nil
  }

  private func refresh() {
    let edit = view.editor.state.transaction
    var active = Set<BlockFormat>()
    if edit.isActive("heading") { active.insert(.heading) }
    if edit.isActive("blockquote") { active.insert(.quote) }
    if let kind = view.editor.state.listKind { active.insert(BlockFormat(rawValue: kind.rawValue)!) }
    // Only publish real changes, so typing does not redraw the toolbar.
    if active != self.active { self.active = active }
    if isInTable != edit.isInTable { isInTable = edit.isInTable }
    if canUndo != view.editor.canUndo { canUndo = view.editor.canUndo }
    if canRedo != view.editor.canRedo { canRedo = view.editor.canRedo }
    let edited = doc !== typedDoc
    if edited { changed() }
    updateLinks(typed: edited)
    updateSelectionBar()
    if edited {
      handle?.removeFromSuperview()
      handle = nil
      typedDoc = doc
      typed()
    }
  }
  private func typed() {
    if !isTyping { isTyping = true }
    typing?.cancel()
    typing = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1.2))
      if !Task.isCancelled { self?.isTyping = false }
    }
  }
}
