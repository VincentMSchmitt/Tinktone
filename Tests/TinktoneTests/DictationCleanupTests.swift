import Testing

@testable import Tinktone

@Suite struct DictationCleanupTests {
  @Test func verbatimRetainsExactInput() {
    let text = "  Um, keep  every word... "
    #expect(DictationCleanup.verbatim.process(text, locale: "en-US") == text)
  }

  @Test(arguments: [
    ("Um, I, uh, think, um.", "I think."),
    ("I um uh think", "I think"),
    ("Uh, hello, um.", "hello."),
    ("um uh", ""),
    ("Um, uh.", ""),
    ("Can you, um, please, uh, update the settings?", "Can you please update the settings?"),
    ("No, scratch that. Do not, uh, delete it!", "No, scratch that. Do not delete it!"),
    ("Keep UM, UH, iOS and 2.0.", "Keep UM, UH, iOS and 2.0."),
    ("Keep “say um again” and `let uh = 1`, uh, intact.", "Keep “say um again” and `let uh = 1` intact."),
  ])
  func naturalEnglishRemovesStandaloneFillers(input: String, expected: String) {
    #expect(DictationCleanup.natural.process(input, locale: "en-US") == expected)
  }

  @Test func germanRemovesOnlyGermanFillers() {
    #expect(DictationCleanup.natural.process("Äh, das ist ähm gut.", locale: "de-DE") == "das ist gut.")
    #expect(DictationCleanup.natural.process("Um, das ist gut.", locale: "de-DE") == "Um, das ist gut.")
  }

  @Test func preservesGermanTimeAndQuotedFillers() {
    let text = "Wir starten, ähm, um acht. Schreib „bitte äh sagen“."
    #expect(DictationCleanup.natural.process(text, locale: "de_AT")
      == "Wir starten um acht. Schreib „bitte äh sagen“.")
  }

  @Test func otherLocalesAreUnchanged() {
    let text = "Um, this is uh unchanged."
    #expect(DictationCleanup.natural.process(text, locale: "fr-FR") == text)
  }

  @Test func keepsQuotedAndCodeText() {
    #expect(DictationCleanup.natural.process("Say \"um, leave it\" now, uh.", locale: "en") == "Say \"um, leave it\" now.")
    #expect(DictationCleanup.natural.process("Type `uh` then um.", locale: "en") == "Type `uh` then.")
  }

  @Test func preservesAcronymsIdentifiersNumbersAndCommands() {
    let text = "UHF uh-oh um_value 123um Ctrl+C scratch that no no"
    #expect(DictationCleanup.natural.process(text, locale: "en") == text)
  }

  @Test func unrelatedSpacingAndPunctuationAreRetained() {
    let text = "  Keep   this, exactly!  "
    #expect(DictationCleanup.natural.process(text, locale: "en") == text)
  }
}
