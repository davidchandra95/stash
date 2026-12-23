import StashModel
import SwiftUI

extension AppModel {
  func tint(of note: Note) -> Tint { library.notebook(of: note)?.tint ?? .grey }
}

struct NotesScreen: View {
  let app: AppModel

  var body: some View {
    @Bindable var app = app
    let notes = app.library.notes(in: app.scope, filter: app.noteFilter, sort: app.noteSort)
    StashScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 10) {
          PageTitle("Notes")
          if let storage = app.storage {
            Button { app.chooseFolder() } label: { Label("Link Folder", icon: "folder.badge.plus") }
              .buttonStyle(BlockButtonStyle()).focusable(false).disabled(storage.workingOnFolder)
            Button { app.pdfs.showingLibrary = true } label: { Label("PDFs", icon: "book-open") }
              .buttonStyle(BlockButtonStyle()).focusable(false)
          }
          Spacer()
          if case .notebook(let id) = app.scope, let notebook = app.library.notebook(id) {
            Dropdown(width: 274) { NotebookActions(app: app, notebook: notebook).choices } label: {
              Icon("ellipsis").frame(width: 36, height: 36).contentShape(.rect)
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
        .padding(.bottom, 20)
        NotebookStrip(app: app)
        if case .notebook(let id) = app.scope, let book = app.library.notebook(id),
          let root = app.storage?.roots.first(where: { $0.id == book.rootID }) {
          HStack(spacing: 8) {
            Icon(root.error == nil ? "link" : "triangle-alert", size: 14)
            Text(root.error ?? app.folderURL(book)?.path ?? root.path).lineLimit(1).truncationMode(.middle)
            if root.error != nil { Button("Locate…") { app.chooseFolder(replacing: root.id) } }
            Button { app.folderTask { try await $0.refreshFolder(root.id) } } label: { Icon("arrow.clockwise", size: 14) }
              .help("Refresh folder").accessibilityLabel("Refresh folder")
          }
          .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).buttonStyle(.plain).padding(.top, 12)
        }
        NoteFilters(app: app).padding(.top, 18)
        Text("\(notes.count) \(notes.count == 1 ? "note" : "notes")")
          .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryInk).monospacedDigit()
          .padding(.top, 20).padding(.bottom, 12)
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
      .padding(.horizontal, 32)
      .padding(.top, 28)
      .padding(.bottom, 60)
      .frame(maxWidth: 1364)
      .frame(maxWidth: .infinity)
    }
  }
  @ViewBuilder private var empty: some View {
    if app.noteFilter.isActive {
      EmptyMessage(title: "No notes match", message: "Try fewer filters.")
    } else if app.scope == .trash {
      EmptyMessage(title: "Trash is empty", message: "Notes you delete wait here.")
    } else if app.scope == .quickAccess {
      EmptyMessage(title: "Nothing in Quick Access", message: "Right-click a note to keep it here.")
    } else {
      VStack(spacing: 0) {
        EmptyMessage(title: "No notes here yet", message: app.scope == .all ? "Start your first one." : "Start one and it lands in this notebook.").padding(.bottom, -36)
        Button("New note") { app.newNote() }.buttonStyle(BlockButtonStyle(isPrimary: true))
      }
      .padding(.bottom, 40)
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
      HStack(spacing: 6) {
        if let symbol { Icon(symbol, size: 15) }
        Text(title).lineLimit(1)
        Icon("chevron-down", size: 13)
      }
      .font(.system(size: 14, weight: .medium))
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
  var body: some View { HStack(spacing: 7) { Icon(symbol, size: 15); Text(title) } }
}

/// Every place notes can be, as a row of covers.
private struct NotebookStrip: View {
  let app: AppModel
  @State private var draft: Notebook?
  var body: some View {
    ScrollView(.horizontal) {
      HStack(alignment: .top, spacing: 4) {
        tile("Everything", .all) { symbol("notebook-pen", Color.ink, Color.strongFill) }
        tile("Quick Access", .quickAccess) { symbol("bookmark", Color.ink, Color.strongFill) }
        ForEach(app.library.children(of: nil)) { notebook in
          tile(notebook.name, .notebook(notebook.id)) {
            Thumbnail(tint: notebook.tint, seed: notebook.id, size: 52)
              .overlay(alignment: .bottomTrailing) {
                if notebook.rootID != nil { Icon("link", size: 12).padding(4).background(.background, in: .circle) }
              }
          }
            .contextMenu { NotebookActions(app: app, notebook: notebook) }
        }
        Button { draft = app.notebookDraft() } label: {
          label("New", isOn: false) {
            Icon("plus")
              .frame(width: 52, height: 52)
              .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.strongFill, style: .init(lineWidth: 2, dash: [5, 4])))
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New notebook")
        .newNotebookPopover(app, draft: $draft)
        tile("Trash", .trash) { symbol("trash", Color.ink, Color.strongFill) }
      }
    }
    .scrollIndicators(.never)
    if let id = notebookID, let root = app.library.notebook(app.library.root(of: id)) {
      let children = app.library.children(of: root.id)
      if !children.isEmpty {
        HStack(spacing: 8) {
          pill("All of \(root.name)", root.id)
          ForEach(children) { child in pill(child.name, child.id).contextMenu { NotebookActions(app: app, notebook: child) } }
        }
        .padding(.top, 14)
      }
    }
  }
  private var notebookID: String? { if case .notebook(let id) = app.scope { id } else { nil } }

  private func pill(_ title: String, _ id: String) -> some View {
    Button { app.scope = .notebook(id) } label: {
      HStack(spacing: 8) {
        Thumbnail(tint: app.library.notebook(id)?.tint ?? .grey, seed: id, size: 22)
        Text(title)
      }
    }
    .buttonStyle(PillStyle(isOn: notebookID == id, leading: 6)).focusable(false)
  }
  private func symbol(_ name: String, _ color: Color, _ fill: Color) -> some View {
    Icon(name, size: 20).foregroundStyle(color)
      .frame(width: 52, height: 52).background(fill, in: .rect(cornerRadius: 13))
  }
  private func tile(_ title: String, _ scope: NoteScope, @ViewBuilder icon: () -> some View) -> some View {
    let isOn = notebookID.map { .notebook(app.library.root(of: $0)) == scope } ?? (app.scope == scope)
    return Button { app.scope = scope } label: { label(title, isOn: isOn, icon: icon) }
      .buttonStyle(.plain)
      .focusable(false)
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
  private func label(_ title: String, isOn: Bool, @ViewBuilder icon: () -> some View) -> some View {
    let icon = icon()
    return Hoverable { isHovered in
      VStack(spacing: 8) {
        icon
        Text(title).font(.system(size: 13, weight: isOn ? .bold : .medium)).lineLimit(1)
          .foregroundStyle(isOn || isHovered ? Color.ink : .secondaryInk)
        Capsule().fill(isOn ? Color.ink : .clear).frame(width: 26, height: 3)
      }
      .frame(width: 88)
      .contentShape(.rect)
    }
  }
}

private struct NoteFilters: View {
  let app: AppModel
  var body: some View {
    @Bindable var app = app
    HStack(spacing: 8) {
      Button { app.noteFilter.isPinned.toggle() } label: { PillLabel("Pinned", "pin") }.buttonStyle(PillStyle(isOn: app.noteFilter.isPinned))
      Button { app.noteFilter.hasOpenTasks.toggle() } label: { PillLabel("Open to-dos", "list-checks") }.buttonStyle(PillStyle(isOn: app.noteFilter.hasOpenTasks))
      Dropdown {
        MenuChoice.statuses(app.noteFilter.status, none: "Any status") { app.noteFilter.status = $0 }
      } label: {
        MenuPill(title: app.noteFilter.status?.label ?? "Status", symbol: "circle", isOn: app.noteFilter.status != nil)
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
      .fixedSize()
      if app.noteFilter.isActive {
        Button("Clear") { app.noteFilter = NoteFilter() }.buttonStyle(.plain).font(.system(size: 14, weight: .medium))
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
            Text(note.displayTitle).font(.system(size: 22, weight: .heavy)).tracking(-0.3).lineLimit(4).multilineTextAlignment(.leading)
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
        Text(note.text.isEmpty ? "No text yet" : note.text)
          .font(.system(size: 14)).lineSpacing(2).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
          .padding(.top, 10)
        HStack(spacing: 8) {
          Text([note.updated.ago(), note.progress.map { "\($0.done)/\($0.total) done" }].compactMap { $0 }.joined(separator: ", "))
            .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit().lineLimit(1)
          Spacer(minLength: 0)
          if let status = note.status { Badge(title: status.label, tint: status.tint) }
        }
        .frame(height: 25)
        .padding(.top, 5)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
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
            Text(note.displayTitle).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            if note.isPinned { Icon("pin", size: 14).foregroundStyle(Color.secondaryInk).accessibilityLabel("Pinned") }
          }
          if !isCompact { Text(note.text.isEmpty ? "No text yet" : note.text).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).lineLimit(1) }
        }
        Spacer(minLength: 12)
        if let status = note.status, !isPlain { Badge(title: status.label, tint: status.tint) }
        if let notebook { Badge(title: notebook.name, tint: notebook.tint) }
        if !isPlain {
          Text(note.updated.ago()).font(.system(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit()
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
