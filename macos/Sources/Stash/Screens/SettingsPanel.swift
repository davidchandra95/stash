import StashModel
import StashStorage
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
  case appearance, writing, defaults, notifications, calendar, sync, shortcuts
  var id: Self { self }
  var title: String { rawValue.capitalized }
  var symbol: String {
    switch self {
    case .appearance: "palette"
    case .writing: "type"
    case .defaults: "file-text"
    case .notifications: "bell"
    case .calendar: "calendar-days"
    case .sync: "refresh-cw"
    case .shortcuts: "keyboard"
    }
  }
}

struct SettingsPanel: View {
  let app: AppModel
  @State private var query = ""
  @State private var searchFocus: FieldFocus = .none

  private var list: SettingsList { SettingsList(app: app) }
  private var words: [Substring] { query.split(whereSeparator: \.isWhitespace) }
  private var found: [Setting] {
    SettingsPage.allCases.flatMap { page in
      list.settings(page).filter { setting in words.allSatisfy { "\(page.title) \(setting.title) \(setting.details)".localizedStandardContains($0) } }
    }
  }
  var body: some View {
    HStack(spacing: 0) {
      sidebar
      VStack(spacing: 0) {
        HStack {
          Text(words.isEmpty ? app.settingsPage.title : "Results").font(.interface(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
          Spacer()
          IconButton(title: "Close", symbol: "x") { app.dismissOverlay() }.keyboardShortcut(.cancelAction)
        }
        .padding(.leading, 28).padding(.trailing, 18).padding(.top, 16).padding(.bottom, 6)
        StashScrollView {
          VStack(alignment: .leading, spacing: 0) {
            if words.isEmpty {
              page
            } else {
              ForEach(found) { $0 }
              if found.isEmpty { Text("No settings match.").settingsNote() }
            }
          }
          .padding(.horizontal, 28).padding(.bottom, 28)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(words.isEmpty ? app.settingsPage.rawValue : "")
        .pageReveal(on: app.settingsPage)
      }
    }
    .foregroundStyle(Color.ink)
    .frame(maxWidth: 880)
    .floating(radius: 20)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Settings")
    .task { await app.reminders.refresh() }
  }
  @ViewBuilder private var page: some View {
    if app.settingsPage == .sync, let storage = app.storage {
      SyncSettings(app: app, storage: storage)
    } else if app.settingsPage == .sync {
      Text("This is the sample. It isn’t saved, so there is nothing to sync.").settingsNote()
    } else {
      if app.settingsPage == .shortcuts {
        Text("Click a shortcut to change it, clear it, or restore its default.").settingsNote().padding(.vertical, 10)
      }
      ForEach(list.settings(app.settingsPage)) { $0 }
    }
  }
  private var sidebar: some View {
    VStack(spacing: 2) {
      InputField(text: $query, placeholder: "Search settings", onFocus: { searchFocus = $0 }, onKey: { key, _ in
        guard key == .escape else { return false }
        if query.isEmpty { app.dismissOverlay() } else { query = "" }
        return true
      })
      .padding(.horizontal, 10).frame(height: 36)
      .background(Color.raised, in: .rect(cornerRadius: CornerRadius.field))
      .overlay(FieldOutline(focus: searchFocus, resting: .raisedLine))
      .padding(.bottom, 10)
      ForEach(SettingsPage.allCases) { page in
        let isOn = app.settingsPage == page && words.isEmpty
        Button { (app.settingsPage, query) = (page, "") } label: {
          Hoverable { isHovered in
            HStack(spacing: 10) {
              Icon(page.symbol)
              Text(page.title).font(.interface(size: 15, weight: .medium))
              Spacer(minLength: 0)
            }
            .foregroundStyle(isOn ? Color.paper : .ink)
            .padding(.horizontal, 10).frame(height: 36)
            .background(isOn ? Color.ink : isHovered ? .raisedHover : .clear, in: .rect(cornerRadius: CornerRadius.listRow))
            .contentShape(.rect(cornerRadius: CornerRadius.listRow))
          }
        }
        .buttonStyle(.stashPlain).focusable(false)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 12).padding(.vertical, 16)
    .frame(width: 212)
    .background(Color.raisedFill)
  }
}

/// One setting: what it is on the left, how it is set on the right.
struct SettingRow<Control: View>: View {
  let title: String
  var details = ""
  @ViewBuilder let control: Control
  var body: some View {
    HStack(spacing: 18) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.interface(size: 15))
        if !details.isEmpty { Text(details).font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(2) }
      }
      Spacer(minLength: 0)
      control
    }
    .padding(.vertical, 6)
    .frame(minHeight: 52)
  }
}
extension View {
  func settingsNote() -> some View {
    font(.interface(size: 14)).lineSpacing(3).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: Sync

extension SyncState {
  /// "Synced 5 min ago", or what is the case instead.
  func summary(now: Date = Date()) -> String {
    if isRunning { return "Syncing…" }
    if !isConnected { return "Sync is off" }
    if isPaused { return "Automatic sync paused" }
    if problem != nil { return "Couldn’t sync" }
    guard let lastSync else { return "Not synced yet" }
    let ago = lastSync.ago(from: now)
    return "Synced " + (ago.first?.isLetter == true ? ago.lowercased() : ago)
  }
  /// "3 changes to send". Empty without any.
  var waiting: String { pending == 0 || isRunning ? "" : "\(pending) change\(pending == 1 ? "" : "s") to send" }
  var serverName: String {
    guard let url = URL(string: server), let host = url.host() else { return server }
    return url.port.map { "\(host):\($0)" } ?? host
  }
}

private struct AutomaticSwitch: View {
  let storage: Storage
  static let usual = 5
  var body: some View {
    Toggle(
      "Sync automatically",
      isOn: Binding(get: { storage.sync.minutes > 0 }, set: { storage.setAutomaticSync(minutes: $0 ? Self.usual : 0) })
    )
    .toggleStyle(SwitchStyle())
  }
}

/// The problem and the warnings of the last sync.
private struct SyncMessages: View {
  let sync: SyncState
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let problem = sync.problem { message(problem, "circle-alert", .late) }
      ForEach(Array(sync.warnings.enumerated()), id: \.offset) { message($1, "triangle-alert", Color(hex: 0xc77700)) }
    }
  }
  private func message(_ text: String, _ symbol: String, _ color: Color) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Icon(symbol, size: 16).foregroundStyle(color).accessibilityHidden(true)
      Text(text).font(.interface(size: 14)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      Spacer(minLength: 0)
    }
  }
}

