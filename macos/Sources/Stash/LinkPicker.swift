import AppKit
import StashDocument
import StashEditor
import StashModel
import SwiftUI

/// The notes offered while `[[` and part of a title are typed, or the tags for a `#word`.
@MainActor @Observable
final class LinkPicker {
  struct Option: Identifiable {
    /// Nil makes a new note, or is a tag.
    let noteID: String?
    let title: String
    let place: String
    var tag: String?
    var isNew = false
    var id: String { noteID ?? tag ?? "" }
  }
  enum Query: Equatable {
    case note(LinkQuery), tag(TagQuery)
    var from: Int {
      switch self {
      case .note(let query): query.from
      case .tag(let query): query.from
      }
    }
  }
  let query: Query
  let options: [Option]
  var selected = 0
  var isForTags: Bool { if case .tag = query { true } else { false } }
  init(_ query: Query, _ options: [Option]) { (self.query, self.options) = (query, options) }
}

extension Library {
  /// The notes whose title has these words, the closest ones first, and last the note that could be made.
  func linkOptions(for text: String, from noteID: String) -> [LinkPicker.Option] {
    let title = text.trimmingCharacters(in: .whitespaces), search = title.lowercased()
    var ranks: [String: Int] = [:]
    for note in notes where !note.isTrashed && note.id != noteID {
      let name = note.displayTitle.lowercased()
      if search.isEmpty || name.contains(search) { ranks[note.id] = search.isEmpty || name == search ? 0 : name.hasPrefix(search) ? 1 : 2 }
    }
    let found = recentNotes.filter { ranks[$0.id] != nil }.enumerated()
      .sorted { (ranks[$0.element.id]!, $0.offset) < (ranks[$1.element.id]!, $1.offset) }
    var options = found.prefix(50).map { LinkPicker.Option(noteID: $0.element.id, title: $0.element.displayTitle, place: notebook(of: $0.element)?.name ?? "") }
    let exists = notes.contains { !$0.isTrashed && $0.title.trimmingCharacters(in: .whitespaces).lowercased() == search }
    if !title.isEmpty, !exists { options.append(.init(noteID: nil, title: title, place: "New note", isNew: true)) }
    return options
  }
  /// The tags with these letters, the closest ones first, and last the tag that could be made.
  func tagOptions(for text: String) -> [LinkPicker.Option] {
    let known = noteTags
    func rank(_ tag: String) -> Int { tag == text ? 0 : tag.hasPrefix(text) ? 1 : 2 }
    let found = known.filter { $0.contains(text) }.sorted { a, b in
      rank(a) == rank(b) ? a.localizedStandardCompare(b) == .orderedAscending : rank(a) < rank(b)
    }
    var options = found.prefix(8).map { LinkPicker.Option(noteID: nil, title: "#" + $0, place: "", tag: $0) }
    if !known.contains(text) { options.append(.init(noteID: nil, title: "#" + text, place: "New tag", tag: text, isNew: true)) }
    return options
  }
}

struct LinkList: View {
  static let width: CGFloat = 340, rowHeight: CGFloat = 36
  let picker: LinkPicker
  let choose: (Int) -> Void

  static func height(_ count: Int) -> CGFloat { min(CGFloat(max(count, 1)), 6.5) * rowHeight + 12 }
  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(spacing: 0) {
          if picker.options.isEmpty {
            Text("Type a title to create a note").font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
              .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading).padding(.horizontal, 10)
          }
          ForEach(Array(picker.options.enumerated()), id: \.element.id) { index, option in
            Button { choose(index) } label: {
              HStack(spacing: 10) {
                Text(option.isNew ? "Create “\(option.title)”" : option.title).font(.system(size: 15, weight: .medium))
                  .foregroundStyle(option.isNew ? Color.ink : option.tag.map { Color(nsColor: Theme.tag($0)) } ?? .ink)
                Spacer(minLength: 0)
                Text(option.place).font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
              }
              .lineLimit(1)
              .padding(.horizontal, 10)
              .frame(height: Self.rowHeight)
            }
            .buttonStyle(RowButtonStyle(isSelected: index == picker.selected, radius: 8, isRaised: true))
            .focusable(false)
            .accessibilityAddTraits(index == picker.selected ? .isSelected : [])
            .id(index)
          }
        }
        .padding(6)
      }
      .scrollIndicators(.automatic)
      .onChange(of: picker.selected) { scroll.scrollTo(picker.selected) }
    }
    .frame(width: Self.width, height: Self.height(picker.options.count))
    .foregroundStyle(Color.ink)
    .floating(radius: 12)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(picker.isForTags ? "Tags" : "Notes to link to")
  }
}

