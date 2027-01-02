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
  /// Where a language on this Mac that Tinktone didn't add comes from: variants can arrive
  /// together with one that it did add.
  func origin(of locale: String) -> String {
    let sibling = added.first { LanguageGroup.code($0) == LanguageGroup.code(locale) }
    return sibling.map { "Came with " + LanguageGroup.variantName($0) } ?? "From macOS"
  }
  /// Whether dictation needs the added language `locale`, as itself or for a variant.
  func inUse(_ locale: String, by selected: String) -> Bool {
    LanguageGroup.code(locale) == LanguageGroup.code(selected)
  }
  private static func byName(_ locales: [String]) -> [String] {
    locales.sorted { languageName($0).localizedStandardCompare(languageName($1)) == .orderedAscending }
  }
}

/// The variants of one language, such as French for France and for Canada.
struct LanguageGroup: Identifiable, Equatable {
  /// The language's code, such as "fr".
  let id: String
  let name: String
  /// The variants' locales, by name.
  let locales: [String]

  static func code(_ locale: String) -> String {
    Locale(identifier: locale).language.languageCode?.identifier ?? locale
  }
  /// What tells a variant from the others in its group, such as "France".
  static func variantName(_ locale: String) -> String {
    guard let region = Locale(identifier: locale).region?.identifier else {
      return languageName(locale)
    }
    return Locale.current.localizedString(forRegionCode: region) ?? region
  }
  /// The locales whose name contains `search`, in groups by name.
  static func groups(_ locales: [String], search: String = "") -> [LanguageGroup] {
    let search = search.trimmingCharacters(in: .whitespaces)
    let found = locales.filter {
      search.isEmpty || languageName($0).localizedStandardContains(search)
    }
    return Dictionary(grouping: found, by: code).map { code, locales in
      LanguageGroup(
        id: code, name: Locale.current.localizedString(forLanguageCode: code) ?? code,
        locales: locales.sorted {
          languageName($0).localizedStandardCompare(languageName($1)) == .orderedAscending
        })
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

/// The speech language, for Settings → Audio and the setup guide. Its menu ends with Manage
/// Languages…, which opens the sheet that adds and removes them.
struct LanguageControls: View {
  @ObservedObject var model: Controller
  @ObservedObject var languages: SpeechLanguages
  @State private var managing = false

  init(model: Controller) {
    self.model = model
    languages = model.languages
  }

  /// What needs to be said about the language: a download that runs, one that failed, or a
  /// language that is missing.
  private var detail: String? {
    if let download = languages.download {
      return "Downloading \(languageName(download.locale))…"
    }
    if let problem = languages.problem { return problem }
    return model.speechReady ? nil : "This language isn’t on this Mac. Add it, or choose another."
  }

  var body: some View {
    Group {
      if let installed = model.speechLanguages {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text("Language")
            if let detail {
              Text(detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          Spacer(minLength: 0)
          menu(installed)
        }
      } else {
        Text("Checking available languages…").foregroundStyle(.secondary)
      }
    }.task { await model.languages.refresh() }
      .sheet(isPresented: $managing) { LanguageSheet(model: model) { managing = false } }
  }

  private func menu(_ installed: [String]) -> some View {
    Menu {
      LanguageMenuItems(
        installed: installed, selected: model.speechLocale,
        select: { model.set("speech_locale", $0) }, manage: { managing = true })
    } label: {
      HStack(spacing: 8) {
        Text(languageName(model.speechLocale))
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
          .frame(width: 20, height: 20).background(.quaternary, in: Circle())
      }.foregroundStyle(Color.primary).contentShape(Rectangle())
    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel("Language").accessibilityValue(languageName(model.speechLocale))
  }
}

/// What the language menu holds: the languages on this Mac in groups, and Manage Languages….
struct LanguageMenuItems: View {
  let installed: [String]
  let selected: String
  let select: (String) -> Void
  let manage: () -> Void
  var body: some View {
    ForEach(LanguageGroup.groups(installed)) { group in
      Section(group.name) {
        ForEach(group.locales, id: \.self) { locale in
          Toggle(languageName(locale), isOn: Binding(
            get: { selected == locale }, set: { _ in select(locale) }))
        }
      }
      // Settings draws its toggles as switches, and a menu disables those.
    }.toggleStyle(.automatic)
    Divider()
    Button("Manage Languages…", action: manage)
  }
}

/// Every language, as in System Settings → Translation Languages: the ones on this Mac, then the
/// ones to download. Variants of a language fold open under its name.
struct LanguageSheet: View {
  @ObservedObject var model: Controller
  @ObservedObject var languages: SpeechLanguages
  let close: () -> Void
  @State private var search: String
  @State private var open = Set<String>()

  init(model: Controller, search: String = "", close: @escaping () -> Void) {
    self.model = model
    languages = model.languages
    _search = State(initialValue: search)
    self.close = close
  }

  private var installed: [LanguageGroup] {
    LanguageGroup.groups(model.speechLanguages ?? [], search: search)
  }
  private var available: [LanguageGroup] {
    LanguageGroup.groups(languages.available, search: search)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("Languages").font(.headline)
        Spacer()
        TextField("Search", text: $search, prompt: Text("Search")).textFieldStyle(.roundedBorder)
          .labelsHidden().frame(width: 180)
      }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
      Form {
        if installed.isEmpty && available.isEmpty {
          Text("No language matches “\(search)”.").foregroundStyle(.secondary)
        }
        if !installed.isEmpty {
          Section("On this Mac") { rows(installed, "mac") { installedRow($0) } }
        }
        if !available.isEmpty {
          Section("Available") { rows(available, "available") { availableRow($0) } }
        }
      }.formStyle(.grouped)
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(note).font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button("Done", action: close).keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 20).padding(.bottom, 18).padding(.top, 8)
    }.frame(width: 480, height: 520).onExitCommand(perform: close)
  }

  private var note: String {
    if let problem = languages.problem { return problem }
    if languages.added.count >= languages.limit {
      return "Tinktone can keep \(languages.limit) added languages. Remove one to add another."
    }
    return "Languages come from Apple. Your speech stays on this Mac."
  }

  /// A language with one variant is a row; one with more folds open, and is open while searching.
  private func rows(
    _ groups: [LanguageGroup], _ section: String,
    @ViewBuilder trailing: @escaping (String) -> some View
  ) -> some View {
    ForEach(groups) { group in
      if group.locales.count == 1, let locale = group.locales.first {
        LabeledContent(languageName(locale)) { trailing(locale) }
      } else {
        let key = section + group.id
        DisclosureGroup(
          isExpanded: Binding(
            get: { !search.isEmpty || open.contains(key) },
            set: { if $0 { open.insert(key) } else { open.remove(key) } })
        ) {
          ForEach(group.locales, id: \.self) { locale in
            LabeledContent(LanguageGroup.variantName(locale)) { trailing(locale) }
              .padding(.vertical, 5).padding(.leading, 12)
          }
        } label: {
          LabeledContent(group.name) {
            if section == "available", let download = languages.download,
              group.locales.contains(download.locale), !open.contains(key)
            {
              progress(download)
            } else {
              HStack(spacing: 10) {
                Text("\(group.locales.count) variants").foregroundStyle(.secondary)
                if section == "mac" && group.locales.contains(model.speechLocale) { selectedMark }
              }
            }
          }
        }
      }
    }
  }
  @ViewBuilder private func installedRow(_ locale: String) -> some View {
    HStack(spacing: 10) {
      if languages.added.contains(locale) {
        Button("Remove") { Task { await languages.remove(locale) } }
          .disabled(languages.inUse(locale, by: model.speechLocale))
          .help(
            languages.inUse(locale, by: model.speechLocale)
              ? "Choose another language first" : "Remove " + languageName(locale))
          .accessibilityLabel("Remove " + languageName(locale))
      } else {
        Text(languages.origin(of: locale)).foregroundStyle(.secondary)
      }
      if locale == model.speechLocale { selectedMark }
    }
  }
  private var selectedMark: some View {
    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor)
      .accessibilityLabel("Selected")
  }
  private func progress(_ download: SpeechLanguages.Download) -> some View {
    ProgressView(value: min(max(download.progress, 0), 1)).frame(width: 110)
      .accessibilityLabel("Downloading " + languageName(download.locale))
  }
  @ViewBuilder private func availableRow(_ locale: String) -> some View {
    if let download = languages.download, download.locale == locale {
      progress(download)
    } else {
      Button("Download") { Task { await languages.add(locale) } }
        .disabled(!languages.canAdd).accessibilityLabel("Download " + languageName(locale))
    }
  }
}
