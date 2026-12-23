import StashModel
import SwiftUI

/// An open note with its tabs, and the list it came from.
struct NoteWorkspace: View {
  let app: AppModel
  let note: OpenNote
  @State private var width: CGFloat = 1200

  var body: some View {
    VStack(spacing: 0) {
      if !app.isFocusMode {
        if app.tabs.count + app.pdfs.tabs.count > 1 { TabRow(app: app) }
        Divider().overlay(Color.line)
      }
      HStack(spacing: 0) {
        // The list makes room when the window is too narrow for everything.
        if app.showsNoteList, !app.isFocusMode, width >= (app.besideNote != nil ? 1080 : app.notePane != nil ? 960 : 0) {
          SideList(app: app).frame(width: 280)
          Divider().overlay(Color.line)
        }
        NoteScreen(app: app, note: note).frame(maxWidth: .infinity)
        if !app.isFocusMode { pane }
      }
    }
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
  }
  @ViewBuilder private var pane: some View {
    if let pane = app.notePane {
      Divider().overlay(Color.line)
      switch pane {
      case .info: InfoPane(app: app, note: note).id(note.id).frame(width: 300)
      case .history: HistoryPane(app: app, note: note).id(note.id).frame(width: 320)
      case .beside: if let beside = app.besideNote { BesidePane(app: app, note: beside).frame(maxWidth: .infinity) }
      }
    }
  }
}

