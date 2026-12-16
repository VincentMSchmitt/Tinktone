import AVFoundation
import Speech
import SwiftUI

let loginLabel = "io.github.vincentmschmitt.tinktone"
let loginFile = home.appendingPathComponent("Library/LaunchAgents/" + loginLabel + ".plist")

struct AppExclusion: Identifiable {
  let id: String
  let name: String
  let url: URL
}

final class Controller: ObservableObject {
  @Published var config = Config()
  @Published var devices = [String]()
  @Published var mic = false
  @Published var access = false
  @Published var speechLanguages: [String]?
  @Published var micDisk: MicDisk?
  var mounted: Bool { micDisk != nil }
  var connectedDiskLabel: String? { micDisk.map { $0.name + " connected" } }
  @Published var login = fm.fileExists(atPath: loginFile.path)
  @Published var level = 0.0
  /// Whether the mic's handle is held, judged from the input.
  @Published private(set) var handleHeld = false
  /// The latest message from the Tinktone firmware since listening started, if any.
  @Published private(set) var micMessage: MicMessage?
  /// Whether the firmware's pilot is heard: the handle is held.
  @Published private(set) var pilot = false
  @Published var gain = 0.0
  @Published var adjustable = false
  var adjustingGain = false
  private var inputGain: InputGain?
  private func syncGain(_ input: AVCaptureDevice?) {
    inputGain = input.flatMap { InputGain(uid: $0.uniqueID) }
    adjustable = inputGain?.writable == true
    gain = inputGain?.value ?? 0
  }
  func setGain(_ value: Double) {
    guard let inputGain, inputGain.write(value) else {
      last = "Could not adjust input volume"
      return
    }
    gain = value
  }
  @Published var connection: ListeningState = .starting
  private var lastBuffer = Date()
  private var retried = false
  let alert = DictationAlert()
  var soundName: String {
    let value = config["alert_sound"] as? String ?? "Tink"
    return DictationAlert.names.contains(value) ? value : ""
  }
  var status: ListeningState {
    guard connection == .listening else { return connection }
    if !access { return .accessibility }
    if speechLanguages != nil && !speechReady { return .recognition }
    return .listening
  }
  @Published var last = "No input yet"
  @Published var verifying = false {
    didSet {
      if verifying { cancelDictation() }
    }
  }
  /// While verifying, gets each tone heard and keeps verifying on. Without it, verifying ends
  /// after the first tone.
  private(set) var heardTone: ((Int) -> Void)?
  /// Who set `heardTone`, such as the setup guide or the Buttons tab.
  private var listener: String?
  /// Sends each tone to `hear` instead of firing its action, until `listener` stops listening.
  /// A later listener takes over from an earlier one.
  func listen(_ listener: String, _ hear: @escaping (Int) -> Void) {
    self.listener = listener
    heardTone = hear
    verifying = true
  }
  /// Ends listening, unless another listener has taken over.
  func stopListening(_ listener: String) {
    guard self.listener == listener else { return }
    self.listener = nil
    heardTone = nil
    verifying = false
  }
  /// Gets each dictation instead of the app in front, so the setup guide can show it.
  var previewDictation: ((Result<String, Error>) -> Void)? {
    didSet { cancelDictation() }
  }
  /// Opens the setup guide.
  var showSetup: (() -> Void)?
  @Published var confirm = false
  @Published var selectedSlot = 0 {
    didSet { modeOffShown = false }
  }
  /// Whether the Buttons tab shows the mic in mode off, after it heard such a tone.
  @Published private(set) var modeOffShown = false
  /// The parts of the mic the Buttons tab lights for a moment after it heard a tone.
  @Published private(set) var pressed = Set<MicDrawing.Part>()
  /// The Buttons tab listens to the mic while it is shown and its window is in front.
  var buttonsTabShown = false {
    didSet { listenOnButtonsTab() }
  }
  var buttonsTabActive = false {
    didSet { listenOnButtonsTab() }
  }
  private func listenOnButtonsTab() {
    if buttonsTabShown && buttonsTabActive {
      if listener != "Buttons tab" { listen("Buttons tab") { [weak self] in self?.show($0) } }
    } else {
      stopListening("Buttons tab")
    }
  }
  /// Shows a tone the Buttons tab heard (a slot 0–7, or `modeOff`): selects its slot, and
  /// lights and returns the parts of the mic pressed to play it. Execute plays every tone; Mode
  /// and Slot count when the tone's mode or slot differs from the one shown. A tone with the
  /// mode off tells no slot, so it keeps the slot shown.
  @discardableResult func show(_ tone: Int) -> Set<MicDrawing.Part> {
    var parts: Set<MicDrawing.Part> = [.execute]
    if tone == modeOff {
      if !modeOffShown { parts.insert(.mode) }
      modeOffShown = true
    } else {
      if modeOffShown || tone / 4 != selectedSlot / 4 { parts.insert(.mode) }
      if tone % 4 != selectedSlot % 4 { parts.insert(.slot) }
      cancelRecording()
      selectedSlot = tone
    }
    pressed = parts
    AccessibilityNotification.Announcement(slotTitle(tone)).post()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
      if self?.pressed == parts { self?.pressed = [] }
    }
    return parts
  }
  @Published var recordingSlot: Int?
  var keyMonitor: Any?
  var capture: Capture? {
    didSet { cancelDictation() }
  }
  var readonly = false
  var icon: ((Bool) -> Void)?
  let audio = DispatchQueue(label: "Tinktone session")
  private let dictation = DictationQueue()
  var enabled: Bool { config["enabled"] as? Bool ?? true }
  var device: String { config["device_name"] as? String ?? "USB Audio Device" }
  var cleanup: DictationCleanup {
    DictationCleanup(rawValue: config["dictation_cleanup"] as? String ?? "") ?? .natural
  }
  var speechLocale: String {
    let saved = config["speech_locale"] as? String
    let requested = Locale(identifier: saved ?? Locale.current.identifier)
    let installed = speechLanguages ?? []
    if let match = installed.first(where: {
      Locale(identifier: $0).identifier(.bcp47) == requested.identifier(.bcp47)
    }) { return match }
    // Preserve an explicit choice if its assets disappear.
    if let saved { return saved }
    return installed.first {
      Locale(identifier: $0).language.languageCode == requested.language.languageCode
    } ?? requested.identifier
  }
  var speechReady: Bool { speechLanguages?.contains(speechLocale) == true }

  func refreshLanguages() {
    Task { @MainActor in
      speechLanguages = SpeechTranscriber.isAvailable
        ? await SpeechTranscriber.installedLocales.map(\.identifier).sorted() : []
    }
  }
  var mappings: [String: String] { config["slot_actions"] as? [String: String] ?? [:] }
  var excludedIDs: Set<String> { Set(config["excluded_app_bundle_ids"] as? [String] ?? []) }
  var excludedApplications: [AppExclusion] {
    excludedIDs.compactMap { id in
      guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
        let bundle = Bundle(url: url)
      else { return nil }
      return AppExclusion(
        id: id,
        name: (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
          ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
          ?? url.deletingPathExtension().lastPathComponent, url: url)
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }
  @discardableResult func exclude(url: URL) -> Bool {
    guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier else {
      last = "Choose a macOS app (.app)"
      return false
    }
    guard id != Bundle.main.bundleIdentifier else {
      last = "Tinktone is always excluded"
      return false
    }
    guard !excludedIDs.contains(id) else {
      last = "App is already excluded"
      return true
    }
    set("excluded_app_bundle_ids", Array(excludedIDs.union([id])).sorted())
    last = "Added to excluded apps"
    return true
  }
  func include(_ id: String) {
    set("excluded_app_bundle_ids", Array(excludedIDs.subtracting([id])).sorted())
  }
  init() {
    do {
      if fm.fileExists(atPath: configURL.path) {
        guard
          let settings = try JSONSerialization.jsonObject(with: Data(contentsOf: configURL))
            as? Config
        else { throw Failure("Invalid settings") }
        config = settings
      }
    } catch {
      readonly = true
      connection = .configuration
      return
    }
    refreshLanguages()
    refresh()
  }
  /// Shows the given settings without reading or writing ~/.tinktone and without touching
  /// audio devices or permissions, so the settings panes can be measured in tests.
  init(settings: Config) {
    config = settings
    readonly = true
  }
  func set(_ key: String, _ value: Any) {
    guard !readonly else { return }
    if key == "speech_locale" { cancelDictation() }
    config[key] = value
    do {
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      try JSONSerialization.data(
        withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      ).write(to: configURL, options: .atomic)
    } catch { last = error.localizedDescription }
    if ["device_name", "enabled"].contains(key) { restart() }
  }
  func toggleLogin(_ value: Bool) {
    do {
      if value {
        try fm.createDirectory(
          at: loginFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(
          fromPropertyList: [
            "Label": loginLabel, "ProgramArguments": ["/usr/bin/open", Bundle.main.bundlePath],
            "RunAtLoad": true,
          ] as Config, format: .xml, options: 0
        ).write(to: loginFile, options: .atomic)
      } else {
        try fm.removeItem(at: loginFile)
      }
      login = value
      set("start_at_login", value)
    } catch { last = error.localizedDescription }
  }
  func refresh() {
    if readonly { return }
    let old = devices
    let was = mic
    mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    access = AXIsProcessTrusted()
    let connected = MicDisk.connected()
    if connected != micDisk {
      confirm = false
      // Ejecting after a load keeps its result; the next mic disk that appears clears it.
      if connected != nil { toneResult = nil }
      micDisk = connected
    }
    let inputs = Capture.inputs
    devices = inputs.map { $0.localizedName }
    if was != mic || old.contains(device) != devices.contains(device) || connection == .starting {
      restart()
    } else if capture != nil && Date().timeIntervalSince(lastBuffer) > 8 {
      recover()
    } else if !adjustingGain {
      syncGain(inputs.first { $0.localizedName == device })
    }
  }
  // Give an interrupted session one automatic retry before asking the user.
  private func recover() {
    if !retried {
      restart(automatic: true)
      return
    }
    if let old = capture { audio.async { old.session.stopRunning() } }
    capture = nil
    level = 0
    handleHeld = false
    micMessage = nil
    pilot = false
    icon?(false)
    connection = .failure
  }
  func restart(automatic: Bool = false) {
    retried = automatic
    if let old = capture { audio.async { old.session.stopRunning() } }
    capture = nil
    let selected = Capture.inputs.first { $0.localizedName == device }
    syncGain(selected)
    level = 0
    handleHeld = false
    micMessage = nil
    pilot = false
    icon?(false)
    guard enabled else {
      connection = .paused
      return
    }
    guard mic else {
      connection = .microphone
      return
    }
    guard let input = selected else {
      connection = .unavailable
      return
    }
    do {
      let source = try Capture(config, device: input)
      capture = source
      connection = .connecting
      lastBuffer = Date()
      source.deliverData = { [weak self, weak source] messages, pilot in
        DispatchQueue.main.async {
          guard let self, let source, self.capture === source else { return }
          if let message = messages.last { self.micMessage = message }
          if self.pilot != pilot { self.pilot = pilot }
        }
      }
      source.deliver = { [weak self, weak source] slot, events, rms, active, held in
        DispatchQueue.main.async {
          guard let self, let source, self.capture === source else { return }
          if rms < 0 {
            self.cancelDictation()
            self.connection = .format
            return
          }
          self.lastBuffer = Date()
          self.retried = false
          if self.connection != .listening { self.connection = .listening }
          self.level = InputMeter.level(rms: rms, previous: self.level)
          self.icon?(active)
          if self.handleHeld != held { self.handleHeld = held }
          if let slot {
            if self.verifying {
              self.last = testResult(slot)
              if let heard = self.heardTone { heard(slot) } else { self.verifying = false }
            } else if slot != modeOff {
              self.output(self.mappings[String(slot + 1)] ?? defaults[slot])
            }
          }
          if !self.verifying {
            for event in events { self.handleSpeech(event) }
          }
        }
      }
      audio.async {
        source.session.startRunning()
        DispatchQueue.main.async {
          if self.capture === source && !source.session.isRunning { self.recover() }
        }
      }
    } catch {
      last = error.localizedDescription
      recover()
    }
  }
  private func cancelDictation() {
    dictation.reset()
    if last == "Transcribing…" { last = "Dictation cancelled" }
  }

  private func handleSpeech(_ event: SpeechEvent) {
    switch event {
    case .start(let samples):
      let front = NSWorkspace.shared.frontmostApplication
      guard previewDictation != nil || front.map(allowed) == true else {
        last = "Dictation blocked in " + (front?.localizedName ?? "this app")
        return
      }
      dictation.start(samples, locale: speechLocale, cleanup: cleanup) { [weak self] result in
        guard let self else { return }
        if let preview = self.previewDictation {
          self.last = "Dictation shown in setup"
          return preview(result)
        }
        guard front == NSWorkspace.shared.frontmostApplication else {
          self.last = "Skipped · active app changed"
          return
        }
        switch result {
        case .success(let text):
          if !text.isEmpty {
            self.output("transcript", text)
          } else {
            self.last = "Nothing to type"
          }
        case .failure(let error): self.last = error.localizedDescription
        }
      }
    case .audio(let samples):
      dictation.append(samples)
    case .finish:
      if dictation.isActive {
        last = "Transcribing…"
        dictation.finish()
      }
    case .discard:
      dictation.discard()
    }
  }
  func allowed(_ app: NSRunningApplication) -> Bool {
    return app.processIdentifier != ProcessInfo.processInfo.processIdentifier
      && app.bundleIdentifier != Bundle.main.bundleIdentifier
      && !excludedIDs.contains(app.bundleIdentifier ?? "")
  }
  func output(_ action: String, _ text: String? = nil) {
    guard enabled, action != "noop", !verifying else { return }
    guard let app = NSWorkspace.shared.frontmostApplication, allowed(app) else {
      last =
        "Dictation blocked in "
        + (NSWorkspace.shared.frontmostApplication?.localizedName ?? "this app")
      return
    }
    guard AXIsProcessTrusted() else {
      last = "Allow Accessibility in General"
      return
    }
    let posted = emit(action, text: text)
    guard posted else {
      last = "Could not send keystrokes"
      return
    }
    if DictationAlert.shouldConfirm(action: action, text: text, posted: posted) {
      alert.play(soundName)
    }
    last = (text == nil ? actionTitle(action) : "Dictated") + " → " + (app.localizedName ?? "")
    guard config["log_activity"] as? Bool == true else { return }
    let path = config["log_path"] as? String ?? ""
    let url =
      path.isEmpty
      ? home.appendingPathComponent("Library/Logs/Tinktone-activity.log")
      : URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    do {
      if !fm.fileExists(atPath: url.path) { try Data().write(to: url) }
      let log = try FileHandle(forWritingTo: url)
      defer { try? log.close() }
      try log.seekToEnd()
      let fields = [
        ISO8601DateFormatter().string(from: Date()), text == nil ? "action" : "transcript",
        app.localizedName ?? "", text ?? action,
      ]
      try log.write(
        contentsOf: Data(
          (fields.map { $0.components(separatedBy: .controlCharacters).joined(separator: " ") }
            .joined(separator: "\t") + "\n").utf8))
    } catch { last = error.localizedDescription }
  }
  /// The outcome of the last Load Tones, shown in the Mic section until a mic disk appears again.
  @Published var toneResult: (ok: Bool, text: String)?
  @discardableResult func installTones() -> Bool {
    let backup = folder.appendingPathComponent("backup-" + UUID().uuidString)
    defer { toneResult = (last == Self.tonesCopied, last) }
    do {
      guard let disk = micDisk, disk == MicDisk.connected() else {
        throw Failure("Connect one Ting mic over USB-C and try again.")
      }
      guard let root = Bundle.main.resourceURL else { throw Failure("Missing tone files") }
      try ToneInstaller.install(
        from: root.appendingPathComponent("ting-config"), to: disk.url, backup: backup)
      last = Self.tonesCopied
      return true
    } catch {
      last = error.localizedDescription
      return false
    }
  }
}

extension Controller {
  static let tonesCopied = "Tones copied. Eject the mic’s disk to load them."
  func mapping(_ slot: Int) -> String { mappings[String(slot + 1)] ?? defaults[slot] }
  func assign(_ action: String, to slot: Int) {
    cancelRecording()
    var map = mappings
    map[String(slot + 1)] = action
    set("slot_actions", map)
  }
  func cancelRecording() {
    if let token = keyMonitor {
      NSEvent.removeMonitor(token)
      keyMonitor = nil
    }
    if recordingSlot != nil { recordingSlot = nil }
  }
  func record(_ slot: Int) {
    cancelRecording()
    selectedSlot = slot
    recordingSlot = slot
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, self.recordingSlot == slot, NSApp.keyWindow != nil else { return event }
      if !event.isARepeat { self.assign(Shortcut(event: event).id, to: slot) }
      return nil
    }
  }
}
