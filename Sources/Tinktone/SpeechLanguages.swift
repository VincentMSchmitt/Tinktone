import Speech
import SwiftUI

/// The speech languages macOS has and can download, by locale such as "fr_FR". macOS keeps the
/// files, shares them between apps and updates them; an app only says which ones it needs.
protocol SpeechAssets {
  /// How many languages the app can keep at once.
  var limit: Int { get }
  func supported() async -> [String]
  func installed() async -> [String]
  /// The languages this app told macOS to keep for it.
  func added() async -> [String]
  /// Downloads one language from Apple, unless it is there, and says how far it is, 0 to 1.
  func install(_ locale: String, progress: @escaping (Double) -> Void) async throws
  /// Tells macOS that the app no longer needs a language. macOS deletes it later.
  func release(_ locale: String) async
}

struct AppleSpeechAssets: SpeechAssets {
  var limit: Int { AssetInventory.maximumReservedLocales }
  func supported() async -> [String] {
    SpeechTranscriber.isAvailable
      ? await SpeechTranscriber.supportedLocales.map(\.identifier).sorted() : []
  }
  func installed() async -> [String] {
    SpeechTranscriber.isAvailable
      ? await SpeechTranscriber.installedLocales.map(\.identifier).sorted() : []
  }
  func added() async -> [String] {
    await AssetInventory.reservedLocales.map(\.identifier).sorted()
  }
  func install(_ locale: String, progress: @escaping (Double) -> Void) async throws {
    // The same module as AppleTranscriptionEngine uses, so macOS gets what dictation needs.
    let transcriber = SpeechTranscriber(locale: Locale(identifier: locale), preset: .transcription)
    guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber])
    else { return }
    let watch = Task {
      while !Task.isCancelled {
        progress(request.progress.fractionCompleted)
        try await Task.sleep(for: .milliseconds(200))
      }
    }
    defer { watch.cancel() }
    try await request.downloadAndInstall()
  }
  func release(_ locale: String) async {
    for reserved in await AssetInventory.reservedLocales where reserved.identifier == locale {
      await AssetInventory.release(reservedLocale: reserved)
    }
  }
}

/// No languages at all, for a controller that touches nothing on this Mac.
struct NoSpeechAssets: SpeechAssets {
  let limit = 0
  func supported() async -> [String] { [] }
  func installed() async -> [String] { [] }
  func added() async -> [String] { [] }
  func install(_ locale: String, progress: @escaping (Double) -> Void) async throws {}
  func release(_ locale: String) async {}
}

/// A language as people read it, such as "French (France)".
func languageName(_ locale: String) -> String {
  Locale.current.localizedString(forIdentifier: locale) ?? locale
}

/// Adds and removes speech languages for Settings → Audio and the setup guide.
final class SpeechLanguages: ObservableObject {
  struct Download: Equatable {
    let locale: String
    var progress: Double
  }
  /// The languages that can be downloaded, by name.
  @Published private(set) var available = [String]()
  /// The languages Tinktone added, by name. Only these can be removed.
  @Published private(set) var added = [String]()
  @Published private(set) var download: Download?
  /// Why the last language couldn't be added.
  @Published private(set) var problem: String?
  /// Called with the languages on this Mac whenever they were read.
  var changed: (([String]) -> Void)?
  /// Called with a language once it is added and can be used.
  var ready: ((String) -> Void)?
  private let assets: SpeechAssets

  init(assets: SpeechAssets = AppleSpeechAssets()) { self.assets = assets }

  var limit: Int { assets.limit }
  /// Whether another language can be added now.
  var canAdd: Bool { download == nil && added.count < limit && !available.isEmpty }

