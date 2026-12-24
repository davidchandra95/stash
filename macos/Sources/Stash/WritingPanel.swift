import AppKit
import StashDocument
import StashModel
import SwiftUI

enum WritingPanelKind { case date, task, link, note }

extension OpenNote {
  func showWritingPanel(_ kind: WritingPanelKind, _ query: WritingQuery? = nil) {
    let state = view.editor.state
    guard let app = writingApp, let rect = view.rect(at: query?.from ?? state.selection.from),
      query == nil || state.writingQuery == query else { return }
    closeLinks()
    writingPanel?.close()
    let panel = NSPopover()
    panel.behavior = .transient
    let cancel = { [weak self, weak panel] in
      panel?.close()
      self?.view.focus()
    }
    let content = WritingPanel(kind: kind, composer: app.composer(), library: app.library, noteID: id, cancel: cancel) {
      [weak self, weak panel] result in
      guard let self, view.editor.state.doc === state.doc, view.editor.state.selection == state.selection else {
        cancel()
        return
      }
      panel?.close()
      switch result {
      case .note(let id, let title):
        runWriting(query) { edit in
          try edit.insertNoteLink(to: id, title: title, replacing: edit.selection.from, edit.selection.to)
        }
      case .task(let task): insertNewTask(task, replacing: query)
      case .date(let text): runWriting(query) { try $0.insertText(text); return true }
      case .link(let address):
        runWriting(query) { edit in
          if edit.selection.isEmpty { return try edit.insertLinkedText(address) }
          return try edit.linkSelection(to: address)
        }
      }
    }
    panel.contentViewController = NSHostingController(rootView: content.environment(app.reminders)
      .environment(\.calendarFirstWeekday, app.calendar.options.firstWeekday))
    writingPanel = panel
    panel.show(relativeTo: rect.insetBy(dx: -1, dy: -3), of: view, preferredEdge: .maxY)
  }

  func insertNewTask(_ task: TaskItem, replacing query: WritingQuery?) {
    guard let app = writingApp, runWriting(query, { edit in
      guard try edit.insertTaskLink(to: task.id, title: task.title) else { return false }
      try edit.insertText(" ")
      return true
    }) else { return }
    app.library.add(task)
    view.renameReferences()
    settle()
  }
}

private struct WritingPanel: View {
  enum Result { case task(TaskItem), date(String), link(String), note(String, String) }
  let kind: WritingPanelKind
  let composer: Composer
  let library: Library
  let noteID: String
  let cancel: () -> Void
  let submit: (Result) -> Void
  @State private var month = Day.today.firstOfMonth
  @State private var day = Day.today
  @State private var format = "MMM d, yyyy"
  @State private var address = ""
  @FocusState private var focused: Bool

  var body: some View {
    Group {
      switch kind {
      case .task:
        ComposerBox(composer: composer, library: library, placeholder: "New task", floatsLists: false,
          action: ("Add task", "arrow-up"), submit: {
            if let task = composer.submit() { submit(.task(task)) }
          }, cancel: cancel).frame(width: 420)
      case .date:
        VStack(spacing: 12) {
          MonthCalendar(month: $month, selected: day) { day = $0 }
          HStack {
            Dropdown(width: 235, edge: .top) {
              ["EEEE, MMMM d, yyyy", "MMM d, yyyy", "dd/MM/yyyy", "dd-MM-yyyy", "yyyy-MM-dd", "yyyy/MM/dd"].map { value in
                MenuChoice(Day.format(day, value), "calendar-days", selected: format == value) { format = value }
              }
            } label: {
              HStack { Text(Day.format(day, format)).lineLimit(1); Icon("chevron-down", size: 14) }
            }
            Spacer()
            Button("Insert") { submit(.date(Day.format(day, format))) }.keyboardShortcut(.defaultAction)
          }
        }.padding(14).frame(width: 316)
      case .note:
        let results = library.linkOptions(for: address, from: noteID).filter { $0.noteID != nil }
        VStack(spacing: 4) {
          TextField("Search notes", text: $address).textFieldStyle(.plain).focused($focused)
            .padding(10).onSubmit { if let item = results.first, let id = item.noteID { submit(.note(id, item.title)) } }
          Divider()
          if results.isEmpty { Text("No matching notes").foregroundStyle(Color.secondaryInk).padding(8) }
          StashScrollView {
            LazyVStack(spacing: 0) {
              ForEach(results) { item in
                Button { if let id = item.noteID { submit(.note(id, item.title)) } } label: {
                  HStack {
                    Icon("file-text", size: 16)
                    Text(item.title)
                    Spacer()
                    Text(item.place).foregroundStyle(Color.secondaryInk)
                  }.lineLimit(1).padding(.horizontal, 9).frame(height: 32).contentShape(.rect)
                }.buttonStyle(RowButtonStyle(isSelected: false, radius: 7, isRaised: true))
              }
            }
          }.frame(height: CGFloat(min(7, results.count)) * 32)
        }.padding(6).frame(width: 326).onAppear { focused = true }
      case .link:
        HStack {
          Icon("link", size: 16)
          TextField("Web or email address", text: $address).textFieldStyle(.plain).focused($focused)
          Button("Apply") { submit(.link(address.trimmingCharacters(in: .whitespacesAndNewlines))) }
            .disabled(!EditorState.isLinkAddress(address)).keyboardShortcut(.defaultAction)
        }.padding(14).frame(width: 348).onAppear { focused = true }
      }
    }
    .foregroundStyle(Color.ink)
    .background(Color.raised)
    .onExitCommand(perform: cancel)
  }
}