/// In the top bar: how syncing is going, and starting it.
struct SyncButton: View {
  let app: AppModel
  let storage: Storage
  @State private var isOpen = false
  var body: some View {
    let sync = storage.sync
    IconButton(title: sync.summary(), symbol: "refresh-cw", isOn: isOpen, isTurning: sync.isRunning) { isOpen.toggle() }
      .overlay(alignment: .topTrailing) {
        if sync.problem != nil { Circle().fill(Color.late).frame(width: 8, height: 8).padding(6).allowsHitTesting(false).accessibilityHidden(true) }
      }
      .popover(isPresented: $isOpen, arrowEdge: .bottom) {
        SyncPopover(storage: storage, sync: app.sync) {
          isOpen = false
          app.showSettings(.sync)
        }
      }
  }
}
struct SyncPopover: View {
  let storage: Storage
  let sync: () -> Void
  let showSettings: () -> Void
  var body: some View {
    let state = storage.sync
    VStack(alignment: .leading, spacing: 0) {
      Text("Sync").font(.interface(size: 14, weight: .semibold)).foregroundStyle(Color.secondaryInk).padding(.horizontal, 10).padding(.vertical, 6)
      if state.isConnected {
        row("Your server") {
          VStack(alignment: .trailing, spacing: 1) {
            Text(state.summary())
            if !state.waiting.isEmpty { Text(state.waiting) }
          }
          .font(.interface(size: 14)).foregroundStyle(Color.secondaryInk).monospacedDigit().fixedSize()
        }
        row("Automatic") { AutomaticSwitch(storage: storage) }
        if state.problem != nil || !state.warnings.isEmpty { SyncMessages(sync: state).padding(.horizontal, 10).padding(.vertical, 6) }
        item("Sync now", "refresh-cw", sync).disabled(state.isRunning)
        item("Sync settings", "settings-2", showSettings)
      } else {
        Text("Keep your notes, tasks and habits the same on your devices, with a server of your own.").settingsNote()
          .padding(.horizontal, 10).padding(.bottom, 10)
        item("Set up sync", "refresh-cw", showSettings)
      }
    }
    .foregroundStyle(Color.ink)
    .padding(DropdownList.inset)
    .frame(width: 300)
    .background(Color.raised).dropdownPresentation()
    .task { await storage.refreshSync() }
  }
  private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
    HStack(spacing: 18) {
      Text(title).font(.interface(size: 15)).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 0)
      control()
    }
    .padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: 44)
  }
  private func item(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      MenuRowLabel {
        Icon(symbol, size: IconSize.compact)
        Text(title).font(DropdownList.rowFont)
        Spacer(minLength: 0)
      }
    }
    .buttonStyle(.menuRow()).focusable(false)
  }
}

