import StashModel
import StashStorage
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
  case appearance, writing, defaults, notifications, calendar, sync, shortcuts
  var id: Self { self }
  var title: String { rawValue.capitalized }
  var symbol: String {
    switch self {
    case .appearance: "paintpalette"
    case .writing: "textformat"
    case .defaults: "doc.text"
    case .notifications: "bell"
    case .calendar: "calendar"
    case .sync: "arrow.triangle.2.circlepath"
    case .shortcuts: "keyboard"
    }
  }
}

struct SettingsPanel: View {
  let app: AppModel
  @State private var query = ""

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
          Text(words.isEmpty ? app.settingsPage.title : "Results").font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
          Spacer()
          IconButton(title: "Close", symbol: "xmark") { app.dismissOverlay() }.keyboardShortcut(.cancelAction)
        }
        .padding(.leading, 28).padding(.trailing, 18).padding(.top, 16).padding(.bottom, 6)
        ScrollView {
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
      ForEach(list.settings(app.settingsPage)) { $0 }
    }
  }
  private var sidebar: some View {
    VStack(spacing: 2) {
      InputField(text: $query, placeholder: "Search settings", onKey: { key, _ in
        guard key == .escape else { return false }
        if query.isEmpty { app.dismissOverlay() } else { query = "" }
        return true
      })
      .padding(.horizontal, 10).frame(height: 36)
      .background(Color.raised, in: .rect(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.raisedLine))
      .padding(.bottom, 10)
      ForEach(SettingsPage.allCases) { page in
        let isOn = app.settingsPage == page && words.isEmpty
        Button { (app.settingsPage, query) = (page, "") } label: {
          Hoverable { isHovered in
            HStack(spacing: 10) {
              Image(systemName: page.symbol).font(.system(size: 14, weight: .medium)).frame(width: 18)
              Text(page.title).font(.system(size: 15, weight: .medium))
              Spacer(minLength: 0)
            }
            .foregroundStyle(isOn ? Color.paper : .ink)
            .padding(.horizontal, 10).frame(height: 36)
            .background(isOn ? Color.ink : isHovered ? .raisedHover : .clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect(cornerRadius: 9))
          }
        }
        .buttonStyle(.plain).focusable(false)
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
        Text(title).font(.system(size: 15))
        if !details.isEmpty { Text(details).font(.system(size: 13)).foregroundStyle(Color.secondaryInk).lineLimit(2) }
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
    font(.system(size: 14)).lineSpacing(3).foregroundStyle(Color.secondaryInk).fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: Sync

extension SyncState {
  /// "Synced 5 min ago", or what is the case instead.
  func summary(now: Date = Date()) -> String {
    if isRunning { return "Syncing…" }
    if !isConnected { return "Sync is off" }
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
      if let problem = sync.problem { message(problem, "exclamationmark.circle.fill", .late) }
      ForEach(Array(sync.warnings.enumerated()), id: \.offset) { message($1, "exclamationmark.triangle.fill", Color(hex: 0xc77700)) }
    }
  }
  private func message(_ text: String, _ symbol: String, _ color: Color) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color).accessibilityHidden(true)
      Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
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
    IconButton(title: sync.summary(), symbol: "arrow.triangle.2.circlepath", isOn: isOpen) { isOpen.toggle() }
      .symbolEffect(.rotate, options: .repeat(.continuous), isActive: sync.isRunning)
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
      Text("Sync").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.secondaryInk).padding(.horizontal, 10).padding(.vertical, 6)
      if state.isConnected {
        row("Your server") {
          VStack(alignment: .trailing, spacing: 1) {
            Text(state.summary())
            if !state.waiting.isEmpty { Text(state.waiting) }
          }
          .font(.system(size: 14)).foregroundStyle(Color.secondaryInk).monospacedDigit().fixedSize()
        }
        row("Automatic") { AutomaticSwitch(storage: storage) }
        if state.problem != nil || !state.warnings.isEmpty { SyncMessages(sync: state).padding(.horizontal, 10).padding(.vertical, 6) }
        item("Sync now", "arrow.triangle.2.circlepath", sync).disabled(state.isRunning).opacity(state.isRunning ? 0.4 : 1)
        item("Sync settings", "gearshape", showSettings)
      } else {
        Text("Keep your notes, tasks and habits the same on your devices, with a server of your own.").settingsNote()
          .padding(.horizontal, 10).padding(.bottom, 10)
        item("Set up sync", "arrow.triangle.2.circlepath", showSettings)
      }
    }
    .foregroundStyle(Color.ink)
    .padding(7)
    .frame(width: 300)
    .background(Color.raised)
    .task { await storage.refreshSync() }
  }
  private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
    HStack(spacing: 18) {
      Text(title).font(.system(size: 15)).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 0)
      control()
    }
    .padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: 44)
  }
  private func item(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 18)
        Text(title).font(.system(size: 15))
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10).frame(height: 36)
    }
    .buttonStyle(RowButtonStyle(radius: 9, isRaised: true)).focusable(false)
  }
}

