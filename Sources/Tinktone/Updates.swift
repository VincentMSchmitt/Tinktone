import AppKit
import Combine
import Sparkle

/// How Tinktone finds and installs its own updates, with Sparkle (ADR 13). Sparkle shows the windows
/// and installs only what is signed with Tinktone's update key. An update it finds by itself is
/// announced with a notification, so no window opens while someone works in another app.
final class Updates: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
  /// Whether notifications are on and allowed.
  private let canAnnounce: () -> Bool
  private let announce: (TinktoneNotification) -> Void
  private var sparkle: SPUStandardUpdaterController?

  /// Whether Tinktone looks for updates by itself, once a day.
  @Published var automatic = false {
    didSet {
      guard let updater = sparkle?.updater, updater.automaticallyChecksForUpdates != automatic
      else { return }
      updater.automaticallyChecksForUpdates = automatic
    }
  }
  /// Whether this build can update itself: it can't without the address of the updates, as when it
  /// runs with `swift run`.
  var available: Bool { sparkle != nil }

  init(
    canAnnounce: @escaping () -> Bool, announce: @escaping (TinktoneNotification) -> Void
  ) {
    self.canAnnounce = canAnnounce
    self.announce = announce
  }

  /// Starts looking for updates, if `bundle` says where they are.
  func start(bundle: Bundle = .main) {
    guard sparkle == nil, bundle.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
    let controller = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    sparkle = controller
    automatic = controller.updater.automaticallyChecksForUpdates
  }

  /// Looks for an update now and says what it found. Brings one that was announced to the front.
  @objc func check() {
    NSApp.activate(ignoringOtherApps: true)
    sparkle?.checkForUpdates(nil)
  }

  static func notification(_ version: String) -> TinktoneNotification {
    TinktoneNotification(
      id: "app-update", title: "Tinktone \(version) is available",
      body: "Click to see what’s new and install it.", pane: nil, action: .update)
  }

  // MARK: Sparkle

  var supportsGentleScheduledUpdateReminders: Bool { true }

  /// Sparkle shows its window itself only when no notification can announce the update.
  func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool { !canAnnounce() }

  func standardUserDriverWillHandleShowingUpdate(
    _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
  ) {
    guard !handleShowingUpdate, !state.userInitiated else { return }
    announce(Self.notification(update.displayVersionString))
  }
}
