import StashEditor
import StashModel
import SwiftUI

/// Preview of the native app, with a library of its own. It never opens the current app's library.
/// Start it with `-sample` for made-up content that isn't saved.
@main
struct StashApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  private var start: StartModel { delegate.start }

  var body: some Scene {
    Window("Stash", id: "main") {
      Group {
        switch start.state {
        case .ready: MainWindow(app: start.app)
        case .opening: Color.paper.ignoresSafeArea()
        case .failed(let reason): StartProblem(reason: reason) { start.open() }
        }
      }
      .frame(minWidth: 720, minHeight: 480)
    }
    .defaultSize(width: 1240, height: 840)
    .windowStyle(.hiddenTitleBar)
    .commands { AppCommands(app: start.app, isReady: start.state == .ready) }
  }
}

/// Opens the library when the app starts.
@MainActor @Observable
final class StartModel {
  enum State: Equatable { case opening, ready, failed(String) }
  let app: AppModel
  private(set) var state: State
  private let folder: URL
  @ObservationIgnored var onReady: (() -> Void)?

  init(isSample: Bool = false, folder: URL = StartModel.folder, notifier: Notifier? = nil) {
    self.folder = folder
    app = isSample ? .sample() : AppModel(library: Library(), notifier: notifier)
    state = isSample ? .ready : .opening
    if isSample { app.startReminders() } else { open() }
  }
  func open() {
    state = .opening
    Task {
      do {
        try await app.open(folder)
        state = .ready
        onReady?()
      } catch {
        state = .failed(error.localizedDescription)
      }
    }
  }
  /// Named after the app's own ID, so it is never the folder of the current app.
  nonisolated static var folder: URL {
    .applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "local.upnote2.native", directoryHint: .isDirectory)
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  let start = {
    let isSample = CommandLine.arguments.contains("-sample")
    return StartModel(isSample: isSample, notifier: isSample ? nil : SystemNotifier.make())
  }()

  private var popoverMotion: PopoverMotion?
  func applicationDidFinishLaunching(_ notification: Notification) {
    popoverMotion = PopoverMotion { [start] in start.app.preferences.hasMotion }
    start.onReady = { [weak self] in self?.showMenuBarIcon() }
    if start.state == .ready { showMenuBarIcon() }
  }
  private func showMenuBarIcon() {
    let menuBar = MenuBar(start.app)
    start.app.menuBar = menuBar
    menuBar.update()
  }
  /// A click in the Dock brings a closed window back.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    guard start.app.isMainClosed else { return true }
    start.app.showMain()
    return false
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { start.app.menuBar?.isInstalled != true }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    Task {
      while await !start.app.save() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Some changes are not saved"
        alert.informativeText = "\(start.app.storage?.problem ?? "") If you quit now, they are lost."
        alert.addButton(withTitle: "Try Again")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: await start.app.storage?.retry()
        case .alertSecondButtonReturn: return sender.reply(toApplicationShouldTerminate: false)
        default: return sender.reply(toApplicationShouldTerminate: true)
        }
      }
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}

private struct StartProblem: View {
  let reason: String
  let retry: () -> Void
  var body: some View {
    VStack(spacing: 10) {
      Text("Your library could not be opened").font(.interface(size: 24, weight: .bold))
      Text(reason).font(.interface(size: 15)).foregroundStyle(Color.secondaryInk).multilineTextAlignment(.center)
        .textSelection(.enabled)
      HStack(spacing: 8) {
        Button("Try again", action: retry).buttonStyle(BlockButtonStyle(isPrimary: true)).keyboardShortcut(.defaultAction)
        Button("Quit") { NSApp.terminate(nil) }.buttonStyle(BlockButtonStyle())
      }
      .padding(.top, 12)
    }
    .frame(maxWidth: 460, maxHeight: .infinity)
    .frame(maxWidth: .infinity)
    .foregroundStyle(Color.ink)
    .background(Color.paper)
    .ignoresSafeArea()
  }
}

