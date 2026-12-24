import StashModel
import SwiftUI

extension AppModel {
  func tint(of note: Note) -> Tint { library.notebook(of: note)?.tint ?? .grey }
}

private struct NoteSelection: Equatable {
  let scope: NoteScope
  let covers: Bool
}

struct NotesScreen: View {
  let app: AppModel

  var body: some View {
    @Bindable var app = app
    let notes = app.library.notes(in: app.scope, filter: app.noteFilter, sort: app.noteSort)
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: Spacing.pageActions) {
          scopeTitle
          Spacer(minLength: 0)
          if case .notebook(let id) = app.scope, let notebook = app.library.notebook(id) {
            Dropdown(width: 274) { NotebookActions(app: app, notebook: notebook).choices } label: {
              ToolbarIcon(symbol: "ellipsis")
            }
            .fixedSize().help("More for “\(notebook.name)”").accessibilityLabel("More for \(notebook.name)")
          }
          Dropdown {
            NoteSort.allCases.map { sort in
              MenuChoice(sort.label, sort == .edited ? "clock" : sort == .title ? "type" : "pin", selected: sort == app.noteSort) {
                app.noteSort = sort
              }
            }
          } label: {
            MenuPill(title: app.noteSort.label, symbol: "arrow-up-down")
          }
          .fixedSize()
          .accessibilityLabel("Sort by \(app.noteSort.label)")
          Tabs("Layout", selection: $app.showsCovers, [
            .init(value: true, title: "Covers", symbol: "layout-grid"), .init(value: false, title: "List", symbol: "list"),
          ])
        }
        .notebookPopover(app, draft: $app.editedNotebook, editing: true)
        .padding(.bottom, 18)
        NotebookStrip(app: app)
        if case .notebook(let id) = app.scope, let book = app.library.notebook(id),
          let root = app.storage?.roots.first(where: { $0.id == book.rootID }) {
          HStack(spacing: 8) {
            Icon(root.error == nil ? "link" : "triangle-alert", size: 14)
            Text(root.error ?? app.folderURL(book)?.path ?? root.path).lineLimit(1).truncationMode(.middle)
            if root.error != nil { Button("Locate…") { app.chooseFolder(replacing: root.id) } }
            Button { app.folderTask { try await $0.refreshFolder(root.id) } } label: { Icon("refresh-cw", size: 14) }
              .help("Refresh folder").accessibilityLabel("Refresh folder")
          }
          .font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).buttonStyle(.stashPlain).padding(.top, 12)
        }
        HStack(spacing: 8) {
          NoteFilters(app: app)
          Spacer(minLength: 0)
          Text("\(notes.count) \(notes.count == 1 ? "note" : "notes")")
            .font(.interface(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk).monospacedDigit().fixedSize()
        }
        .padding(.top, 18).padding(.bottom, 22)
        VStack(alignment: .leading, spacing: 0) {
          if notes.isEmpty {
            empty
          } else if app.showsCovers {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 208, maximum: 320), spacing: 20, alignment: .top)], spacing: 26) {
              ForEach(notes) { NoteCard(app: app, note: $0) }
            }
          } else {
            LazyVStack(spacing: 0) { ForEach(notes) { NoteRow(app: app, note: $0) } }
          }
        }
        .tabReveal(on: NoteSelection(scope: app.scope, covers: app.showsCovers))
      }
      .pageFrame(.library)
      .frame(maxWidth: .infinity)
    }
  }
  @ViewBuilder private var scopeTitle: some View {
    let title = app.scope == .all ? "Notes" : app.title(of: app.scope)
    if app.scope == .quickAccess || app.scope == .trash {
      PageTitle(title).lineLimit(1)
    } else {
      NotebookDropdown {
        let id: String? = if case .notebook(let id) = app.scope { id } else { nil }
        return NotebookOptions(app.library, current: id, emptyTitle: "Everything") { id in
          app.scope = id.map(NoteScope.notebook) ?? .all
        }
      } label: {
        HStack(spacing: 7) {
          PageTitle(title).lineLimit(1).truncationMode(.middle)
          Icon("chevron-down", size: 16).foregroundStyle(Color.secondaryInk)
        }
        .contentShape(.rect)
      }
      .help("\(title) · Choose a notebook").accessibilityLabel("Choose a notebook, \(title)")
    }
  }
  @ViewBuilder private var empty: some View {
    if app.noteFilter.isActive {
      EmptyMessage(title: "No notes match", message: "Try another notebook or clear the filters.",
                   action: ("Clear filters", { app.noteFilter = NoteFilter() }))
    } else if app.scope == .trash {
      EmptyMessage(title: "Trash is empty", message: "Notes you delete wait here.")
    } else if app.scope == .quickAccess {
      EmptyMessage(title: "Nothing in Quick Access", message: "Right-click a note to keep it here.")
    } else {
      EmptyMessage(title: "No notes here yet", message: app.scope == .all ? "Start your first one." : "Start one in this notebook.",
                   action: ("New note", { app.newNote() }))
    }
  }
}

