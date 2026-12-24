import AppKit
import StashModel
import SwiftUI

struct MainWindow: View {
  let app: AppModel
  @Environment(\.accessibilityReduceMotion) private var reducesMotion

  private enum Page: Equatable {
    case area(Area), project(String), shelf, note(String), pdf(String)
  }

  private var page: Page {
    if let reader = app.pdfs.reader { return .pdf(reader.item.id) }
    if let note = app.noteID { return .note(note) }
    if let project = app.projectID { return .project(project) }
    if app.pdfs.showingLibrary { return .shelf }
    return .area(app.area)
  }

  var body: some View {
    VStack(spacing: 0) {
      // Pages scroll under the title bar area, so the bar has to be above them to get its clicks.
      if let reader = app.pdfs.reader { PDFBar(app: app, reader: reader).zIndex(1) }
      else if app.isFocusMode, app.note != nil { FocusBar(app: app).zIndex(1) }
      else if let note = app.note, let entry = app.library.note(note.id) {
        NoteBar(app: app, note: entry).zIndex(1)
      } else { TopBar(app: app).zIndex(1) }
      // Keep one strip alive when moving between notes and PDFs.
      if app.pdfs.reader != nil || app.note != nil {
        if !app.isFocusMode, app.tabs.count + app.pdfs.tabs.count > 1 { TabRow(app: app) }
        if !app.isFocusMode || app.pdfs.reader != nil { Divider().overlay(Color.line) }
      }
      ZStack {
        if let reader = app.pdfs.reader {
          PDFWorkspace(app: app, reader: reader).id(ObjectIdentifier(reader))
        } else if let note = app.note {
          NoteWorkspace(app: app, note: note)
        } else {
          switch app.area {
          case .home: HomeScreen(app: app)
          case .notes:
            if app.pdfs.showingLibrary { PDFShelf(app: app) } else { NotesScreen(app: app) }
          case .tasks: TasksScreen(app: app)
          case .projects:
            if let project = app.library.project(app.projectID) {
              ProjectScreen(app: app, project: project).id(project.id)
            } else {
              ProjectsScreen(app: app)
            }
          case .calendar: CalendarScreen(app: app)
          case .habits: HabitsScreen(app: app)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .pageReveal(on: page)
      .clipped()
    }
    .overlay(alignment: .bottom) {
      Messages(app: app, place: .main).padding(.bottom, app.note == nil && app.pdfs.reader == nil ? 26 : 84)
    }
    .overlayPreferenceValue(CreationAnchors.self) { anchors in
      if let overlay = app.overlay {
        GeometryReader { window in
          let creating = overlay == .project || overlay == .editProject || overlay == .habit || overlay == .filter
          let source = anchors[app.creationOrigin].map { window[$0] }
          ZStack(alignment: .top) {
            if creating {
              Button { app.dismissOverlay() } label: { Color.clear.contentShape(.rect) }
                .buttonStyle(.plain).focusable(false).accessibilityHidden(true)
            } else {
              Color.black.opacity(0.22).onTapGesture { app.dismissOverlay() }.accessibilityHidden(true)
            }
            Group {
              switch overlay {
              case .quickAdd: QuickAdd(app: app).padding(.top, window.size.height * 0.18)
              case .project, .editProject, .habit, .filter:
                CreationPlacement(source: source) {
                  if (overlay == .project || overlay == .editProject), let project = app.editedProject {
                    ProjectForm(app: app, project: project, editing: overlay == .editProject)
                  } else if overlay == .habit, let habit = app.editedHabit {
                    HabitForm(app: app, habit: habit)
                  } else if overlay == .filter, let filter = app.editedFilter {
                    FilterForm(app: app, filter: filter)
                  }
                }
              case .settings: SettingsPanel(app: app).frame(maxHeight: min(640, window.size.height * 0.86)).padding(.top, window.size.height * 0.07)
              case .search, .bodySearch: SearchPanel(app: app).padding(.top, window.size.height * 0.12)
              }
            }
            .padding(.horizontal, creating ? 0 : 24)
            .accessibilityAddTraits(.isModal)
          }
        }
        .id(app.overlayNumber)
        .transition(.opacity)
      }
    }
    .animation(.easeOut(duration: 0.12), value: app.overlayNumber)
    .animation(.easeOut(duration: 0.12), value: app.overlay)
    .messageMotion(app, isOff: !app.preferences.hasMotion || reducesMotion)
    .environment(\.showsCounts, app.preferences.showsCounts)
    .environment(\.calendarFirstWeekday, app.calendar.options.firstWeekday)
    .font(.interface(size: NSFont.systemFontSize))
    .environment(app.reminders)
    .foregroundStyle(Color.ink)
    .background(Color.paper)
    .tint(.accent)
    .ignoresSafeArea()
    .background(WindowReader { app.window = $0 } close: { app.closeMain() })
    .overlay(alignment: .topTrailing) {
      @Bindable var app = app
      Color.clear.frame(width: 80, height: 46).allowsHitTesting(false)
        .notebookPopover(app, draft: $app.notebookBeingNamed).padding(.trailing, 14)
    }
    .confirmationDialog(
      "Delete “\(app.projectBeingDeleted?.name ?? "")”?",
      isPresented: Binding(get: { app.projectBeingDeleted != nil }, set: { if !$0 { app.projectBeingDeleted = nil } }),
      presenting: app.projectBeingDeleted
    ) { project in
      Button("Move Tasks to Inbox") { app.deleteProject(project.id, withTasks: false) }
      Button("Delete Tasks Too", role: .destructive) { app.deleteProject(project.id, withTasks: true) }
      Button("Cancel", role: .cancel) {}
    } message: { project in
      let tasks = app.library.tasks(in: project.id), open = tasks.count(where: \.isOpen)
      Text("It has \(open) open and \(tasks.count - open) closed \(tasks.count == 1 ? "task" : "tasks").")
    }
    .confirmationDialog(
      "Delete “\(app.notebookBeingDeleted?.name ?? "")”?",
      isPresented: Binding(get: { app.notebookBeingDeleted != nil }, set: { if !$0 { app.notebookBeingDeleted = nil } }),
      presenting: app.notebookBeingDeleted
    ) { notebook in
      let hasChildren = !app.library.children(of: notebook.id).isEmpty
      Button("Keep Its Notes") { app.deleteNotebook(notebook.id, .init()) }
      Button(hasChildren ? "Delete Everything in It" : "Move Its Notes to Trash", role: .destructive) {
        app.deleteNotebook(notebook.id, .init(includesChildren: true, trashesNotes: true))
      }
      Button("Cancel", role: .cancel) {}
    } message: { notebook in Text(app.contents(of: notebook)) }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in Task { await app.save() } }
  }
}

/// Sets up the window: no title, and window buttons centered in the top bar.
struct WindowReader: NSViewRepresentable {
  let found: (NSWindow) -> Void
  /// Instead of closing the window.
  var close: (() -> Void)?
  init(found: @escaping (NSWindow) -> Void, close: (() -> Void)? = nil) { (self.found, self.close) = (found, close) }
  final class Reader: NSView {
    var found: ((NSWindow) -> Void)?
    var close: (() -> Void)?
    @objc private func closeWindow() { close?() }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard let window else { return }
      if window.toolbar == nil { window.toolbar = NSToolbar() }
      window.toolbarStyle = .unified
      window.titlebarSeparatorStyle = .none
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.styleMask.insert(.fullSizeContentView)
      if close != nil, let button = window.standardWindowButton(.closeButton) { (button.target, button.action) = (self, #selector(closeWindow)) }
      found?(window)
    }
  }
  func makeNSView(context: Context) -> Reader {
    let view = Reader()
    (view.found, view.close) = (found, close)
    return view
  }
  func updateNSView(_ view: Reader, context: Context) {}
}

/// Moves the window like a title bar does.
struct WindowHandle: NSViewRepresentable {
  final class Handle: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
      if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
    }
  }
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ view: Handle, context: Context) {}
}

