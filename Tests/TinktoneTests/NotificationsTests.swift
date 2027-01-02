import Testing
import UserNotifications

@testable import Tinktone

/// Answers like macOS would, without showing anything.
final class FakeNotifier: Notifying {
  var asked = 0
  var posted = [TinktoneNotification]()
  private var pending: ((NotificationPermission) -> Void)?
  var current = NotificationPermission.notAsked
  func permission(_ done: @escaping (NotificationPermission) -> Void) { done(current) }
  func ask(_ done: @escaping (NotificationPermission) -> Void) {
    asked += 1
    pending = done
  }
  /// The person answers the system prompt.
  func answer(_ permission: NotificationPermission) {
    current = permission
    pending?(permission)
    pending = nil
  }
  func post(_ notification: TinktoneNotification) { posted.append(notification) }
}

@Suite @MainActor struct NotificationsTests {
  let note = TinktoneNotification(
    id: "firmware-0.2.0", title: "Mic firmware 0.2.0 is ready to install", body: "", pane: "Hardware")

  @Test func permissionFollowsTheSystemState() {
    #expect(NotificationPermission(.notDetermined) == .notAsked)
    #expect(NotificationPermission(.denied) == .denied)
    for status in [UNAuthorizationStatus.authorized, .provisional] {
      #expect(NotificationPermission(status) == .allowed)
    }
  }

  @Test func notificationsAreOnUntilTurnedOff() {
    #expect(Controller(settings: [:]).showNotifications)
    #expect(!Controller(settings: ["show_notifications": false]).showNotifications)
  }

  @Test func postsOnlyWhenOnAndAllowed() {
    for (on, permission, posts) in [
      (true, NotificationPermission.allowed, true), (false, .allowed, false),
      (true, .denied, false), (true, .notAsked, false),
    ] {
      let model = Controller(settings: ["show_notifications": on])
      let notifier = FakeNotifier()
      notifier.current = permission
      model.notifier = notifier
      model.refreshNotifications()
      model.notify(note)
      #expect(notifier.posted.count == (posts ? 1 : 0), "\(on) \(permission)")
    }
  }

  @Test func refreshReadsThePermission() {
    let model = Controller(settings: [:])
    let notifier = FakeNotifier()
    notifier.current = .allowed
    model.notifier = notifier
    #expect(model.notifications == .notAsked)
    model.refreshNotifications()
    #expect(model.notifications == .allowed)
  }

  @Test func withoutANotifierNothingIsAskedOrPosted() {
    let model = Controller(settings: [:])
    var answered = false
    model.askNotifications { answered = true }
    #expect(answered)
    model.notify(note)
    #expect(model.notifications == .notAsked)
  }
}
