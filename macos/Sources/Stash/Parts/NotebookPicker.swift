import AppKit
import StashModel
import SwiftUI

/// A snapshot of the allowed destinations, in the same order as the notebook strip.
@MainActor
struct NotebookOptions {
  struct Row {
    let book: Notebook?
    var id: String? { book?.id }
    var emptyTitle = "No notebook"
    var title: String { book?.name ?? emptyTitle }
    var path = ""
    var depth = 0
    var hasChildren = false
    var last = false
  }

  let rows: [Row]
  let current: String?
  let choose: (String?) -> Void

  init(_ library: Library, current: String?, linked: Bool? = nil, emptyTitle: String = "No notebook", choose: @escaping (String?) -> Void) {
    self.current = current
    self.choose = choose
    let books = library.notebooksInOrder(linked: linked)
    var result = linked == true ? [] : [Row(book: nil, emptyTitle: emptyTitle)]
    var parents: [String] = []
    var lastChild: [String: Int] = [:]
    for (book, depth) in books {
      if parents.count > depth { parents.removeLast(parents.count - depth) }
      if depth > 0, let parent = book.parentID { lastChild[parent] = result.count }
      if let i = result.indices.last, result[i].depth < depth { result[i].hasChildren = true }
      result.append(Row(book: book, path: parents.joined(separator: " › "), depth: depth))
      parents.append(book.name)
    }
    for index in lastChild.values { result[index].last = true }
    rows = result
  }

  func visible(_ query: String, collapsed: Set<String>) -> [Row] {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    if !words.isEmpty {
      return rows.filter { row in
        row.book != nil && words.allSatisfy { row.title.localizedStandardContains($0) || row.path.localizedStandardContains($0) }
      }
    }
    guard !collapsed.isEmpty else { return rows }
    var hiddenBelow: Int?
    return rows.filter { row in
      if let hiddenBelow, row.depth > hiddenBelow { return false }
      hiddenBelow = row.id.map(collapsed.contains) == true ? row.depth : nil
      return true
    }
  }

  /// Keep the system context menu native. Open the same picker once it dismisses.
  func showFromContextMenu() {
    guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else { return }
    let mouse = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    let point = view.bounds.contains(mouse) ? mouse : NSPoint(x: view.bounds.midX, y: view.bounds.midY)
    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = NSHostingController(rootView: NotebookPicker(options: self) { [weak popover] in
      popover?.close()
    })
    popover.show(relativeTo: NSRect(origin: point, size: CGSize(width: 1, height: 1)), of: view, preferredEdge: .maxY)
  }
}

struct NotebookDropdown<Label: View>: View {
  let options: () -> NotebookOptions
  @ViewBuilder let label: Label
  @State private var open = false

  var body: some View {
    Button { open.toggle() } label: { label }
      .buttonStyle(.stashPlain)
      .popover(isPresented: $open, arrowEdge: .bottom) {
        NotebookPicker(options: options()) { open = false }
          .dropdownPresentation()
      }
  }
}

struct NotebookPicker: View {
  let options: NotebookOptions
  var back: (() -> Void)?
  let close: () -> Void
  @State private var collapsed: Set<String> = []
  @State private var query = ""
  @State private var highlight: Int?
  private let height = DropdownList.rowHeight
  private var searching: Bool { !query.isEmpty }
  private var filtering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

  var body: some View {
    let rows = options.visible(query, collapsed: collapsed)
    let current = rows.firstIndex { $0.id == options.current }
    let separator = rows.count > 1 && rows.first?.book == nil
    VStack(spacing: 0) {
      if let back, !searching {
        Button(action: back) {
          MenuRowLabel {
            Icon("chevron-left", size: IconSize.compact)
            Text("Back").font(DropdownList.rowFont)
            Spacer(minLength: 0)
          }
        }
        .buttonStyle(.menuRow()).focusable(false).padding(.horizontal, DropdownList.inset)
        Divider().padding(.horizontal, DropdownList.inset + DropdownList.rowInset).frame(height: DropdownList.dividerHeight)
      }
      // Keep the field connected to the input method from the very first keystroke.
      PickerSearchField(text: $query, placeholder: "Find a notebook") { key, _ in
        handle(key, rows: rows, current: current)
      }
      .padding(.bottom, DropdownList.inset)
      .frame(height: searching ? PickerSearchField.height + DropdownList.inset : 0, alignment: .top)
      .clipped().allowsHitTesting(searching)
      if rows.isEmpty {
        Text("No matching notebooks").font(InterfaceType.message).foregroundStyle(Color.secondaryInk).frame(height: 52)
      } else {
        ScrollViewReader { proxy in
          StashScrollView(rowInset: DropdownList.inset) {
            LazyVStack(spacing: 0) {
              ForEach(rows.indices, id: \.self) { index in
                VStack(spacing: 0) {
                  entry(rows[index], index: index)
                  if index == 0 && separator { Divider().padding(.horizontal, DropdownList.rowInset).frame(height: DropdownList.dividerHeight) }
                }
                .id(index)
              }
            }
          }
          .scrollBounceBehavior(.basedOnSize)
          .frame(height: CGFloat(min(10, rows.count)) * height + (separator ? DropdownList.dividerHeight : 0))
          .onChange(of: query, initial: true) { proxy.scrollTo(filtering ? 0 : current ?? 0, anchor: .center) }
          .onChange(of: highlight) { if let highlight { proxy.scrollTo(highlight) } }
        }
      }
    }
    .onChange(of: query) { highlight = filtering && !rows.isEmpty ? 0 : nil }
    .padding(.vertical, DropdownList.inset).frame(width: 282)
    .background(Color.raised, in: .rect(cornerRadius: DropdownList.radius))
    .overlay(RoundedRectangle(cornerRadius: DropdownList.radius).strokeBorder(Color.raisedLine).allowsHitTesting(false))
    .accessibilityHint("Type to search notebooks")
  }

