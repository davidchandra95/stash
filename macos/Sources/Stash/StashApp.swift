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

  func applicationDidFinishLaunching(_ notification: Notification) {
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
      Text("Your library could not be opened").font(.system(size: 24, weight: .bold))
      Text(reason).font(.system(size: 15)).foregroundStyle(Color.secondaryInk).multilineTextAlignment(.center)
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

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Group {
        Button("New Note") { app.newNote() }.keyboardShortcut("n")
        Button("New Task") { app.present(.quickAdd) }.keyboardShortcut("n", modifiers: [.command, .shift])
        Button("New Project…") { app.newProject() }
        Button("New Habit…") { app.newHabit() }
      }
      .disabled(!isReady)
    }
    CommandGroup(replacing: .appSettings) {
      Group {
        Button("Settings…") { app.showSettings() }.keyboardShortcut(",")
      }
      .disabled(!isReady)
    }
    CommandGroup(replacing: .saveItem) {
      Button(app.noteID == nil || app.keyNoteID != nil ? "Close" : "Close Tab") {
        if let id = app.keyNoteID { app.noteWindows[id]?.window.performClose(nil) } else if let id = app.noteID { app.closeTab(id) } else { app.closeMain() }
      }
      .keyboardShortcut("w")
      Button("Open Note in New Window") { if let id = app.writingNote?.id { app.openInWindow(id) } }
        .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(app.writingNote == nil || app.keyNoteID != nil)
      Divider()
      Button("Export All Notes…") { app.export(notebook: nil) }.disabled(!isReady)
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
        Button("Find in Note…") { app.findInNote() }.keyboardShortcut("f")
        Button("Find and Replace…") { app.findInNote(replacing: true) }.keyboardShortcut("f", modifiers: [.command, .option])
        Button("Find Next") { app.moveMatch(1) }.keyboardShortcut("g")
        Button("Find Previous") { app.moveMatch(-1) }.keyboardShortcut("g", modifiers: [.command, .shift])
      }
      .disabled(app.writingNote == nil || app.keyNoteID == nil && app.overlay != nil)
    }
    CommandGroup(before: .toolbar) {
      Group {
        Button("Search Everything") { app.present(.search) }.keyboardShortcut("k")
        Divider()
        ForEach(Array(Area.allCases.enumerated()), id: \.element) { index, area in
          Button(area.title) { app.show(area) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
        }
        Divider()
        Button("Back") { if app.noteID != nil { app.goBack() } else { app.closeProject() } }
          .keyboardShortcut("[").disabled(app.keyNoteID != nil || app.noteID == nil && app.projectID == nil)
        Button(app.showsNoteList ? "Hide Note List" : "Show Note List") { app.showsNoteList.toggle() }
          .keyboardShortcut("\\").disabled(isOutsideNote)
        Button(app.notePane == .info ? "Hide Note Info" : "Show Note Info") { app.toggle(.info) }
          .keyboardShortcut("i", modifiers: [.command, .option]).disabled(isOutsideNote)
        Button(app.isFocusMode ? "Leave Focus Mode" : "Focus Mode") { app.isFocusMode.toggle() }
          .keyboardShortcut(".").disabled(isOutsideNote)
        Divider()
      }
      .disabled(!isReady)
    }
    CommandMenu("Format") {
      Group {
        Button("Bold") { app.writingNote?.view.toggleBold(nil) }.keyboardShortcut("b")
        Button("Italic") { app.writingNote?.view.toggleItalic(nil) }.keyboardShortcut("i")
        Button("Underline") { app.writingNote?.view.toggleUnderline(nil) }.keyboardShortcut("u")
        Divider()
        ForEach(BlockFormat.allCases) { format in
          Button(format.title) { app.writingNote?.apply(format) }
        }
      }
      .disabled(app.writingNote == nil)
    }
    CommandMenu("Insert") {
      if let note = app.writingNote { InsertItems(note: note) } else { Text("Open a note first") }
    }
    CommandMenu("Table") {
      if let note = app.writingNote, note.isInTable { TableItems(note: note) } else { Text("Click in a table first") }
    }
  }
}
