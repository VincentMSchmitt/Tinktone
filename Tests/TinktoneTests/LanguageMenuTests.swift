import AppKit
import SwiftUI
import Testing

@testable import Tinktone

@Suite @MainActor struct LanguageMenuTests {
  /// Settings draws its toggles as switches. Once, that reached the menu, and a menu disables
  /// what it can't draw.
  @Test func everyLanguageInTheMenuCanBeChosen() throws {
    _ = NSApplication.shared
    var chosen: String?
    let menu = NSHostingMenu(
      rootView: LanguageMenuItems(
        installed: ["de_DE", "en_GB", "en_US"], selected: "en_US", select: { chosen = $0 },
        manage: {}
      ).toggleStyle(.switch))
    menu.update()
    for locale in ["de_DE", "en_GB", "en_US"] {
      let index = try #require(menu.items.firstIndex { $0.title == languageName(locale) })
      #expect(menu.items[index].isEnabled, "\(locale)")
      #expect((menu.items[index].state == .on) == (locale == "en_US"), "\(locale)")
      menu.performActionForItem(at: index)
      #expect(chosen == locale)
    }
  }
}