  private func entry(_ row: NotebookOptions.Row, index: Int) -> some View {
    let branch = row.hasChildren && !filtering
    let expanded = row.id.map { !collapsed.contains($0) } ?? false
    let depth = filtering ? 0 : min(4, row.depth)
    let inset: CGFloat = filtering ? DropdownList.rowInset : 22 + 32 * CGFloat(depth)
    return Button { select(row) } label: {
      HStack(spacing: DropdownList.gap) {
        if let book = row.book {
          Thumbnail(tint: book.tint, seed: book.id, size: 22)
        } else {
          Icon("minus", size: IconSize.compact).frame(width: 22)
        }
        Text(row.title).lineLimit(1).truncationMode(.middle).layoutPriority(1)
        Spacer(minLength: 0)
        if filtering && !row.path.isEmpty {
          Text(row.path).font(InterfaceType.supporting).lineLimit(1).truncationMode(.head).foregroundStyle(Color.secondaryInk)
        }
        if row.id == options.current { MenuCheckmark() }
      }
      .font(DropdownList.rowFont(selected: row.id == options.current))
      .foregroundStyle(row.book == nil ? Color.secondaryInk : .ink)
      .padding(.leading, inset).padding(.trailing, DropdownList.rowInset).frame(height: height).contentShape(.rect)
    }
    .buttonStyle(.stashPlain).focusable(false)
    .accessibilityLabel(row.title).accessibilityValue(row.path)
    .accessibilityAddTraits(row.id == options.current ? .isSelected : [])
    .help(row.path.isEmpty ? row.title : "\(row.path) › \(row.title)")
    .overlay(alignment: .leading) {
      if depth > 0 {
        Path { line in
          let x = inset - 21
          line.move(to: CGPoint(x: x, y: 0))
          line.addLine(to: CGPoint(x: x, y: row.last ? height / 2 : height))
          line.move(to: CGPoint(x: x, y: height / 2))
          line.addLine(to: CGPoint(x: inset - (branch ? 17 : 7), y: height / 2))
        }
        .stroke(Color.line, lineWidth: 1).allowsHitTesting(false)
      }
    }
    .overlay(alignment: .leading) {
      if branch, let id = row.id {
        Button { toggle(id, index) } label: {
          Icon(expanded ? "chevron-down" : "chevron-right", size: 13)
            .foregroundStyle(Color.secondaryInk).frame(width: 21, height: 28).contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle(radius: 6, isRaised: true)).focusable(false)
        .accessibilityLabel("\(expanded ? "Collapse" : "Expand") \(row.title)")
        .padding(.leading, inset - 22)
      }
    }
    .background(highlight == index ? Color.raisedHover : .clear, in: .rect(cornerRadius: DropdownList.rowRadius))
    .onHover { over in
      if over { highlight = index } else if highlight == index { highlight = nil }
    }
  }

  private func toggle(_ id: String, _ index: Int) {
    if !collapsed.insert(id).inserted { collapsed.remove(id) }
    highlight = index
  }

  private func select(_ row: NotebookOptions.Row) {
    close()
    DispatchQueue.main.async { options.choose(row.id) }
  }

  private func handle(_ key: FieldKey, rows: [NotebookOptions.Row], current: Int?) -> Bool {
    let index = highlight ?? current
    switch key {
    case .escape:
      if searching { query = "" } else { close() }
    case .up, .down:
      guard !rows.isEmpty else { return true }
      let down = key == .down
      highlight = ((index ?? (down ? -1 : 0)) + (down ? 1 : -1) + rows.count) % rows.count
    case .submit:
      if let index, rows.indices.contains(index) { select(rows[index]) }
    case .left, .right:
      guard !searching else { return false }
      guard let index, rows.indices.contains(index), let book = rows[index].book else {
        if key == .left { back?() }
        return true
      }
      if rows[index].hasChildren && (key == .right) == collapsed.contains(book.id) {
        toggle(book.id, index)
      } else if key == .right && rows[index].hasChildren {
        highlight = index + 1
      } else if key == .left {
        if let parent = book.parentID { highlight = rows.firstIndex { $0.id == parent } } else { back?() }
      }
    default: return false
    }
    return true
  }
}
