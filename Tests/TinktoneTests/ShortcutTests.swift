import AppKit
import Testing

@testable import Tinktone

let recordedKeys: [(UInt16, NSEvent.ModifierFlags, String)] = [
  (53, [], "⎋"), (8, [.shift, .command], "⇧⌘C"), (123, [.control, .option], "⌃⌥←"),
]

@Suite @MainActor struct ShortcutTests {
  @Test(arguments: recordedKeys)
  func recordedShortcutSurvivesSaving(
    code: UInt16, flags: NSEvent.ModifierFlags, name: String
  ) throws {
    let event = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
        context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false,
        keyCode: code))
    let saved = Shortcut(event: event)
    let loaded = try #require(Shortcut(saved.id))
    #expect(loaded.code == code)
    #expect(loaded.label == name)
    #expect(loaded.flags.rawValue == flags.rawValue)
  }

  @Test func malformedShortcutIsRejected() {
    #expect(Shortcut("shortcut:999:0:bad") == nil)
    #expect(Shortcut("enter") == nil)
  }
}
