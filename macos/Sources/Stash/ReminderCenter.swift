import AppKit
import Combine
import OSLog
import StashModel
import UserNotifications

/// Shows notifications for the app. Tests bring their own.
@MainActor
protocol Notifier: AnyObject {
  /// Gets the task of a notification that was clicked.
  var onOpen: ((String) -> Void)? { get set }
  /// Called after a reminder was put off with a button on its notification.
  var onSnooze: () -> Void { get set }
  func status() async -> ReminderCenter.Status
  /// Asks for permission. macOS asks only once.
  func ask() async throws
  func pending() async -> [PendingReminder]
  func add(_ reminder: PendingReminder) async throws
  func remove(_ ids: [String])
}

/// Keeps the notifications that wait in macOS matched to the tasks, so they appear while Stash is closed.
/// Nothing reminds until notifications are allowed, so that permission is also the switch.
@MainActor @Observable
final class ReminderCenter {
  enum Status { case allowed, notAsked, blocked, unavailable }
  static let snoozes = [10: "10 minutes", 60: "1 hour", 1440: "1 day"].sorted { $0.key < $1.key }

  private(set) var status = Status.unavailable
  private(set) var recent: [PastReminder] = []
  /// Still to come today.
  private(set) var later: [PendingReminder] = []
  /// Put off, and waiting again.
  private(set) var snoozed: [PendingReminder] = []
  private(set) var problem: String?

  @ObservationIgnored private let library: Library
  @ObservationIgnored private let notifier: Notifier?
  @ObservationIgnored private let currentDefaults: () -> ReminderDefaults
  var defaults: ReminderDefaults { currentDefaults() }
  @ObservationIgnored private var isRunning = false
  /// Something changed during a run.
  @ObservationIgnored private var isOutdated = false
  @ObservationIgnored private var next: Task<Void, Never>?
  @ObservationIgnored private var events: AnyCancellable?

  init(_ library: Library, _ notifier: Notifier?, defaults: @escaping () -> ReminderDefaults) {
    (self.library, self.notifier, currentDefaults) = (library, notifier, defaults)
  }
  deinit { next?.cancel() }

  /// Follows the tasks from now on. Call once they are loaded.
  func start(open: @escaping (String) -> Void) {
    guard events == nil else { return }
    let center = NotificationCenter.default
    events = center.publisher(for: NSApplication.didBecomeActiveNotification).merge(with: center.publisher(for: .NSSystemTimeZoneDidChange))
      .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshSoon() }
    notifier?.onSnooze = { [weak self] in self?.refreshSoon() }
    notifier?.onOpen = open
    follow()
    refreshSoon()
  }
  private func refreshSoon() { Task { [weak self] in await self?.refresh() } }
  /// Waits for a pause after a change, so that editing a task doesn't schedule with every key.
  private func follow() {
    withObservationTracking { _ = (library.tasks, defaults) } onChange: { [weak self] in
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(500))
        self?.follow()
        await self?.refresh()
      }
    }
  }

  func refresh() async {
    guard !isRunning else { return isOutdated = true }
    isRunning = true
    repeat {
      isOutdated = false
      await update()
    } while isOutdated
    isRunning = false
  }
  private func update() async {
    let new = await notifier?.status() ?? .unavailable
    if new != status { status = new }
    let now = Date(), plan = ReminderPlan(library.tasks, defaults, now: now), upcoming = plan.upcoming
    let recent = plan.recent, today = Day(now), later = Array(upcoming.prefix { Day($0.date) == today })
    if recent != self.recent { self.recent = recent }
    if later != self.later { self.later = later }
    wait(until: upcoming.first?.date, now)

    guard status == .allowed, let notifier else { return snoozed = [] }
    let (add, remove, snoozes) = plan.changes(to: await notifier.pending())
    if !remove.isEmpty { notifier.remove(remove) }
    if snoozes != snoozed { snoozed = snoozes }
    do {
      for reminder in add { try await notifier.add(reminder) }
      problem = nil
    } catch {
      problem = "A reminder could not be scheduled. \(error.localizedDescription)"
    }
  }
  /// The list moves on with each reminder. Only the soonest are with macOS, so the rest move up at least every hour.
  private func wait(until date: Date?, _ now: Date) {
    next?.cancel()
    let seconds = min(3600, (date?.timeIntervalSince(now) ?? 3600) + 0.5)
    next = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { await self?.refresh() }
    }
  }

  // MARK: Actions

  func turnOn() async {
    var failure: Error?
    do { try await notifier?.ask() } catch { failure = error }
    await refresh()
    // After a no, the status says enough. Otherwise macOS refused to ask at all, as it does for an app in a temporary folder.
    if let failure, status == .notAsked {
      problem = "macOS refused: \(failure.localizedDescription) If Stash isn’t in the Applications folder, move it there and open it again."
    }
  }
  func openSystemSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
  }
  func snooze(_ reminder: PendingReminder, minutes: Int) async {
    for old in snoozed where old.taskID == reminder.taskID { notifier?.remove([old.id]) }
    do { try await notifier?.add(reminder.snoozed(minutes: minutes)) } catch {
      problem = "The reminder could not be snoozed. \(error.localizedDescription)"
    }
    await refresh()
  }
  func cancel(_ snooze: PendingReminder) async {
    notifier?.remove([snooze.id])
    await refresh()
  }
}