extension AppModel {
  static func sample() -> AppModel {
    do {
      let library = try Library.sample()
      library.add(OpenNote.sampleNote(updated: Date().addingTimeInterval(-3 * 3600)))
      let app = AppModel(library: library)
      var work = TaskFilter(id: "work", name: "Work"), errands = TaskFilter(id: "errands", name: "Errands")
      (work.projects, work.dates, errands.tags) = (["shop"], [.next7], ["errands"])
      app.preferences.filters = [work, errands]
      return app
    } catch {
      fatalError("The bundled sample library is damaged: \(error)")
    }
  }
}

private struct AppCommands: Commands {
  let app: AppModel
  /// Commands added later don't bring back a menu that was empty at the start.
  let isReady: Bool
  /// What is around a note is only in the main window.
  private var isOutsideNote: Bool { app.noteID == nil || app.keyNoteID != nil }

  private var blocked: Bool { !isReady || app.keyNoteID == nil && app.overlay != nil }
  private var canCycle: Bool {
    app.keyNoteID == nil && (app.noteID != nil || app.pdfs.reader != nil) && app.tabs.count + app.pdfs.tabs.count > 1
  }
  private func noteButton(_ command: MacCommand) -> some View {
    Button(command.definition.name) { app.runNoteCommand(command) }.keyboardShortcut(app.shortcut(command))
  }

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Group {
        Button("New Note") { app.newNote() }.keyboardShortcut(app.shortcut(.newNote))
        Button("New Task") { app.present(.quickAdd) }.keyboardShortcut(app.shortcut(.newTask))
        Button("New Project…") { app.newProject() }
        Button("Import PDF…") { app.choosePDF() }.keyboardShortcut("o").disabled(app.storage == nil)
        Button("New Habit…") { app.newHabit() }
      }
      .disabled(blocked)
    }
    CommandGroup(replacing: .appSettings) {
      Group {
        Button("Settings…") { app.showSettings() }.keyboardShortcut(app.shortcut(.settings))
      }
      .disabled(blocked)
    }
    CommandGroup(replacing: .saveItem) {
      Button(app.noteID == nil && app.pdfs.reader == nil || app.keyNoteID != nil ? "Close" : "Close Tab") {
        if let id = app.keyNoteID { app.noteWindows[id]?.window.performClose(nil) } else if let reader = app.pdfs.reader { app.closePDF(reader.item.id) } else if let id = app.noteID { app.closeTab(id) } else { app.closeMain() }
      }
      .keyboardShortcut(app.shortcut(.closeTab)).disabled(blocked)
      Button("Open Note in New Window") { if let id = app.writingNote?.id { app.openInWindow(id) } }
        .keyboardShortcut(app.shortcut(.openWindow)).disabled(blocked || app.writingNote == nil || app.keyNoteID != nil ||
          app.writingNote.flatMap { app.library.note($0.id) }?.isLinked == true)
      Group {
        noteButton(.pin)
        noteButton(.duplicate)
        noteButton(.copyLink)
      }.disabled(blocked || app.writingNote == nil)
      Divider()
      Button("Export All Notes…") { app.export(notebook: nil) }.disabled(blocked)
      Button("Sync Now") { app.sync() }.disabled(app.storage?.sync.isConnected != true || app.storage?.sync.isRunning == true)
    }
    CommandGroup(replacing: .undoRedo) {
      Button("Undo") { NSApp.sendAction(#selector(NoteTextView.undo(_:)), to: nil, from: nil) }
        .keyboardShortcut("z")
      Button("Redo") { NSApp.sendAction(#selector(NoteTextView.redo(_:)), to: nil, from: nil) }
        .keyboardShortcut("z", modifiers: [.command, .shift])
    }
    CommandGroup(after: .pasteboard) {
      Divider()
      Button("Edit Task") { app.editTaskAtPointer() }.keyboardShortcut("e")
      Divider()
      Group {
        Button(app.readingPDF == nil ? "Find in Note…" : "Find in PDF…") {
          if let reader = app.readingPDF { reader.showsFind = true } else { app.findInNote() }
        }.keyboardShortcut(app.shortcut(.find))
        Button("Find and Replace…") { app.findInNote(replacing: true) }.keyboardShortcut("f", modifiers: [.command, .option]).disabled(app.readingPDF != nil)
        Button("Find Next") { if let reader = app.readingPDF { reader.moveMatch(1) } else { app.moveMatch(1) } }.keyboardShortcut("g")
        Button("Find Previous") { if let reader = app.readingPDF { reader.moveMatch(-1) } else { app.moveMatch(-1) } }.keyboardShortcut("g", modifiers: [.command, .shift])
      }
      .disabled(app.writingNote == nil && app.pdfs.reader == nil || app.keyNoteID == nil && app.overlay != nil)
    }
    CommandGroup(before: .toolbar) {
      Group {
        if let reader = app.readingPDF {
          Button("Zoom In") { reader.zoom(.scale(min(5, max(0.25, reader.scale * 1.25)))) }.keyboardShortcut("+")
          Button("Zoom Out") { reader.zoom(.scale(min(5, max(0.25, reader.scale / 1.25)))) }.keyboardShortcut("-")
          Button("Actual Size") { reader.zoom(.scale(1)) }.keyboardShortcut("0")
          Divider()
        }
        Button("Search Note Bodies…") { app.present(.bodySearch) }.keyboardShortcut(app.shortcut(.search))
        Button("Search Everything") { app.present(.search) }.keyboardShortcut(app.shortcut(.quickOpen))
        Divider()
        ForEach(Array(Area.allCases.enumerated()), id: \.element) { index, area in
          Button(area.title) { app.show(area) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
        }
        Divider()
        Button("Back") { if app.pdfs.reader != nil { app.leavePDF() } else if app.noteID != nil { app.goBack() } else { app.closeProject() } }
          .keyboardShortcut(app.shortcut(.back)).disabled(app.keyNoteID != nil || app.noteID == nil && app.projectID == nil && app.pdfs.reader == nil)
        Group {
          Button("Forward") { app.goForward() }
            .keyboardShortcut(app.shortcut(.forward)).disabled(isOutsideNote || app.nextNote == nil)
          Button("Next Tab") { app.cycleTab(1) }.keyboardShortcut(app.shortcut(.nextTab)).disabled(!canCycle)
          Button("Previous Tab") { app.cycleTab(-1) }.keyboardShortcut(app.shortcut(.previousTab)).disabled(!canCycle)
          noteButton(.title).disabled(app.writingNote == nil)
          noteButton(.editor).disabled(app.writingNote == nil)
        }
        if let reader = app.pdfs.reader, app.keyNoteID == nil {
          Button(reader.showsContents ? "Hide Contents" : "Show Contents") {
            app.pdfs.compactNote = false
            reader.showsContents.toggle()
          }.keyboardShortcut(app.shortcut(.sidebar)).disabled(reader.count == 0)
        } else {
          Button(app.showsNoteList ? "Hide Note List" : "Show Note List") { app.showsNoteList.toggle() }
            .keyboardShortcut(app.shortcut(.sidebar)).disabled(isOutsideNote)
        }
        Button(app.notePane == .info ? "Hide Note Info" : "Show Note Info") { app.toggle(.info) }
          .keyboardShortcut(app.shortcut(.contents)).disabled(isOutsideNote)
        Button(app.isFocusMode ? "Leave Focus Mode" : "Focus Mode") { app.isFocusMode.toggle() }
          .keyboardShortcut(app.shortcut(.focus)).disabled(isOutsideNote && app.pdfs.reader == nil)
        Divider()
      }
      .disabled(blocked)
    }
    CommandMenu("Format") {
      Group {
        ForEach(MacCommand.writing) { noteButton($0) }
        Divider()
        Menu("Paragraph Style") {
          ForEach(MacCommand.blocks) { noteButton($0) }
          Button("Quote") { app.writingNote?.apply(.quote) }
        }
        Menu("Sections") { ForEach(MacCommand.sections) { noteButton($0) } }
      }
      .disabled(blocked || app.writingNote == nil)
    }
    CommandMenu("Insert") {
      if let note = app.writingNote { InsertItems(note: note) } else { Text("Open a note first") }
    }
    CommandMenu("Table") {
      if let note = app.writingNote, note.isInTable { TableItems(note: note) } else { Text("Click in a table first") }
    }
  }
}
