import AppKit
import Combine
import Testing

@testable import Tinktone

// The panes are measured offscreen: the window is never shown, and the controller is
// built from settings in memory, so no config file is read or written and no audio starts.
@Suite @MainActor struct SettingsTests {
  let model = Controller(settings: ["enabled": false])

  func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }

  /// The input level changes 20 times a second. Every Settings tab observes the controller and is
  /// rebuilt when it changes, also while the window is closed.
  @Test func aNewInputLevelDoesNotRebuildTheTabs() {
    let model = Controller(settings: [:])
    var rebuilds = 0
    var levels = [Double]()
    let tabs = model.objectWillChange.sink { rebuilds += 1 }
    let meter = model.inputLevel.$value.dropFirst().sink { levels.append($0) }
    model.level = 0.4
    model.level = 0.6
    #expect(rebuilds == 0)
    #expect(levels == [0.4, 0.6])
    #expect(model.level == 0.6)
    tabs.cancel()
    meter.cancel()
  }

  func heights(_ tabs: SettingsTabs) -> [String: CGFloat] {
    Dictionary(
      uniqueKeysWithValues: tabs.tabViewItems.map { item in
        let host = item.viewController!
        host.view.layoutSubtreeIfNeeded()
        return (item.label, host.preferredContentSize.height)
      })
  }

  @Test func cleanupPreferenceDefaultsToNatural() {
    let controller = Controller(settings: ["enabled": false])
    #expect(controller.cleanup == .natural)
  }

  @Test func cleanupPreferenceReadsSavedVerbatim() {
    let controller = Controller(settings: ["enabled": false, "dictation_cleanup": "verbatim"])
    #expect(controller.cleanup == .verbatim)
  }

  @Test func cleanupPreferenceReadsSavedIntelligent() {
    let controller = Controller(settings: ["enabled": false, "dictation_cleanup": "intelligent"])
    #expect(controller.cleanup == .intelligent)
  }

  @Test func malformedCleanupPreferenceFallsBackToNatural() {
    let controller = Controller(settings: ["enabled": false, "dictation_cleanup": "unknown"])
    #expect(controller.cleanup == .natural)
  }

  @Test func theTabsAreInOrderAndNameTheWindow() {
    _ = NSApplication.shared
    let tabs = SettingsTabs(model: model)
    #expect(tabs.tabViewItems.map(\.label) == ["Mic", "Audio", "Hardware", "Privacy", "General"])
    #expect(tabs.tabViewItems.allSatisfy { $0.image != nil })
    let window = NSWindow(contentViewController: tabs)
    window.isReleasedWhenClosed = false
    for index in [2, 0] {
      tabs.selectedTabViewItemIndex = index
      #expect(window.title == tabs.tabViewItems[index].label)
    }
    window.close()
  }

  @Test func settingsOpensAtTheLastTabUnderItsNewName() throws {
    let name = "TinktoneTests.tabs"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.removePersistentDomain(forName: name)
    #expect(SettingsTabs.savedTab(in: defaults) == "Audio")
    for (before, now) in [("Buttons", "Mic"), ("Mic", "Hardware"), ("Privacy", "Privacy")] {
      defaults.set(before, forKey: "lastSettingsPane")
      #expect(SettingsTabs.savedTab(in: defaults) == now)
    }
    SettingsTabs.save("Mic", in: defaults)
    #expect(SettingsTabs.savedTab(in: defaults) == "Mic")
  }

  @Test func eachPaneIsAsTallAsItsContent() {
    let tabs = SettingsTabs(model: model)
    let sizes = heights(tabs)
    print("Pane heights", sizes)
    for item in tabs.tabViewItems {
      #expect(item.viewController!.preferredContentSize.width == 630, "\(item.label)")
    }
    for (pane, height) in sizes { #expect(height > 50 && height < 1500, "\(pane): \(height)") }
    #expect(Set(sizes.values).count == 5)
    #expect(sizes["General"]! + 150 < sizes["Audio"]!)
  }

  @Test func paneFollowsChangingContent() {
    let tabs = SettingsTabs(model: model)
    let before = heights(tabs)["Audio"]!
    model.speechLanguages = []
    settle()
    let after = heights(tabs)["Audio"]!
    print("Audio pane", before, "->", after)
    #expect(after > before)
  }

  @Test func tallPaneIsCappedAtTheLimit() {
    let tabs = SettingsTabs(model: model)
    tabs.limit.height = 200
    settle()
    #expect(heights(tabs)["Audio"] == 200)
  }

  @Test func windowTakesTheSelectedPanesHeight() {
    _ = NSApplication.shared
    let tabs = SettingsTabs(model: model)
    let window = NSWindow(contentViewController: tabs)
    window.toolbarStyle = .preference
    window.isReleasedWhenClosed = false
    settle()
    let top = window.frame.maxY
    for (index, item) in tabs.tabViewItems.enumerated() {
      tabs.selectedTabViewItemIndex = index
      settle()
      let content = window.contentRect(forFrameRect: window.frame).height
      #expect(content == item.viewController!.preferredContentSize.height, "\(item.label)")
      #expect(window.frame.maxY == top, "\(item.label)")
    }
    window.close()
  }
}