private struct SyncSettings: View {
  let app: AppModel
  let storage: Storage
  @State private var editingConnection = false
  var body: some View {
    let sync = storage.sync
    VStack(alignment: .leading, spacing: 0) {
      if sync.isConnected {
        SettingRow(title: "Your server", details: sync.serverName) {
          HStack(spacing: 12) {
            if !editingConnection && !sync.needsCredentials { Text("Connected").font(.interface(size: 14)).foregroundStyle(Color.secondaryInk) }
            Button(editingConnection ? "Cancel" : "Edit connection") { editingConnection.toggle() }.buttonStyle(BlockButtonStyle(isRaised: true)).disabled(sync.isRunning)
          }
        }
        if editingConnection {
          SyncConnectionForm(storage: storage) { editingConnection = false }.padding(.vertical, 10)
        }
        SettingRow(title: "Sync automatically", details: "Every \(sync.minutes > 0 ? sync.minutes : AutomaticSwitch.usual) minutes, once you pause for a moment") {
          AutomaticSwitch(storage: storage)
        }
        SettingRow(title: sync.summary(), details: sync.waiting) {
          Button("Sync now", action: app.sync).buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(sync.isRunning)
        }
        SyncMessages(sync: sync).padding(.top, 6)
      } else {
        Text("Connect to your sync server, then choose Sync now to sync your library.")
          .settingsNote().padding(.bottom, 16)
        SyncConnectionForm(storage: storage) {}
      }
    }
    .task { await storage.refreshSync() }
  }
}

private struct SyncConnectionForm: View {
  let storage: Storage
  let done: () -> Void
  private enum Field { case server, apiKey }
  @State private var server = ""
  @State private var apiKey = ""
  @State private var isBusy = false
  @State private var problem: String?
  @FocusState private var focus: Field?

  private var canSubmit: Bool {
    !isBusy && !storage.sync.isRunning && !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      field("Server URL", .server) { TextField("Server URL", text: $server, prompt: Text(verbatim: "https://stash.example.com")).autocorrectionDisabled() }
      field("API key", .apiKey) { SecureField("API key", text: $apiKey, prompt: Text("Paste the key from your server")) }
      Text("Saved in your Mac’s Keychain.")
        .font(.interface(size: 13)).foregroundStyle(Color.secondaryInk).padding(.leading, 96)
      if let problem {
        Text(problem).font(InterfaceType.message).foregroundStyle(Color.late).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          .padding(.leading, 96)
      }
      Button(isBusy ? "Connecting…" : "Connect", action: submit)
        .buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(!canSubmit)
        .padding(.leading, 96).padding(.top, 6)
    }
    .onSubmit(submit)
    .task {
      server = storage.sync.server
      // The panel has to be on screen first.
      try? await Task.sleep(for: .milliseconds(100))
      focus = server.isEmpty ? .server : .apiKey
    }
  }
  private func field(_ title: String, _ field: Field, @ViewBuilder _ input: () -> some View) -> some View {
    HStack(spacing: 12) {
      Text(title).font(.interface(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 84, alignment: .leading).accessibilityHidden(true)
      input()
        .accessibilityLabel(title)
        .textFieldStyle(.plain).font(.interface(size: 15)).focused($focus, equals: field).disabled(isBusy)
        .padding(.horizontal, Spacing.fieldInset).frame(height: 38)
        .background(Color.raisedFill, in: .rect(cornerRadius: CornerRadius.field))
        .fieldOutline(isFocused: focus == field)
        .contentShape(.rect).onTapGesture { focus = field }
    }
    .frame(maxWidth: 470)
  }
  private func submit() {
    guard canSubmit else { return }
    (isBusy, problem) = (true, nil)
    Task {
      do {
        try await storage.connect(server: server, apiKey: apiKey)
        apiKey = ""
        done()
      } catch {
        problem = error.localizedDescription
      }
      isBusy = false
    }
  }
}