private struct SyncSettings: View {
  let app: AppModel
  let storage: Storage
  /// Signing in again, for example after the password changed.
  @State private var signsIn = false
  var body: some View {
    let sync = storage.sync
    VStack(alignment: .leading, spacing: 0) {
      if sync.isConnected {
        SettingRow(title: "Your server", details: sync.serverName) {
          HStack(spacing: 12) {
            if !signsIn { Text("Connected").font(.system(size: 14)).foregroundStyle(Color.secondaryInk) }
            Button(signsIn ? "Cancel" : "Sign in again") { signsIn.toggle() }.buttonStyle(BlockButtonStyle(isRaised: true)).disabled(sync.isRunning)
          }
        }
        if signsIn {
          SignInForm(storage: storage) { signsIn = false }.padding(.vertical, 10)
        }
        SettingRow(title: "Sync automatically", details: "Every \(sync.minutes > 0 ? sync.minutes : AutomaticSwitch.usual) minutes, once you pause for a moment") {
          AutomaticSwitch(storage: storage)
        }
        SettingRow(title: sync.summary(), details: sync.waiting) {
          Button("Sync now", action: app.sync).buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(sync.isRunning).opacity(sync.isRunning ? 0.4 : 1)
        }
        SyncMessages(sync: sync).padding(.top, 6)
      } else {
        Text("Keep your notes, tasks, projects and habits the same on all your devices, with a server of your own. Nothing is sent until you press Sync now.")
          .settingsNote().padding(.bottom, 16)
        SignInForm(storage: storage) {}
      }
    }
    .task { await storage.refreshSync() }
  }
}

private struct SignInForm: View {
  let storage: Storage
  let done: () -> Void
  private enum Field { case server, username, password, token }
  @State private var server = ""
  @State private var username = ""
  @State private var password = ""
  @State private var token = ""
  @State private var usesToken = false
  @State private var isBusy = false
  @State private var problem: String?
  @FocusState private var focus: Field?

  private var canSubmit: Bool {
    let isFilled = usesToken ? !token.isEmpty : !username.isEmpty && !password.isEmpty
    return !isBusy && !server.isEmpty && isFilled
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      field("Server", .server) { TextField("Server", text: $server, prompt: Text(verbatim: "https://stash.example.com")).autocorrectionDisabled() }
      if usesToken {
        field("Token", .token) { SecureField("Device token", text: $token, prompt: Text("Made on the server")) }
      } else {
        field("Username", .username) { TextField("Username", text: $username, prompt: Text("")).textContentType(.username).autocorrectionDisabled() }
        field("Password", .password) { SecureField("Password", text: $password, prompt: Text("")).textContentType(.password) }
      }
      Text(usesToken ? "The token is kept in your Mac’s Keychain." : "Your password isn’t saved. This Mac keeps its own key in the Keychain.")
        .font(.system(size: 13)).foregroundStyle(Color.secondaryInk).padding(.leading, 96)
      if let problem {
        Text(problem).font(.system(size: 14)).foregroundStyle(Color.late).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          .padding(.leading, 96)
      }
      HStack(spacing: 8) {
        Button(isBusy ? "Connecting…" : usesToken ? "Connect" : "Sign in", action: submit)
          .buttonStyle(BlockButtonStyle(isPrimary: true)).disabled(!canSubmit).opacity(canSubmit ? 1 : 0.4)
        Button(usesToken ? "Use a password" : "Use a device token") {
          (usesToken, problem) = (!usesToken, nil)
        }
        .buttonStyle(BlockButtonStyle(isRaised: true)).disabled(isBusy)
      }
      .padding(.leading, 96).padding(.top, 6)
    }
    .onSubmit(submit)
    .task {
      server = storage.sync.server
      // The panel has to be on screen first.
      try? await Task.sleep(for: .milliseconds(100))
      focus = server.isEmpty ? .server : .username
    }
  }
  private func field(_ title: String, _ field: Field, @ViewBuilder _ input: () -> some View) -> some View {
    HStack(spacing: 12) {
      Text(title).font(.system(size: 14)).foregroundStyle(Color.secondaryInk).frame(width: 84, alignment: .leading).accessibilityHidden(true)
      input()
        .accessibilityLabel(title)
        .textFieldStyle(.plain).font(.system(size: 15)).focused($focus, equals: field).disabled(isBusy)
        .padding(.horizontal, 10).frame(height: 38)
        .background(Color.raisedFill, in: .rect(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(focus == field ? Color.accent : .clear, lineWidth: 1.5))
        .contentShape(.rect).onTapGesture { focus = field }
    }
    .frame(maxWidth: 470)
  }
  private func submit() {
    guard canSubmit else { return }
    (isBusy, problem) = (true, nil)
    Task {
      do {
        if usesToken {
          try await storage.connect(server: server, token: token)
        } else {
          try await storage.signIn(server: server, username: username, password: password)
        }
        (password, token) = ("", "")
        done()
      } catch {
        problem = error.localizedDescription
      }
      isBusy = false
    }
  }
}
