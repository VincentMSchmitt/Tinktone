import AppKit
import Testing

@testable import Tinktone

@Suite @MainActor struct MicSymbolTests {
  @Test func theStatusIconFollowsListeningAndDictation() {
    #expect(StatusIcon(enabled: true, dictating: false) == .mic)
    #expect(StatusIcon(enabled: true, dictating: true) == .dictating)
    #expect(StatusIcon(enabled: false, dictating: false) == .paused)
    #expect(StatusIcon(enabled: false, dictating: true) == .paused)
  }

  /// The tests' bundle has no symbols of its own, like an app built without Xcode.
  @Test func withoutTheSymbolsApplesMicStandsIn() {
    for symbol in MicSymbol.allCases {
      #expect(Bundle.main.image(forResource: symbol.rawValue) == nil)
      let image = symbol.image("Tinktone")
      #expect(image != nil && image?.accessibilityDescription == "Tinktone")
    }
    #expect(StatusIcon.paused.image()?.accessibilityDescription == "Listening paused")
  }

  @Test func everySymbolHasItsDrawing() {
    let symbols = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("packaging/Symbols.xcassets")
    for symbol in MicSymbol.allCases {
      let name = symbol.rawValue
      let drawing = symbols.appendingPathComponent("\(name).symbolset/\(name).svg")
      #expect(FileManager.default.fileExists(atPath: drawing.path), "\(name)")
    }
  }
}