  @MainActor func refresh() async {
    let installed = await assets.installed()
    let supported = await assets.supported()
    let added = await assets.added()
    available = Self.byName(supported.filter { !installed.contains($0) })
    self.added = Self.byName(added)
    changed?(installed)
  }
  /// Downloads `locale`, one at a time.
  @MainActor func add(_ locale: String) async {
    guard canAdd else { return }
    problem = nil
    download = Download(locale: locale, progress: 0)
    do {
      try await assets.install(locale) { [weak self] progress in
        Task { @MainActor in
          if self?.download?.locale == locale { self?.download?.progress = progress }
        }
      }
      download = nil
      await refresh()
      ready?(locale)
    } catch {
      // A language that didn't arrive shouldn't take up one of the few places.
      if !added.contains(locale) { await assets.release(locale) }
      download = nil
      problem = "Couldn’t add \(languageName(locale)). " + error.localizedDescription
      await refresh()
    }
  }
  @MainActor func remove(_ locale: String) async {
    guard added.contains(locale) else { return }
    await assets.release(locale)
    await refresh()
  }
  private static func byName(_ locales: [String]) -> [String] {
    locales.sorted { languageName($0).localizedStandardCompare(languageName($1)) == .orderedAscending }
  }
}

/// The speech language, and a menu that downloads another one. Settings → Audio also lists the
/// languages Tinktone added, to remove them.
struct LanguageControls: View {
  @ObservedObject var model: Controller
  @ObservedObject var languages: SpeechLanguages
  var removable = false

  init(model: Controller, removable: Bool = false) {
    self.model = model
    languages = model.languages
    self.removable = removable
  }

  var body: some View {
    Group {
      if let installed = model.speechLanguages {
        picker(installed)
        adding
        if removable && !languages.added.isEmpty { removing }
      } else {
        Text("Checking available languages…").foregroundStyle(.secondary)
      }
    }.task { await model.languages.refresh() }
  }

  @ViewBuilder private func picker(_ installed: [String]) -> some View {
    if installed.isEmpty {
      Label("No speech language is on this Mac yet.", systemImage: "info.circle")
    } else {
      Picker("Language", selection: Binding(
        get: { model.speechLocale }, set: { model.set("speech_locale", $0) }
      )) {
        if !model.speechReady {
          Text(languageName(model.speechLocale) + " (not on this Mac)").tag(model.speechLocale)
        }
        ForEach(installed, id: \.self) { Text(languageName($0)).tag($0) }
      }
      if !model.speechReady {
        note("Choose another language, or add this one.")
      }
    }
  }
  @ViewBuilder private var adding: some View {
    if let download = languages.download {
      VStack(alignment: .leading, spacing: 5) {
        Text("Downloading \(languageName(download.locale))…")
        ProgressView(value: min(max(download.progress, 0), 1))
          .accessibilityLabel("Downloading " + languageName(download.locale))
      }
    } else {
      LabeledContent {
        Menu("Add…") {
          ForEach(languages.available, id: \.self) { locale in
            Button(languageName(locale)) { Task { await languages.add(locale) } }
          }
        }.fixedSize().disabled(!languages.canAdd).accessibilityLabel("Add a language")
      } label: {
        VStack(alignment: .leading, spacing: 3) {
          Text("More languages")
          note(
            languages.added.count >= languages.limit
              ? "Tinktone can keep \(languages.limit) added languages. Remove one to add another."
              : "Downloads the one you choose from Apple. Speech stays on this Mac.")
        }
      }
    }
    if let problem = languages.problem { note(problem) }
  }
  @ViewBuilder private var removing: some View {
    ForEach(languages.added, id: \.self) { locale in
      LabeledContent(languageName(locale)) {
        Button("Remove") { Task { await languages.remove(locale) } }
          .disabled(locale == model.speechLocale)
          .help(
            locale == model.speechLocale
              ? "Choose another language first" : "Remove " + languageName(locale))
          .accessibilityLabel("Remove " + languageName(locale))
      }
    }
    note("Tinktone added these. After you remove one, macOS frees the space later.")
  }
  private func note(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}
