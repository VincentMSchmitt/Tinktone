import Foundation
import Testing

@testable import Tinktone

private enum Decision: CorrectionModel {
  case accept, reject, unavailable, unexpected

  func accepts(original: String, edit: String, locale: String) async throws -> Bool {
    switch self {
    case .accept: return true
    case .reject: return false
    case .unavailable: throw Failure("Unavailable")
    case .unexpected:
      Issue.record("Ordinary or protected dictation reached the language model")
      return false
    }
  }
}

@Suite struct IntelligentCleanupTests {
  @Test(arguments: [
    ("en_US", "Make the button blue, no scratch that, make it green.", "Make the button green."),
    ("en_US", "Keep SwiftUI. Delete the file. No, don’t do that.", "Keep SwiftUI."),
    ("en_US", "Delete the file. Scratch that.", ""),
    ("en_US", "Change it to blue. Scratch that, keep it green.", "Keep it green."),
    ("en_US", "Make a Mac app, scratch that, iOS comes first.", "iOS comes first."),
    ("en_US", "Change it to 5 seconds, sorry, 15 seconds.", "Change it to 15 seconds."),
    ("en_US", "Create a class called A, actually call it HTTPClient.", "Create a class called HTTPClient."),
    ("en_US", "We need to, we need to test.", "We need to test."),
    ("de_DE", "Mach den Knopf blau, nein, streich das, mach ihn grün.", "Mach den Knopf grün."),
    ("de_AT", "Wir starten um acht, ich meine neun.", "Wir starten um neun."),
    ("de_DE", "Öffne die Datei. Vergiss das.", ""),
  ])
  func acceptedEdits(locale: String, text: String, expected: String) async throws {
    let processor = IntelligentCleanup(model: Decision.accept)
    let result = try await processor.process(text, locale: locale)
    #expect(result == expected)
  }

  @Test(arguments: [
    "I actually like green.", "Do not delete the file, actually keep it.",
    "Please type “scratch that” in the header.", "Use `scratch that`.",
    "Make it blue, scratch that, red, scratch that, green.",
    "Don't change UserManager or 3.14.", "Scratch that.",
  ])
  func avoidsSpeculativeChanges(text: String) async throws {
    let processor = IntelligentCleanup(model: Decision.unexpected)
    let result = try await processor.process(text, locale: "en_US")
    #expect(result == text)
  }

  @Test func unavailableOrDeclinedKeepsNaturalText() async throws {
    for decision in [Decision.reject, .unavailable] {
      let processor = IntelligentCleanup(model: decision)
      let result = try await processor.process("Um, use blue, actually green.", locale: "en_GB")
      #expect(result == "use blue, actually green.")
    }
    let unchanged = try await IntelligentCleanup(model: Decision.unexpected)
      .process("Change it, scratch that, stop.", locale: "fr_FR")
    #expect(unchanged == "Change it, scratch that, stop.")
  }
}