extension OpenNote {
  /// Shows the list under `[[` or `#` while something is typed after it.
  func updateLinks(typed: Bool) {
    let state = view.editor.state
    guard let query = state.linkQuery.map(LinkPicker.Query.note) ?? state.tagQuery.map(LinkPicker.Query.tag) else {
      dismissedLink = nil
      return closeLinks()
    }
    // Tags are only offered for typed text, because a `#word` can be meant as it is.
    if picker?.query == query { return }
    let isWanted = if case .tag = query { typed && (view.editor.isTyping || picker?.query.from == query.from) } else { typed || picker != nil }
    guard isWanted, query.from != dismissedLink else { return closeLinks() }
    let options =
      switch query {
      case .note(let query): linkOptions?(query.text)
      case .tag(let query): tagOptions?(query.tag)
      }
    guard let options else { return closeLinks() }
    let picker = LinkPicker(query, options)
    self.picker = picker
    let list = LinkList(picker: picker) { [weak self] in self?.chooseLink($0) }
    let host = linkList ?? NSHostingView(rootView: list)
    host.rootView = list
    linkList = host
    placeLinks(host, picker)
    view.onKey = { [weak self] in self?.useKey($0) ?? false }
    view.onWidthChange = { [weak self] in
      // The text has its new lines only after this layout pass.
      DispatchQueue.main.async {
        guard let self, let picker = self.picker, let host = self.linkList else { return }
        self.placeLinks(host, picker)
      }
    }
    if let option = picker.options.first {
      NSAccessibility.post(element: view, notification: .announcementRequested, userInfo: [.announcement: option.title])
    }
  }
  /// Under what is typed, or above them near the end of the page. The shadow needs room around it.
  private func placeLinks(_ host: NSView, _ picker: LinkPicker) {
    guard let line = view.rect(at: picker.query.from) else { return host.removeFromSuperview() }
    let size = NSSize(width: LinkList.width, height: LinkList.height(picker.options.count)), page = view.visibleRect
    let fitsBelow = line.maxY + 6 + size.height < page.maxY - 8
    host.frame = NSRect(
      x: max(8, min(line.minX, view.bounds.width - size.width - 8)), y: fitsBelow ? line.maxY + 6 : line.minY - 6 - size.height,
      width: size.width, height: size.height)
    // On top of tables, which are views as well.
    if view.subviews.last !== host { view.addSubview(host) }
  }
  func closeLinks() {
    guard picker != nil else { return }
    picker = nil
    linkList?.removeFromSuperview()
    (view.onKey, view.onWidthChange) = (nil, nil)
  }
  private func useKey(_ selector: Selector) -> Bool {
    guard let picker else { return false }
    let count = picker.options.count
    switch selector {
    case #selector(NSResponder.moveDown(_:)) where count > 0: picker.selected = (picker.selected + 1) % count
    case #selector(NSResponder.moveUp(_:)) where count > 0: picker.selected = (picker.selected + count - 1) % count
    case #selector(NSResponder.insertNewline(_:)) where count > 0, #selector(NSResponder.insertTab(_:)) where count > 0 && !picker.isForTags: chooseLink(picker.selected)
    case #selector(NSResponder.cancelOperation(_:)):
      dismissedLink = picker.query.from
      closeLinks()
    default: return false
    }
    return true
  }
  func chooseLink(_ index: Int) {
    guard let picker, picker.options.indices.contains(index) else { return }
    let option = picker.options[index]
    if case .tag(let query) = picker.query {
      closeLinks()
      view.chooseTag(option.tag!, for: query)
      return view.focus()
    }
    guard case .note(let query) = picker.query, let id = option.noteID ?? createLinked?(option.title) else { return }
    closeLinks()
    view.insertNoteLink(to: id, title: option.title, replacing: query)
    view.focus()
  }
  /// Starts a link where the cursor is.
  func startLink() {
    view.focus()
    guard !view.editor.state.selection.start.parent.type.code else { return NSSound.beep() }
    view.perform { edit in
      try edit.insertText("[[")
      return true
    }
  }
}
