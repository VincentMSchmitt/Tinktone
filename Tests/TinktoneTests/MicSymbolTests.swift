import AppKit
import Testing

@testable import Tinktone

@Suite @MainActor struct MicSymbolTests {
  /// The symbol's source in the repository.
  func drawing(_ symbol: MicSymbol) -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(
        "packaging/Symbols.xcassets/\(symbol.rawValue).symbolset/\(symbol.rawValue).svg")
  }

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
    for symbol in MicSymbol.allCases {
      #expect(FileManager.default.fileExists(atPath: drawing(symbol).path), "\(symbol.rawValue)")
    }
  }

  /// The mic must not move when listening is paused: the slashed symbol has the same margins
  /// around the mic in every weight.
  @Test func theMicStaysInPlaceWhenListeningIsPaused() throws {
    /// How far each margin of the symbol is from where its drawing starts.
    func margins(_ symbol: MicSymbol) throws -> [String] {
      let svg = try String(contentsOf: drawing(symbol), encoding: .utf8)
      func number(_ pattern: String) throws -> Double {
        let match = try #require(svg.firstMatch(of: Regex(pattern, as: (Substring, Substring).self)))
        return try #require(Double(match.1))
      }
      return try ["Ultralight", "Regular", "Black"].flatMap { weight in
        let start = try number("id=\"\(weight)-S\" transform=\"matrix\\(1 0 0 1 ([0-9.]+)")
        return try ["left", "right"].map { side in
          String(format: "%.3f", try number("id=\"\(side)-margin-\(weight)-S\" x1=\"([0-9.]+)") - start)
        }
      }
    }
    #expect(try margins(.filled) == margins(.slashed))
  }
}