struct MenuPill: View {
  let title: String
  var symbol: String?
  var isOn = false
  /// On a floating box.
  var isRaised = false
  var body: some View {
    Hoverable { isHovered in
      HStack(spacing: Spacing.pillLabel) {
        if let symbol { Icon(symbol, size: IconSize.pill) }
        Text(title).lineLimit(1)
        Icon("chevron-down", size: IconSize.pillArrow)
      }
      .font(.interface(size: 14, weight: .medium))
      .foregroundStyle(isOn ? Color.paper : .ink)
      .padding(.horizontal, 13)
      .frame(height: 32)
      .background(isOn ? Color.ink : isHovered ? (isRaised ? .raisedHover : .strongFill) : isRaised ? .raisedFill : .fill, in: .capsule)
      .contentShape(.capsule)
    }
  }
}

struct PillLabel: View {
  let title: String
  let symbol: String
  init(_ title: String, _ symbol: String) { (self.title, self.symbol) = (title, symbol) }
  var body: some View { HStack(spacing: Spacing.pillLabel) { Icon(symbol, size: IconSize.pill); Text(title) } }
}

/// Show an edge control only when there are more destinations in that direction.
/// A mouse without horizontal scrolling can reach the whole strip.
private struct NotebookScrolling: ViewModifier {
  @State private var position = ScrollPosition()
  @State private var viewport: ScrollGeometry?

  func body(content: Content) -> some View {
    content
      .scrollIndicators(.never)
      .scrollPosition($position)
      .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, value in viewport = value }
      .overlay(alignment: .leading) {
        if let viewport, viewport.visibleRect.minX > 1 { arrow(false, viewport) }
      }
      .overlay(alignment: .trailing) {
        if let viewport, viewport.visibleRect.maxX + 1 < viewport.contentSize.width { arrow(true, viewport) }
      }
  }

  private func arrow(_ forward: Bool, _ scroll: ScrollGeometry) -> some View {
    let title = forward ? "Show more notebooks" : "Show earlier notebooks"
    let visible = scroll.visibleRect
    return Button {
      let step = max(visible.width - 90, visible.width / 2)
      position.scrollTo(x: min(scroll.contentSize.width - visible.width, max(0, visible.minX + (forward ? step : -step))))
    } label: {
      Icon(forward ? "chevron-right" : "chevron-left", size: 15)
        .frame(width: 24, height: 24).background(Color.raised, in: .circle)
        .overlay(Circle().strokeBorder(Color.raisedLine))
        .frame(width: 32, height: 32).contentShape(.rect)
    }
    .buttonStyle(.stashPlain).help(title).accessibilityLabel(title)
    .background(LinearGradient(colors: [.paper.opacity(0), .paper],
                               startPoint: forward ? .leading : .trailing, endPoint: forward ? .trailing : .leading))
  }
}