/// The notifications of macOS.
@MainActor
final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private nonisolated static let category = "stash.reminder", snooze = "snooze."
  private static let log = Logger(subsystem: "local.upnote2.native", category: "reminders")
  /// Clicked before the library was open.
  private var opened: String?
  var onOpen: ((String) -> Void)? {
    didSet {
      if let opened { onOpen?(opened) }
      opened = nil
    }
  }
  var onSnooze: () -> Void = {}

  /// Nil outside an app bundle, where macOS would end the program.
  static func make() -> SystemNotifier? {
    Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil ? SystemNotifier() : nil
  }
  private override init() {
    super.init()
    // Before the app has started, or the click that started it is lost.
    center.delegate = self
    let snoozes = ReminderCenter.snoozes.map { UNNotificationAction(identifier: "\(Self.snooze)\($0.key)", title: "Snooze \($0.value)") }
    center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: snoozes, intentIdentifiers: [])])
  }

  func status() async -> ReminderCenter.Status {
    switch await center.notificationSettings().authorizationStatus {
    case .notDetermined: .notAsked
    case .denied: .blocked
    default: .allowed
    }
  }
  func ask() async throws {
    _ = try await center.requestAuthorization(options: [.alert, .sound])
  }
  func pending() async -> [PendingReminder] {
    await center.pendingNotificationRequests().compactMap { PendingReminder(id: $0.identifier, title: $0.content.title, message: $0.content.body) }
  }
  func add(_ reminder: PendingReminder) async throws {
    let seconds = reminder.date.timeIntervalSinceNow
    guard seconds > 0 else { return }
    let content = UNMutableNotificationContent()
    (content.title, content.body, content.categoryIdentifier, content.sound) = (reminder.title, reminder.message, Self.category, .default)
    try await center.add(
      UNNotificationRequest(identifier: reminder.id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
  }
  func remove(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }

  /// Also while Stash is in front.
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    let request = response.notification.request, action = response.actionIdentifier
    guard let reminder = PendingReminder(id: request.identifier, title: request.content.title, message: request.content.body) else { return }
    await used(reminder, action)
  }
  private func used(_ reminder: PendingReminder, _ action: String) async {
    if action.hasPrefix(Self.snooze), let minutes = Int(action.dropFirst(Self.snooze.count)) {
      do { try await add(reminder.snoozed(minutes: minutes)) } catch {
        Self.log.error("Snoozing failed: \(error)")
        NSSound.beep()
      }
      onSnooze()
    } else if action == UNNotificationDefaultActionIdentifier {
      if let onOpen { onOpen(reminder.taskID) } else { opened = reminder.taskID }
    }
  }
}
