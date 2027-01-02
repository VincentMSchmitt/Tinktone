import AppKit
import UserNotifications

/// Whether macOS lets Tinktone show notifications.
enum NotificationPermission: Equatable {
  /// Tinktone hasn't asked yet, so asking brings up the system prompt.
  case notAsked
  case allowed
  /// Turned off: only System Settings → Notifications can allow them again.
  case denied

  init(_ status: UNAuthorizationStatus) {
    switch status {
    case .notDetermined: self = .notAsked
    case .denied: self = .denied
    default: self = .allowed
    }
  }
}

/// A notification Tinktone shows. Clicking it opens Settings at `pane`, the label of a tab, or does
/// its `action`.
struct TinktoneNotification: Equatable {
  enum Action: String {
    /// Shows the update of Tinktone that was found.
    case update
  }
  /// A later notification with the same id replaces an earlier one.
  let id: String
  let title: String
  let body: String
  let pane: String?
  var action: Action?
}

/// Asks macOS for permission and shows notifications. Answers come on the main queue.
protocol Notifying: AnyObject {
  func permission(_ done: @escaping (NotificationPermission) -> Void)
  func ask(_ done: @escaping (NotificationPermission) -> Void)
  func post(_ notification: TinktoneNotification)
}

/// Shows Tinktone's notifications through the system's notification center.
final class Notifier: NSObject, Notifying, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  /// Called with the pane a clicked notification names.
  var opened: ((String) -> Void)?
  /// Called with the action a clicked notification names.
  var acted: ((TinktoneNotification.Action) -> Void)?

  /// Becomes the center's delegate. Call it before the app finishes launching, so a click on a
  /// notification that launched Tinktone reaches it.
  override init() {
    super.init()
    center.delegate = self
  }
  func permission(_ done: @escaping (NotificationPermission) -> Void) {
    center.getNotificationSettings { settings in
      let permission = NotificationPermission(settings.authorizationStatus)
      DispatchQueue.main.async { done(permission) }
    }
  }
  func ask(_ done: @escaping (NotificationPermission) -> Void) {
    center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
      self?.permission(done)
    }
  }
  func post(_ notification: TinktoneNotification) {
    let content = UNMutableNotificationContent()
    content.title = notification.title
    content.body = notification.body
    content.sound = .default
    if let pane = notification.pane { content.userInfo["pane"] = pane }
    if let action = notification.action { content.userInfo["action"] = action.rawValue }
    center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: nil))
  }
  /// Tinktone is often in front while its Settings window is open; show the banner anyway.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let pane = info["pane"] as? String
    let action = (info["action"] as? String).flatMap(TinktoneNotification.Action.init)
    DispatchQueue.main.async { [weak self] in
      if let pane { self?.opened?(pane) }
      if let action { self?.acted?(action) }
      completionHandler()
    }
  }
}

/// Opens Tinktone's page in System Settings → Notifications.
func openNotificationSettings() {
  let id = Bundle.main.bundleIdentifier ?? loginLabel
  NSWorkspace.shared.open(
    URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + id)!)
}