/// Every place notes can be, as a row of covers.
private struct NotebookStrip: View {
  let app: AppModel
  @State private var draft: Notebook?
  private var path: [Notebook] {
    if case .notebook(let id) = app.scope { return app.library.notebookPath(to: id) }
    return []
  }

  var body: some View {
    let path = path
    let scope = path.first.map { NoteScope.notebook($0.id) } ?? app.scope
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 6) {
          tile("Everything", .all, scope) { symbol("notebook-pen") }
          tile("Quick Access", .quickAccess, scope) { symbol("bookmark") }
          ForEach(app.library.children(of: nil)) { book in
            tile(book.name, .notebook(book.id), scope, linked: book.rootID != nil) {
              Thumbnail(tint: book.tint, seed: book.id, size: 52)
            }
            .contextMenu { NotebookActions(app: app, notebook: book) }
          }
          Button { draft = app.notebookDraft() } label: {
            label("New", isOn: false) {
              Icon("plus")
                .frame(width: 52, height: 52)
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.strongFill, style: .init(lineWidth: 2, dash: [5, 4])))
            }
          }
          .buttonStyle(.stashPlain).accessibilityLabel("New notebook")
          .notebookPopover(app, draft: $draft)
          Spacer(minLength: 12)
          if let storage = app.storage {
            Button { app.chooseFolder() } label: { label("Link Folder", isOn: false) { symbol("folder-symlink") } }
              .buttonStyle(.stashPlain).disabled(storage.workingOnFolder)
            Button { app.pdfs.showingLibrary = true } label: { label("PDFs", isOn: false) { symbol("file-type") } }
              .buttonStyle(.stashPlain)
          }
          tile("Trash", .trash, scope) { symbol("trash") }
        }
        .slidingTab(selection: scope) {
          VStack(spacing: 0) {
            Spacer(minLength: 0)
            Capsule().fill(Color.ink).frame(height: 3).padding(.horizontal, 12)
          }
        }
        .padding(.horizontal, 4)
        .frame(minWidth: stripWidth)
      }
      .modifier(NotebookScrolling())
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stripWidth = $0 }
      .onChange(of: scope, initial: true) { proxy.scrollTo(scope) }
      .background(alignment: .bottom) { Color.line.frame(height: 1) }
      .padding(.horizontal, -12)
    }
    if let selected = path.last {
      let children = app.library.children(of: selected.id)
      let branch = children.isEmpty ? path.dropLast() : path[...]
      if let parent = branch.last {
        if branch.count > 1 { ancestors(branch) }
        let siblings = children.isEmpty ? app.library.children(of: parent.id) : children
        ScrollViewReader { proxy in
          ScrollView(.horizontal) {
            HStack(spacing: Spacing.filters) {
              pill("All of \(parent.name)", parent)
              ForEach(siblings) { child in pill(child.name, child) }
            }
            .slidingTab(selection: selected.id) { Capsule().fill(Color.ink) }
          }
          .modifier(NotebookScrolling())
          .onChange(of: selected.id, initial: true) { proxy.scrollTo(selected.id) }
        }
        .padding(.top, 12)
      }
    }
  }
  @State private var stripWidth: CGFloat = 0

  private func ancestors(_ path: ArraySlice<Notebook>) -> some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        HStack(spacing: 5) {
          ForEach(path) { book in
            if book.id != path.first?.id { Icon("chevron-right", size: 12) }
            Button(book.name) { app.scope = .notebook(book.id) }
              .buttonStyle(.stashPlain).lineLimit(1).frame(maxWidth: 220).help(book.name)
              .contextMenu { NotebookActions(app: app, notebook: book) }.id(book.id)
          }
        }
        .font(.interface(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
      }
      .modifier(NotebookScrolling())
      .onChange(of: path.last?.id, initial: true) { if let id = path.last?.id { proxy.scrollTo(id, anchor: .trailing) } }
    }
    .padding(.top, 14)
  }

  private func pill(_ title: String, _ book: Notebook) -> some View {
    Button { app.scope = .notebook(book.id) } label: {
      HStack(spacing: Spacing.pillLabel) {
        Thumbnail(tint: book.tint, seed: book.id, size: 20)
        Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth: 200)
          .foregroundStyle(app.scope == .notebook(book.id) ? Color.paper : .ink)
      }
    }
    .buttonStyle(PillStyle(isOn: app.scope == .notebook(book.id), isTab: true, leading: 6))
    .focusable(false).help(title).contextMenu { NotebookActions(app: app, notebook: book) }.id(book.id)
  }

  private func symbol(_ name: String) -> some View {
    Icon(name, size: 20).frame(width: 52, height: 52).background(Color.strongFill, in: .rect(cornerRadius: 13))
  }

  private func tile(_ title: String, _ target: NoteScope, _ scope: NoteScope, linked: Bool = false, @ViewBuilder icon: () -> some View) -> some View {
    Button { app.scope = target } label: { label(title, isOn: target == scope, linked: linked, icon: icon) }
      .buttonStyle(.stashPlain).focusable(false)
      .accessibilityAddTraits(scope == target ? .isSelected : []).id(target)
  }

  private func label(_ title: String, isOn: Bool, linked: Bool = false, @ViewBuilder icon: () -> some View) -> some View {
    let icon = icon()
    return Hoverable { isHovered in
      VStack(spacing: 8) {
        icon
        HStack(spacing: 4) {
          if linked { Icon("folder-symlink", size: 14) }
          Text(title).font(.interface(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.tail)
        }
        .frame(maxWidth: 138).fixedSize(horizontal: true, vertical: false)
      }
      .foregroundStyle(isOn || isHovered ? Color.ink : .secondaryInk)
      .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 13)
      .tabTarget(isOn)
      .contentShape(.rect).help(title)
    }
  }
}

