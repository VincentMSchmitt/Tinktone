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

/// A Mac with German that can download French and Italian and keeps two added languages.
private final class FakeSpeechAssets: SpeechAssets {
  let limit = 2
  var onMac = ["de_DE"]
  var kept = [String]()
  var failure: Error?
  /// What a download waits for, so a test can look at it while it runs.
  var during: (() async -> Void)?
  func supported() async -> [String] { ["it_IT", "fr_FR", "es_ES", "de_DE"] }
  func installed() async -> [String] { onMac }
  func added() async -> [String] { kept }
  func install(_ locale: String, progress: @escaping (Double) -> Void) async throws {
    kept.append(locale)
    progress(0.5)
    await during?()
    if let failure { throw failure }
    onMac.append(locale)
  }
  func release(_ locale: String) async { kept.removeAll { $0 == locale } }
}

@Suite @MainActor struct AddedLanguageTests {
  private let assets = FakeSpeechAssets()

  @Test func onlyLanguagesThatAreNotOnTheMacCanBeAdded() async {
    let languages = SpeechLanguages(assets: assets)
    #expect(!languages.canAdd)
    await languages.refresh()
    #expect(Set(languages.available) == ["it_IT", "fr_FR", "es_ES"])
    #expect(languages.canAdd)
  }

  @Test func addingDownloadsThatLanguageAndOffersIt() async {
    let languages = SpeechLanguages(assets: assets)
    let model = Controller(settings: ["speech_locale": "de_DE"], languages: languages)
    await languages.refresh()
    #expect(model.speechLanguages == ["de_DE"])
    assets.during = {
      try? await Task.sleep(for: .milliseconds(20))
      await MainActor.run {
        #expect(languages.download == .init(locale: "fr_FR", progress: 0.5))
        #expect(!languages.canAdd)
      }
    }
    await languages.add("fr_FR")
    #expect(languages.download == nil && languages.problem == nil)
    #expect(assets.onMac == ["de_DE", "fr_FR"])
    #expect(model.speechLanguages == ["de_DE", "fr_FR"])
    #expect(languages.added == ["fr_FR"])
    #expect(model.speechLocale == "de_DE")
  }

  @Test func aFailedDownloadSaysWhyAndTakesUpNoPlace() async {
    let languages = SpeechLanguages(assets: assets)
    await languages.refresh()
    assets.failure = Failure("No internet.")
    await languages.add("fr_FR")
    #expect(languages.problem?.hasSuffix("No internet.") == true)
    #expect(languages.download == nil && languages.added.isEmpty)
    #expect(languages.canAdd)
    assets.failure = nil
    await languages.add("fr_FR")
    #expect(languages.problem == nil && languages.added == ["fr_FR"])
  }

  @Test func noMoreThanTheLimitCanBeAddedUntilOneIsRemoved() async {
    let languages = SpeechLanguages(assets: assets)
    await languages.refresh()
    await languages.add("fr_FR")
    await languages.add("it_IT")
    #expect(!languages.canAdd)
    await languages.add("es_ES")
    #expect(assets.kept == ["fr_FR", "it_IT"])
    await languages.remove("fr_FR")
    #expect(languages.added == ["it_IT"] && languages.canAdd)
  }

  @Test func onlyAddedLanguagesAreRemoved() async {
    let languages = SpeechLanguages(assets: assets)
    await languages.refresh()
    await languages.remove("de_DE")
    #expect(assets.onMac == ["de_DE"])
  }

  @Test func variantsAreGroupedByLanguageAndFoundBySearch() {
    let all = ["fr_FR", "de_DE", "fr_CA", "ja_JP"]
    let groups = LanguageGroup.groups(all)
    #expect(Set(groups.map(\.id)) == ["fr", "de", "ja"])
    #expect(groups.first { $0.id == "fr" }.map { Set($0.locales) } == ["fr_FR", "fr_CA"])
    #expect(LanguageGroup.groups(all, search: languageName("fr_CA")).map(\.locales) == [["fr_CA"]])
    #expect(LanguageGroup.groups(all, search: " ").count == 3)
    #expect(LanguageGroup.groups(all, search: "xyz").isEmpty)
  }

  @Test func aVariantSaysWhatItCameWithAndKeepsItsLanguage() async {
    let languages = SpeechLanguages(assets: assets)
    await languages.refresh()
    await languages.add("fr_FR")
    #expect(languages.origin(of: "de_DE") == "From macOS")
    #expect(languages.origin(of: "fr_CA") == "Came with " + LanguageGroup.variantName("fr_FR"))
    #expect(languages.inUse("fr_FR", by: "fr_CA"))
    #expect(!languages.inUse("fr_FR", by: "de_DE"))
  }
}
