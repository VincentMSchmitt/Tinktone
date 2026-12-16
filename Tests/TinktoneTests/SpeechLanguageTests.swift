import Testing

@testable import Tinktone

@Suite @MainActor struct SpeechLanguageTests {
  @Test func existingSettingsUseTheInstalledLanguage() {
    let model = Controller(settings: ["speech_locale": "de-DE", "stt_backend": "custom"])
    model.speechLanguages = ["de_DE", "en_US"]
    #expect(model.speechReady)
    #expect(model.speechLocale == "de_DE")
  }

  @Test func missingChoiceDoesNotSwitchLanguages() {
    let model = Controller(settings: ["speech_locale": "en_US"])
    model.connection = .listening
    model.access = true
    model.speechLanguages = ["de_DE"]
    #expect(!model.speechReady)
    #expect(model.status == .recognition)
    model.speechLanguages = ["de_DE", "en_US"]
    #expect(model.status == .listening)
  }
}