private struct NoteFilters: View {
  let app: AppModel
  var body: some View {
    @Bindable var app = app
    Flow(spacing: Spacing.filters) {
      Button { app.noteFilter.isPinned.toggle() } label: { PillLabel("Pinned", "pin") }.buttonStyle(PillStyle(isOn: app.noteFilter.isPinned))
      Button { app.noteFilter.hasOpenTasks.toggle() } label: { PillLabel("Open to-dos", "list-checks") }.buttonStyle(PillStyle(isOn: app.noteFilter.hasOpenTasks))
      Dropdown {
        MenuChoice.statuses(app.noteFilter.status, none: "Any status") { app.noteFilter.status = $0 }
      } label: {
        MenuPill(title: app.noteFilter.status?.label ?? "Status", symbol: app.noteFilter.status?.menuIcon ?? "circle", isOn: app.noteFilter.status != nil)
      }
      .fixedSize()
      Dropdown(width: 224) {
        [MenuChoice("Any tag", "hash", selected: app.noteFilter.tag == nil) { app.noteFilter.tag = nil }] +
          app.library.noteTags.map { tag in
            MenuChoice(tag, "hash", selected: app.noteFilter.tag == tag) { app.noteFilter.tag = tag }
          }
      } label: {
        MenuPill(title: app.noteFilter.tag ?? "Tags", symbol: "hash", isOn: app.noteFilter.tag != nil)
      }
      .frame(maxWidth: 142).fixedSize().help(app.noteFilter.tag ?? "Tags")
      if app.noteFilter.isActive {
        Button { app.noteFilter = NoteFilter() } label: { PillLabel("Clear", "x").frame(height: 32) }
          .buttonStyle(.stashPlain).font(.interface(size: 14, weight: .medium))
          .foregroundStyle(Color.secondaryInk).padding(.leading, 4)
      }
    }
    .focusable(false)
  }
}