struct NoteBar: View {
  let app: AppModel
  let note: Note
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    GeometryReader { frame in
      bar(width: frame.size.width)
    }
    .frame(height: 56)
    .background { WindowHandle().background(Color.paper) }
  }

  private func bar(width: CGFloat) -> some View {
    let pdf = app.pdfs.owner(note.id)
    // Keep equal room on both sides, including the extra action for a PDF companion.
    let side = CGFloat(pdf == nil ? 204 : 246) + 14 + 12
    return HStack(spacing: 12) {
      HStack(spacing: 6) {
        Color.clear.frame(width: 70, height: 1)
        IconButton(title: app.commandHelp(app.previousNote.map { "Back to “\($0.displayTitle)”" } ?? "Back", .back), symbol: "arrow-left") {
          app.goBack()
        }
        IconButton(title: app.commandHelp(app.showsNoteList ? "Hide note list" : "Show note list", .sidebar), symbol: "panel-left", isOn: app.showsNoteList) {
          app.showsNoteList.toggle()
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 6) {
        notebookButton
          .frame(maxWidth: min(218, max(100, width - 2 * side - 112)))
          .fixedSize(horizontal: true, vertical: false)
        statusButton
      }
      .layoutPriority(1)

      HStack(spacing: 6) {
        if let pdf {
          IconButton(title: "Open PDF", symbol: "book-open") { app.openPDF(pdf, withNote: true) }
        }
        IconButton(title: note.isPinned ? "Unpin" : "Pin", symbol: note.isPinned ? "pin.fill" : "pin") {
          app.library.updateNote(note.id) { $0.isPinned.toggle() }
        }
        IconButton(title: app.commandHelp("About this note", .contents), symbol: "info", isOn: app.notePane == .info) { app.toggle(.info) }
        IconButton(title: "Text settings", symbol: "type") { app.showSettings(.writing) }
        IconButton(title: app.commandHelp("Focus mode", .focus), symbol: "maximize-2") { app.isFocusMode = true }
        Dropdown(width: 264) { NoteItems(app: app, note: note, place: .open).choices } label: {
          Icon("ellipsis").frame(width: 36, height: 36).contentShape(.rect)
        }
        .fixedSize().accessibilityLabel("More")
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(.horizontal, 14)
    .frame(height: 56)
  }

  private var notebookButton: some View {
    let notebook = app.library.notebook(of: note)
    let name = notebook?.name ?? "No notebook"
    return NotebookDropdown { NoteItems(app: app, note: note).notebooks } label: {
      HStack(spacing: 6) {
        Thumbnail(tint: notebook?.tint ?? .grey, seed: notebook?.id ?? note.id, size: 22)
        Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
        Icon("chevron-down", size: 15)
      }
      .padding(.leading, 6).padding(.trailing, 14).frame(height: 32)
      .background(Color.fill, in: .capsule).contentShape(.capsule)
    }
    .accessibilityLabel("Notebook, \(name)").help("Move to another notebook")
  }

  private var statusButton: some View {
    Dropdown { NoteItems(app: app, note: note).statuses } label: {
      if let status = note.status {
        Label(status.label, icon: status.menuIcon, size: 14).labelStyle(.titleAndIcon)
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(status.tint.badgeInk(scheme))
          .padding(.horizontal, 10).frame(height: 25)
          .background(status.tint.badgeFill(scheme), in: .capsule)
      } else {
        Text("Set status").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk).frame(height: 25).contentShape(.rect)
      }
    }
    .fixedSize().accessibilityLabel("Status, \(note.status?.label ?? "None")")
  }
}

struct TabRow: View {
  let app: AppModel
  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 4) {
        ForEach(app.pdfs.tabs, id: \.self) { id in
          if let item = app.pdfs.document(id) {
            HStack(spacing: 6) {
              Button { app.openPDF(item) } label: {
                Label(item.name, icon: "file-text").font(.system(size: 14, weight: .semibold)).lineLimit(1).frame(maxWidth: 180)
              }
              Button { app.closePDF(id) } label: { Icon("x", size: 13).frame(width: 20, height: 20) }
                .accessibilityLabel("Close \(item.name)")
            }
            .buttonStyle(.plain).padding(.horizontal, 8).frame(height: 34)
            .background(app.pdfs.reader?.item.id == id ? Color.strongFill : .fill, in: .rect(cornerRadius: 10))
          }
        }
        ForEach(app.tabs, id: \.self) { id in
          let isOn = app.noteID == id
          let title = app.library.note(id)?.displayTitle ?? "Untitled"
          Hoverable { isHovered in
            HStack(spacing: 4) {
              Button { app.open(id) } label: {
                HStack(spacing: 8) {
                  Thumbnail(tint: app.library.note(id).map(app.tint) ?? .grey, seed: id, size: 18)
                  Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                }
                  .foregroundStyle(isOn ? Color.ink : .secondaryInk)
                  .frame(maxWidth: 180, maxHeight: .infinity, alignment: .leading)
                  .contentShape(.rect)
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(isOn ? .isSelected : [])
              Button { app.closeTab(id) } label: {
                Icon("x", size: 13, stroke: 2.5).foregroundStyle(Color.secondaryInk)
                  .frame(width: 20, height: 20).contentShape(.rect)
              }
              .buttonStyle(.plain)
              .opacity(isOn || isHovered ? 1 : 0)
              .accessibilityLabel("Close \(title)")
            }
            .padding(.leading, 8).padding(.trailing, 5)
            .frame(height: 34)
            .background(isOn ? Color.strongFill : isHovered ? .strongFill : .fill, in: .rect(cornerRadius: 10))
          }
          .fixedSize()
        }
        IconButton(title: app.commandHelp("New note", .newNote), symbol: "plus") { app.newNote() }
      }
      .padding(.horizontal, 14)
      .focusable(false)
    }
    .scrollIndicators(.never)
    .frame(height: 40)
    .padding(.bottom, 4)
  }
}

private struct SideList: View {
  let app: AppModel
  var body: some View {
    let scope = app.listScope
    StashScrollView(rowInset: 10) {
      LazyVStack(alignment: .leading, spacing: 2) {
        ForEach(app.library.notes(in: scope)) { note in
          let isOn = app.noteID == note.id
          Button { app.openByClick(note) } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(note.displayTitle).font(.system(size: 15, weight: .semibold)).lineLimit(1)
              Text(note.text.isEmpty ? "No text yet" : note.text).font(.system(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(1)
              Text(note.updated.ago()).font(.system(size: 12)).foregroundStyle(Color.secondaryInk).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
          }
          .buttonStyle(RowButtonStyle(isSelected: isOn))
          .focusable(false)
          .contextMenu { NoteItems(app: app, note: note) }
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
      .padding(.bottom, 16)
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      HStack {
        Text(app.title(of: scope)).font(.system(size: 17, weight: .bold)).lineLimit(1)
        Spacer()
        IconButton(title: app.commandHelp("New note", .newNote), symbol: "plus") { app.newNote() }
      }
      .padding(.leading, 22).padding(.trailing, 10)
      .frame(height: 52)
      .background(Color.paper)
    }
  }
}
