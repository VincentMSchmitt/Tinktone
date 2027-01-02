import Foundation
import Testing

@testable import Tinktone

@Suite @MainActor struct UpdatesTests {
  /// Info.plist of the app, in the repository.
  private func info() throws -> [String: Any] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("packaging/Info.plist")
    let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
    return try #require(plist as? [String: Any])
  }

  @Test func updatesComeEncryptedAndSigned() throws {
    let info = try info()
    let feed = try #require((info["SUFeedURL"] as? String).flatMap(URL.init(string:)))
    #expect(feed.scheme == "https" && feed.host() == "github.com")
    let key = try #require((info["SUPublicEDKey"] as? String).flatMap { Data(base64Encoded: $0) })
    #expect(key.count == 32)
  }

  @Test func withoutTheAddressOfTheUpdatesNothingStarts() {
    let model = Controller(settings: [:])
    model.updates.start(bundle: Bundle(for: FakeNotifier.self))
    #expect(!model.updates.available)
  }

  @Test func anUpdateIsAnnouncedOnlyWhenNotificationsCanBeShown() {
    for (on, permission, can) in [
      (true, NotificationPermission.allowed, true), (false, .allowed, false), (true, .denied, false),
    ] {
      let model = Controller(settings: ["show_notifications": on])
      #expect(!model.canNotify)
      let notifier = FakeNotifier()
      notifier.current = permission
      model.notifier = notifier
      model.refreshNotifications()
      #expect(model.canNotify == can, "\(on) \(permission)")
    }
  }

  @Test func clickingTheNotificationShowsTheUpdate() {
    let note = Updates.notification("0.2.0")
    #expect(note.title == "Tinktone 0.2.0 is available")
    #expect(note.action == .update && note.pane == nil)
  }
}