struct NoteCard: View {
  let app: AppModel
  let note: Note
  var body: some View {
    let notebook = app.library.notebook(of: note)
    let tint = notebook?.tint ?? .grey
    Button { app.openOrRestore(note) } label: {
      VStack(alignment: .leading, spacing: 0) {
        ZStack(alignment: .topLeading) {
          Cover(tint: tint, seed: note.id)
          HStack(alignment: .top, spacing: 8) {
            Text(note.displayTitle).font(InterfaceType.cardTitle).tracking(-0.3).lineLimit(4).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
          }
          .foregroundStyle(tint.coverInk)
          .padding(16)
          HStack(spacing: 8) {
            if note.isQuickAccess { Icon("bookmark").accessibilityLabel("In Quick Access") }
            if note.isPinned { Icon("pin").accessibilityLabel("Pinned") }
          }
          .foregroundStyle(.white)
          .padding(14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
          if let notebook {
            Badge(title: notebook.name, tint: tint, isOnCover: true)
              .padding(12)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
          }
        }
        .aspectRatio(1 / 1.08, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 16))
        let preview = app.library.preview(of: note)
        Text(preview.isEmpty ? "No text yet" : preview)
          .font(.interface(size: 14)).lineSpacing(2).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
          .padding(.top, 10)
        HStack(spacing: 8) {
          Text([note.updated.ago(), note.progress.map { "\($0.done)/\($0.total) done" }].compactMap { $0 }.joined(separator: ", "))
            .font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit().lineLimit(1)
          Spacer(minLength: 0)
          if let status = note.status { Badge(title: status.label, tint: status.tint) }
        }
        .frame(height: 25)
        .padding(.top, 5)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.stashPlain)
    .contextMenu { NoteItems(app: app, note: note) }
  }
}

/// A note on one line, on Home and in the list layout.
struct NoteRow: View {
  let app: AppModel
  let note: Note
  /// Without the status and time, as on Home.
  var isPlain = false
  var body: some View {
    let notebook = app.library.notebook(of: note), isCompact = app.preferences.isCompact
    Button { app.openOrRestore(note) } label: {
      HStack(spacing: 14) {
        Thumbnail(tint: notebook?.tint ?? .grey, seed: note.id, size: isCompact ? 28 : isPlain ? 52 : 44)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(note.displayTitle).font(.interface(size: 16, weight: .semibold)).lineLimit(1)
            if note.isPinned { Icon("pin", size: 14).foregroundStyle(Color.secondaryInk).accessibilityLabel("Pinned") }
          }
          if !isCompact {
            let preview = app.library.preview(of: note)
            Text(preview.isEmpty ? "No text yet" : preview).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk).lineLimit(1)
          }
        }
        Spacer(minLength: 12)
        if let status = note.status, !isPlain { Badge(title: status.label, tint: status.tint) }
        if let notebook { Badge(title: notebook.name, tint: notebook.tint) }
        if !isPlain {
          Text(note.updated.ago()).font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit()
            .frame(width: 88, alignment: .trailing)
        }
      }
      .padding(.horizontal, 10)
      .frame(height: isCompact ? 40 : isPlain ? 70 : 64)
    }
    .buttonStyle(RowButtonStyle(radius: 12))
    .padding(.horizontal, -10)
    .contextMenu { NoteItems(app: app, note: note) }
  }
}

extension AppModel {
  /// A note in the trash has to come back before it can be edited.
  func openOrRestore(_ note: Note) { note.isTrashed ? restoreNote(note.id) : openByClick(note) }
  /// With the Command key in a new tab, with Option next to the open note.
  func openByClick(_ note: Note) {
    let keys = NSEvent.modifierFlags
    if keys.contains(.option), noteID != nil { openBeside(note.id) } else { open(note.id, inNewTab: keys.contains(.command)) }
  }
}