/// Takes the place of the top bar in focus mode. Its button shows itself under the pointer.
struct FocusBar: View {
  let app: AppModel
  var body: some View {
    Hoverable { isHovered in
      HStack {
        Spacer()
        IconButton(title: app.commandHelp("Leave focus mode", .focus), symbol: "minimize-2") { app.isFocusMode = false }
          .opacity(isHovered ? 1 : 0.35)
      }
      .padding(.horizontal, 14)
      .frame(height: 56)
      .background { WindowHandle().background(Color.paper) }
    }
  }
}

private struct TopBar: View {
  let app: AppModel

  var body: some View {
    ViewThatFits(in: .horizontal) {
      content(showsLabels: true)
      // Too narrow for all names, only the open area keeps its name.
      content(showsLabels: false)
    }
    .frame(height: 56)
    .background { WindowHandle().background(Color.paper) }
  }
  private func content(showsLabels: Bool) -> some View {
    HStack(spacing: 12) {
      Color.clear.frame(width: 84, height: 1).frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 2) {
        ForEach(Area.allCases) { area in
          let isOn = app.area == area
          Button { app.show(area) } label: {
            Hoverable { isHovered in
              HStack(spacing: 7) {
                Icon(area.symbol)
                if showsLabels || isOn { Text(area.title).font(.interface(size: 15, weight: .semibold)).fixedSize() }
              }
              .foregroundStyle(isHovered ? Color.ink : .secondaryInk)
              .padding(.horizontal, 13)
              .frame(height: 36)
              .tabTarget(isOn, fill: isHovered ? .fill : .clear)
              .contentShape(.capsule)
            }
          }
          .buttonStyle(.stashPlain)
          .focusable(false)
          .help(area.title)
          .accessibilityLabel(area.title)
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
      .slidingCapsule(selection: app.area)
      .fixedSize()
      HStack(spacing: Spacing.toolbar) {
        IconButton(title: app.commandHelp("Search", .quickOpen), symbol: "search") { app.present(.search) }
        BellButton(app: app)
        if let storage = app.storage { SyncButton(app: app, storage: storage) }
        IconButton(title: app.commandHelp("Settings", .settings), symbol: "settings-2") { app.showSettings() }
        Dropdown {
          [
            MenuChoice("Note", "notebook-pen") { app.newNote() },
            MenuChoice("Task", "circle-check") { app.present(.quickAdd) },
            MenuChoice("Project…", "target") { app.newProject() },
            MenuChoice("Habit…", "flame") { app.newHabit() },
            MenuChoice("Notebook…", "notebook") { app.newNotebook() },
            MenuChoice("Import PDF…", "file-type", enabled: app.storage != nil && !app.pdfs.importing) { app.choosePDF() },
          ]
        } label: {
          HStack(spacing: 7) {
            Icon("plus")
            Text("New").font(.interface(size: 15, weight: .semibold))
          }
          .foregroundStyle(Color.paper)
          .padding(.horizontal, Spacing.buttonInset)
          .frame(height: 36)
          .background(Color.ink, in: .rect(cornerRadius: CornerRadius.button))
          .contentShape(.rect(cornerRadius: CornerRadius.button))
          .accessibilityElement(children: .ignore)
        }
        .fixedSize()
        .accessibilityLabel("New")
        .creationAnchor(.toolbar)
      }
      .fixedSize()
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(.horizontal, 14)
  }
}

/// Stays until everything is saved.
private struct ProblemView: View {
  let problem: String
  let retry: () -> Void
  var body: some View {
    HStack(spacing: 14) {
      Icon("triangle-alert").foregroundStyle(Color(hex: 0xf5ae00)).accessibilityHidden(true)
      Text("Not saved. \(problem)").lineLimit(3)
      Button("Try Again", action: retry).buttonStyle(.stashPlain).fontWeight(.bold).focusable(false).fixedSize()
    }
    .pill()
  }
}

/// What was just done, and what could not be saved.
struct Messages: View {
  let app: AppModel
  let place: Toast.Place
  var body: some View {
    VStack(spacing: 10) {
      if let toast = app.toast, toast.place == place { ToastView(toast: toast, undo: app.undoToast, dismiss: app.dismissToast).transition(.opacity) }
      if let storage = app.storage, let title = storage.conflictTitle {
        HStack(spacing: 12) {
          Icon("triangle-alert")
          VStack(alignment: .leading, spacing: 3) {
            Text("“\(title)”  \(storage.conflictReason ?? "")").lineLimit(2)
            Text("Keep Both saves a separate copy in Stash and reloads the file.")
              .font(InterfaceType.supporting).fixedSize(horizontal: false, vertical: true)
          }
          Button("Keep Both") {
            app.folderTask { try await $0.keepBoth() }
          }.buttonStyle(.stashPlain).fontWeight(.bold).disabled(storage.workingOnFolder).fixedSize()
        }.pill()
      } else if let storage = app.storage, let problem = storage.problem {
        ProblemView(problem: problem) { Task { await storage.retry() } }.transition(.opacity)
      }
    }
  }
}
extension View {
  func messageMotion(_ app: AppModel, isOff: Bool) -> some View {
    animation(.easeOut(duration: 0.15), value: app.toast?.id)
      .animation(.easeOut(duration: 0.15), value: app.storage?.problem)
      .transaction { if isOff { $0.animation = nil } }
      .environment(\.navigationMotion, !isOff)
  }
}

private struct ToastView: View {
  let toast: Toast
  let undo: () -> Void
  let dismiss: () -> Void
  var body: some View {
    HStack(spacing: 14) {
      Text(toast.message).lineLimit(2)
      if let view = toast.viewCapture {
        Button("View in note") { dismiss(); view() }.buttonStyle(.stashPlain).fontWeight(.bold).focusable(false)
      }
      if toast.undo != nil {
        Button(toast.action, action: undo).buttonStyle(.stashPlain).fontWeight(.bold).focusable(false)
      }
      if toast.viewCapture != nil {
        Button(action: dismiss) { Icon("x", size: 14) }.buttonStyle(.stashPlain).accessibilityLabel("Dismiss")
      }
    }
    .pill()
  }
}
extension View {
  fileprivate func pill() -> some View {
    font(.interface(size: 14, weight: .medium))
      .foregroundStyle(.white)
      .padding(.horizontal, 18).padding(.vertical, 8)
      .frame(minHeight: 42)
      .background(Color.dock, in: .rect(cornerRadius: 21))
      .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
      .frame(maxWidth: 520)
  }
}
