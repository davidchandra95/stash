import AppKit
import StashDocument
import StashEditor
import StashModel
import SwiftUI

/// Suggestions for note links, tags, task mentions and writing commands.
@MainActor @Observable
final class LinkPicker {
  struct Option: Identifiable {
    /// Nil makes a new note, or is a tag.
    let noteID: String?
    let title: String
    let place: String
    var tag: String?
    var isNew = false
    var taskID: String?
    var command: MenuChoice?
    var id: String { noteID ?? tag ?? taskID ?? title }
  }
  enum Query: Equatable {
    case note(LinkQuery), tag(TagQuery), writing(WritingQuery)
    var from: Int {
      switch self {
      case .note(let query): query.from
      case .tag(let query): query.from
      case .writing(let query): query.from
      }
    }
  }
  let query: Query
  var options: [Option]
  var parent: (options: [Option], index: Int)?
  var label: String {
    switch query {
    case .note: "Notes to link to"
    case .tag: "Tags"
    case .writing(let query): query.kind == .task ? "Tasks" : "Writing commands"
    }
  }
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
  func taskOptions(for text: String) -> [LinkPicker.Option] {
    let search = text.trimmingCharacters(in: .whitespaces).lowercased()
    func rank(_ task: TaskItem) -> Int {
      (task.isOpen ? 0 : 2) + (search.isEmpty || task.title.lowercased().hasPrefix(search) ? 0 : 1)
    }
    return tasks.filter { search.isEmpty || $0.title.lowercased().contains(search) }
      .sorted { rank($0) == rank($1) ? $0.created > $1.created : rank($0) < rank($1) }
      .prefix(8).map { task in
        let place = project(task.projectID)?.name ?? "Inbox"
        return LinkPicker.Option(noteID: nil, title: task.title, place: task.isCancelled ? "\(task.stage.label) · \(place)" : place, taskID: task.id)
      }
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
  let picker: LinkPicker
  let choose: (Int) -> Void
  var size: CGSize = .zero
  var rowHeight: CGFloat { picker.options.first?.command == nil ? 36 : 32 }

  var body: some View {
    ScrollViewReader { scroll in
      StashScrollView(rowInset: 6) {
        LazyVStack(spacing: 0) {
          if picker.options.isEmpty {
            Text("Type a title to create a note").font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
              .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading).padding(.horizontal, 10)
          }
          ForEach(Array(picker.options.enumerated()), id: \.element.id) { index, option in
            Button { choose(index) } label: {
              HStack(spacing: 10) {
                if let item = option.command { Icon(item.icon, size: 16).foregroundStyle(item.tint) }
                if option.taskID != nil { Icon("circle-check", size: 16) }
                Text(option.isNew ? "Create “\(option.title)”" : option.title).font(.system(size: option.command == nil ? 15 : 14, weight: .medium))
                  .foregroundStyle(option.isNew ? Color.ink : option.tag.map { Color(nsColor: Theme.tag($0)) } ?? .ink)
                Spacer(minLength: 0)
                if option.command?.children != nil { Icon("chevron-right", size: 14).foregroundStyle(Color.secondaryInk) }
                if option.command?.selected == true { Icon("check", size: 15).foregroundStyle(Color.accent) }
                if !option.place.isEmpty { Text(option.place).font(.system(size: 13)).foregroundStyle(Color.secondaryInk) }
              }
              .lineLimit(1)
              .padding(.horizontal, 10)
              .frame(height: rowHeight)
            }
            .buttonStyle(RowButtonStyle(isSelected: index == picker.selected, radius: 8, isRaised: true))
            .focusable(false)
            .accessibilityAddTraits(index == picker.selected ? .isSelected : [])
            .id(index)
          }
        }
        .padding(.vertical, 6)
      }
      .scrollIndicators(.automatic)
      .onChange(of: picker.selected) { scroll.scrollTo(picker.selected) }
    }
    .frame(width: size.width, height: size.height)
    .foregroundStyle(Color.ink)
    .floating(radius: 12)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(picker.label)
  }
}