/// What can be done with a note, in its context menu and the More menu.
struct NoteItems: View {
  let app: AppModel
  let note: Note
  enum Place { case list, open, window }
  /// Where the menu is: in a list, or in the note itself.
  var place = Place.list
  var body: some View { NativeChoices(items: choices) }

  var statuses: [MenuChoice] {
    MenuChoice.statuses(note.status, none: "None") { status in app.library.updateNote(note.id) { $0.status = status } }
  }
  var notebooks: NotebookOptions {
    NotebookOptions(app.library, current: note.notebookIDs.first, linked: note.isLinked) { app.move(note.id, to: $0) }
  }

  var choices: [MenuChoice] {
    if note.isTrashed { return [MenuChoice("Restore", "undo-2") { app.restoreNote(note.id) }] }
    var items: [MenuChoice] = []
    if place == .list {
      items.append(MenuChoice("Open", "book-open") { app.open(note.id) })
      items.append(MenuChoice("Open in New Tab", "plus") { app.open(note.id, inNewTab: true) })
      if app.noteID != nil, app.noteID != note.id {
        items.append(MenuChoice("Open Beside", "columns-2") { app.openBeside(note.id) })
      }
    }
    if place == .window {
      items.append(MenuChoice("Open in Main Window", "app-window") { app.openInMainWindow(note.id) })
    } else if !note.isLinked {
      items.append(MenuChoice("Open in New Window", "app-window") { app.openInWindow(note.id) })
    }
    var move = MenuChoice("Move to", "notebook") {}
    move.notebooks = { notebooks }
    items += [
      .divider,
      MenuChoice(note.isPinned ? "Unpin" : "Pin", "pin") { app.library.updateNote(note.id) { $0.isPinned.toggle() } },
      MenuChoice(note.isQuickAccess ? "Remove from Quick Access" : "Add to Quick Access", "star") {
        app.library.updateNote(note.id) { $0.isQuickAccess.toggle() }
      },
      .group("Status", "circle-play") { statuses },
      move,
      .divider,
    ]
    if place != .list { items.append(MenuChoice("Find in Note…", "search") { app.openNote(note.id)?.find() }) }
    if place == .open {
      if app.storage != nil && !note.isLinked { items.append(MenuChoice("Version History", "clock") { app.notePane = .history }) }
      items.append(.group("Open a Note Beside", "columns-2") {
        app.library.recentNotes.filter { $0.id != note.id }.prefix(12).map { other in
          MenuChoice(other.displayTitle, "file-text") { app.openBeside(other.id) }
        }
      })
    }
    return items + [
      MenuChoice("Copy Link", "link") { app.copyLink(to: note.id) },
      MenuChoice("Duplicate", "copy") { app.duplicate(note.id) },
      .group("Export as", "download") {
        [
          MenuChoice("Markdown…", "file-text") { app.export(note.id, asHTML: false) },
          MenuChoice("HTML…", "code") { app.export(note.id, asHTML: true) },
        ]
      },
      .divider,
      MenuChoice("Move to Trash", "trash", destructive: true) { app.trashNote(note.id) },
    ]
  }
}

struct NotebookActions: View {
  let app: AppModel
  let notebook: Notebook
  var body: some View { NativeChoices(items: choices) }
  var choices: [MenuChoice] {
    if let root = notebook.rootID { return app.folderChoices(notebook, root: root) }
    return [
      MenuChoice("New Note Here", "notebook-pen") { app.newNote(in: notebook.id) },
      MenuChoice("New Notebook in “\(notebook.name)”…", "notebook") { app.newNotebook(in: notebook.id) },
      .divider,
      MenuChoice("Rename or Recolor…", "pencil") { app.editNotebook(notebook.id) },
      MenuChoice("Export…", "download") { app.export(notebook: notebook) },
      .divider,
      MenuChoice("Delete…", "trash", destructive: true) { app.askToDeleteNotebook(notebook.id) },
    ]
  }
}
