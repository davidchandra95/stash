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
        if let entry = app.library.note(note.id) { NoteBar(app: app, note: entry) }
        if app.tabs.count > 1 { TabRow(app: app) }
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

private struct NoteBar: View {
  let app: AppModel
  let note: Note
  var body: some View {
    let notebook = app.library.notebook(of: note)
    HStack(spacing: 6) {
      IconButton(title: app.previousNote.map { "Back to “\($0.displayTitle)” (⌘[)" } ?? "Back (⌘[)", symbol: "arrow-left") { app.goBack() }
      IconButton(title: app.showsNoteList ? "Hide note list (⌘\\)" : "Show note list (⌘\\)", symbol: "panel-left", isOn: app.showsNoteList) {
        app.showsNoteList.toggle()
      }
      Dropdown(width: 248) { NoteItems(app: app, note: note).notebooks } label: {
        Badge(title: notebook?.name ?? "No notebook", tint: notebook?.tint ?? .grey)
      }
      .fixedSize().help("Move to another notebook").padding(.leading, 6)
      Dropdown { NoteItems(app: app, note: note).statuses } label: {
        if let status = note.status {
          Badge(title: status.label, tint: status.tint)
        } else {
          Text("Set status").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk).frame(height: 25).contentShape(.rect)
        }
      }
      .fixedSize()
      Spacer()
      Text("Edited \(note.updated.ago().lowercasedStart)").font(.system(size: 13)).foregroundStyle(Color.secondaryInk).monospacedDigit()
        .lineLimit(1).padding(.trailing, 6)
      IconButton(title: note.isPinned ? "Unpin" : "Pin", symbol: note.isPinned ? "pin.fill" : "pin") {
        app.library.updateNote(note.id) { $0.isPinned.toggle() }
      }
      IconButton(title: "About this note (⌥⌘I)", symbol: "info", isOn: app.notePane == .info) { app.toggle(.info) }
      IconButton(title: "Focus mode (⌘.)", symbol: "maximize-2") { app.isFocusMode = true }
      Dropdown(width: 264) { NoteItems(app: app, note: note, place: .open).choices } label: {
        Icon("ellipsis").frame(width: 36, height: 36).contentShape(.rect)
      }
      .fixedSize().accessibilityLabel("More")
    }
    .padding(.horizontal, 14)
    .frame(height: 48)
  }
}

private struct TabRow: View {
  let app: AppModel
  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 4) {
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
        IconButton(title: "New note (⌘N)", symbol: "plus") { app.newNote() }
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
    ScrollView {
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
      .padding(.horizontal, 10)
      .padding(.bottom, 16)
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      HStack {
        Text(app.title(of: scope)).font(.system(size: 17, weight: .bold)).lineLimit(1)
        Spacer()
        IconButton(title: "New note (⌘N)", symbol: "plus") { app.newNote() }
      }
      .padding(.leading, 22).padding(.trailing, 10)
      .frame(height: 52)
      .background(Color.paper)
    }
  }
}