extension OpenNote {
  /// Shows the list under `[[` or `#` while something is typed after it.
  func updateLinks(typed: Bool) {
    let state = view.editor.state
    guard let query = state.linkQuery.map(LinkPicker.Query.note) ?? state.tagQuery.map(LinkPicker.Query.tag)
      ?? state.writingQuery.map(LinkPicker.Query.writing) else {
      dismissedLink = nil
      return closeLinks()
    }
    // Tags are only offered for typed text, because a `#word` can be meant as it is.
    if picker?.query == query { return }
    let isWanted = if case .note = query { typed || picker != nil }
      else { typed && (view.editor.isTyping || picker?.query.from == query.from) }
    guard isWanted, query.from != dismissedLink else { return closeLinks() }
    let options =
      switch query {
      case .note(let query): linkOptions?(query.text)
      case .tag(let query): tagOptions?(query.tag)
      case .writing(let query) where query.kind == .task: writingApp?.library.taskOptions(for: query.text)
      case .writing(let query): WritingMenu(note: self, query: query).matching(query.text).map(LinkPicker.Option.init)
      }
    guard let options else { return closeLinks() }
    if case .writing = query, options.isEmpty { return closeLinks() }
    let picker = LinkPicker(query, options)
    self.picker = picker
    let list = LinkList(picker: picker, choose: { [weak self] in self?.chooseLink($0) })
    let host = linkList ?? NSHostingView(rootView: list)
    host.sizingOptions = []
    host.rootView = list
    linkList = host
    placeLinks(host, picker)
    view.onKey = { [weak self] in self?.useKey($0) ?? false }
    if let option = picker.options.first {
      NSAccessibility.post(element: view, notification: .announcementRequested, userInfo: [.announcement: option.title])
    }
  }
  /// Above or below the trigger, leaving room for the dock and the menu shadow.
  func placeLinks(_ host: NSHostingView<LinkList>, _ picker: LinkPicker, afterScroll: Bool = false) {
    // Before the first layout the keyboard can already accept a suggestion.
    guard let line = view.rect(at: picker.query.from) else { return host.removeFromSuperview() }
    // TextKit may scroll to the caret just after an edit. Only dismiss once scrolling settles.
    if afterScroll && (line.maxY <= view.visibleRect.minY || line.minY >= view.visibleRect.maxY) { return closeLinks() }
    let page = view.writingRect
    let commands = picker.options.first?.command != nil
    let width = max(1, min(commands ? 246 : 340, page.width - 16))
    let row = host.rootView.rowHeight
    let below = page.maxY - line.maxY - 14, above = line.minY - page.minY - 14
    let desired = CGFloat(min(max(1, picker.options.count), commands ? 8 : 6)) * row + 12
    let fitsBelow = desired <= below || below >= above
    let rows = max(1, floor(((fitsBelow ? below : above) - 12) / row))
    let size = NSSize(width: width, height: min(desired, rows * row + 12))
    if host.rootView.size != size { host.rootView.size = size }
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
    linkList = nil
    view.onKey = nil
  }
  private func useKey(_ selector: Selector) -> Bool {
    guard let picker else { return false }
    let count = picker.options.count
    switch selector {
    case #selector(NSResponder.moveDown(_:)) where count > 0: picker.selected = (picker.selected + 1) % count
    case #selector(NSResponder.moveUp(_:)) where count > 0: picker.selected = (picker.selected + count - 1) % count
    case #selector(NSResponder.insertNewline(_:)) where count > 0, #selector(NSResponder.insertTab(_:)) where count > 0 && !picker.isForTags: chooseLink(picker.selected)
    case #selector(NSResponder.moveRight(_:)) where count > 0 && picker.options[picker.selected].command?.children != nil:
      chooseLink(picker.selected)
    case #selector(NSResponder.moveLeft(_:)) where picker.parent != nil, #selector(NSResponder.cancelOperation(_:)) where picker.parent != nil:
      backToCommands(picker)
    case #selector(NSResponder.cancelOperation(_:)):
      dismissedLink = picker.query.from
      closeLinks()
    default: return false
    }
    return true
  }
  private func backToCommands(_ picker: LinkPicker) {
    guard let parent = picker.parent, let host = linkList else { return }
    picker.options = parent.options
    picker.selected = parent.index
    picker.parent = nil
    placeLinks(host, picker)
  }
  func chooseLink(_ index: Int) {
    guard let picker, picker.options.indices.contains(index) else { return }
    let option = picker.options[index]
    if case .writing(let query) = picker.query {
      guard query == view.editor.state.writingQuery else { return closeLinks() }
      if let children = option.command?.children, let host = linkList {
        picker.parent = (picker.options, index)
        let back = MenuChoice(option.title, "chevron-left") {}
        picker.options = ([back] + children()).map(LinkPicker.Option.init)
        picker.selected = 1
        placeLinks(host, picker)
      } else if let item = option.command {
        if picker.parent != nil && index == 0 { return backToCommands(picker) }
        dismissedLink = query.from
        closeLinks()
        item.action()
      } else if let id = option.taskID, let task = writingApp?.library.task(id) {
        runWriting(query) { edit in
          guard try edit.insertTaskLink(to: id, title: task.title) else { return false }
          try edit.insertText(" ")
          return true
        }
      }
      return
    }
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

extension LinkPicker.Option {
  init(_ item: MenuChoice) {
    // A live menu belongs to its note. Keep only the leaf actions, which capture the note weakly.
    var choice = item
    if let children = item.children?() { choice.children = { children } }
    self.init(noteID: nil, title: choice.title, place: "", command: choice)
  }
}
