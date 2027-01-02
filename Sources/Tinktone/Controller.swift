import AVFoundation
import SwiftUI

let loginLabel = "io.github.vincentmschmitt.tinktone"
let loginFile = home.appendingPathComponent("Library/LaunchAgents/" + loginLabel + ".plist")

struct AppExclusion: Identifiable {
  let id: String
  let name: String
  let url: URL
}

/// The input level, 0 to 1. It changes 20 times a second, so only the level meters observe it:
/// whatever observes the controller is rebuilt with each of its changes, even in a closed window.
final class InputLevel: ObservableObject {
  @Published var value = 0.0
}

final class Controller: ObservableObject {
  @Published var config = Config()
  @Published var devices = [String]()
  @Published var mic = false
  @Published var access = false
  /// The speech languages on this Mac; nil until they were read.
  @Published var speechLanguages: [String]?
  /// Adds and removes speech languages.
  let languages: SpeechLanguages
  @Published var login = fm.fileExists(atPath: loginFile.path)
  let inputLevel = InputLevel()
  var level: Double {
    get { inputLevel.value }
    set { inputLevel.value = newValue }
  }
  /// Whether the mic's handle is held: the firmware's pilot is heard.
  @Published private(set) var handleHeld = false
  /// How far the handle is squeezed, from the pilot's pitch: 0 just held or released to 255
  /// fully squeezed.
  @Published private(set) var handlePosition = 0
  /// The latest message from the Tinktone firmware since listening started, if any.
  @Published private(set) var micMessage: MicMessage?
  /// Whether the mic said it goes to sleep and nothing has shown it awake since.
  @Published private(set) var micAsleep = false
  /// The mic's settings port (docs/mic-settings.md), open while its USB cable is plugged in.
  let micPort = MicSettingsPort()
  /// Whether the settings port is open and the Tinktone firmware answered on it.
  @Published private(set) var micConnected = false
  /// What the mic said last, kept in the config so the Hardware tab shows it without USB.
  @Published private(set) var micFirmware: String?
  @Published private(set) var micProtocol: Int?
  @Published private(set) var micSleepAfter: Int?
  /// A sleep time sent to the mic that it hasn't confirmed yet.
  @Published private(set) var micSleepPending: Int?
  /// The sleep time the Hardware tab shows: the one chosen until the mic confirms it.
  var micSleepShown: Int? { micSleepPending ?? micSleepAfter }
  /// The animation the mic plays at each moment, as it said last.
  @Published private(set) var micAnimations = [MicMoment: MicAnimation]()
  /// Animations sent to the mic that it hasn't confirmed yet.
  @Published private var micAnimationsPending = [MicMoment: MicAnimation]()
  /// The animation the Hardware tab shows: the one chosen until the mic confirms it.
  func micAnimationShown(_ moment: MicMoment) -> MicAnimation? {
    micAnimationsPending[moment] ?? micAnimations[moment]
  }
  private func loadMic() {
    for moment in MicMoment.allCases {
      micAnimations[moment] = (config[moment.configKey] as? String)
        .flatMap(MicAnimation.init(rawValue:))
    }
    micFirmware = config["mic_firmware_version"] as? String
    micProtocol = config["mic_protocol_version"] as? Int
    micSleepAfter = config["mic_sleep_after_s"] as? Int
    notifiedFirmware = config["notified_firmware_version"] as? String
  }
  /// Puts the firmware this build carries onto the mic; nil when the build carries none.
  private(set) var firmwareUpdate: FirmwareUpdate?
  @Published private(set) var updateState = FirmwareUpdate.State.idle
  /// The firmware version this build carries.
  var bundledFirmware: String? { firmwareUpdate?.version }
  /// Whether the mic runs an older firmware than the one this build carries.
  var micUpdateAvailable: Bool { firmwareIsOlder(micFirmware, than: bundledFirmware) }
  /// The bundled version a notification already said was ready.
  private var notifiedFirmware: String?
  /// Whether the Settings window is in front, where the Hardware tab shows what a notification would.
  var settingsInFront: (() -> Bool)?
  /// Uses `firmware` for updates. The real mic disk, settings port and clock do the work.
  func useFirmware(_ firmware: FirmwareSet?) {
    guard let firmware else { return firmwareUpdate = nil }
    let update = FirmwareUpdate(
      firmware: firmware, findDisk: MicDisk.mounted,
      send: { [weak self] in self?.micPort.send($0) },
      unmount: { url, done in
        fm.unmountVolume(at: url, options: [.withoutUI]) { done($0) }
      },
      work: { DispatchQueue.global(qos: .userInitiated).async(execute: $0) },
      main: { DispatchQueue.main.async(execute: $0) },
      after: { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) })
    update.changed = { [weak self] in self?.updateChanged($0) }
    firmwareUpdate = update
  }
  /// Settings → Hardware → Update: puts the bundled firmware onto the mic.
  func updateMicFirmware() {
    guard micConnected, let micProtocol else { return }
    firmwareUpdate?.start(protocolVersion: micProtocol)
  }
  /// The firmware on the mic while its mic disk is FX MIC DISK or TINGDISK.
  @Published private(set) var otherFirmware: OtherFirmware?
  /// The .uf2 this build carries (#35), which sets up a mic in one flash.
  let bundledUF2 = Bundle.main.resourceURL?.appendingPathComponent("Tinktone.uf2")
  /// Flashes the mic's boot drive after the user's click (#33).
  private(set) lazy var micFlash: MicFlash = {
    let flash = MicFlash(
      tinktone: { [bundledUF2] in bundledUF2.flatMap { try? Data(contentsOf: $0) } },
      copy: { try copyToBootDrive($0, named: $1, onto: $2) },
      work: { DispatchQueue.global(qos: .userInitiated).async(execute: $0) },
      main: { DispatchQueue.main.async(execute: $0) },
      after: { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) })
    flash.changed = { [weak self] in self?.flashState = $0 }
    return flash
  }()
  @Published private(set) var flashState = MicFlash.State.idle
  /// Whether this build carries the .uf2 that Install Tinktone Firmware… flashes.
  var canInstallTinktone: Bool { bundledUF2.map { fm.fileExists(atPath: $0.path) } ?? false }
  private var volumeObservers = [NSObjectProtocol]()
  /// Follows disks coming and going: the mic disk of other firmware, and the boot drive while a
  /// flash waits for it.
  private func watchVolumes() {
    let center = NSWorkspace.shared.notificationCenter
    func volume(_ note: Notification) -> URL? {
      note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
    }
    volumeObservers = [
      center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) {
        [weak self] note in
        guard let self, let url = volume(note) else { return }
        self.volumeMounted(url, mounted: Self.mountedVolumes())
      },
      center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) {
        [weak self] note in
        guard let self, let url = volume(note) else { return }
        self.volumeUnmounted(url, mounted: Self.mountedVolumes())
      },
    ]
    otherFirmware = OtherFirmware.find(in: Self.mountedVolumes())
  }
  private static func mountedVolumes() -> [URL] {
    fm.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
  }
  /// A disk appeared; `mounted` is every disk macOS lists now.
  func volumeMounted(_ url: URL, mounted: [URL]) {
    micFlash.mounted(url)
    otherFirmware = OtherFirmware.find(in: mounted)
  }
  /// A disk went; `mounted` is every disk macOS lists now. macOS still lists the disk that went
  /// while it says so (seen 2026-12-22), so it's left out.
  func volumeUnmounted(_ url: URL, mounted: [URL]) {
    micFlash.unmounted(url)
    otherFirmware = OtherFirmware.find(in: mounted.filter { $0.path != url.path })
  }
  /// Settings → Hardware → Install Tinktone Firmware… and Restore → Tinktone firmware: the
  /// go-ahead to flash once the boot drive shows.
  func installTinktoneFirmware() { micFlash.listen(.tinktone) }
  /// Settings → Hardware → Restore → Stock firmware from a file….
  func flashStockFirmware(from url: URL) { micFlash.listen(stockFileAt: url) }
  /// Flashes the stock firmware although it is for the other mic than the boot drive's.
  func flashAnyway() { micFlash.goOn() }
  func cancelFlash() { micFlash.cancel() }
  private func updateChanged(_ state: FirmwareUpdate.State) {
    updateState = state
    if case .failed(let reason) = state, settingsInFront?() != true {
      notify(TinktoneNotification(
        id: "firmware-update", title: "The firmware update failed", body: reason, pane: "Hardware"))
    }
  }
  /// Says once per bundled version that it is ready for the mic.
  private func announceUpdate() {
    guard micUpdateAvailable, let version = bundledFirmware, notifiedFirmware != version else {
      return
    }
    notifiedFirmware = version
    set("notified_firmware_version", version)
    notify(TinktoneNotification(
      id: "firmware-update", title: "Mic firmware \(version) is ready to install",
      body: "Settings → Hardware installs it while the mic’s USB cable is plugged in.", pane: "Hardware"))
  }
  private func startMicPort() {
    micPort.heard = { [weak self] in self?.hearMicPort($0) }
    micPort.changed = { [weak self] open in open ? self?.greetMic() : self?.micPortClosed() }
    micPort.start()
  }
  private func greetMic() {
    micPort.send("hello")
    // The firmware may still be starting: ask again until it answers.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, self.micPort.isOpen, !self.micConnected else { return }
      self.greetMic()
    }
  }
  /// Acts on a line the mic answered on its settings port.
  func hearMicPort(_ line: String) {
    switch MicReply(line) {
    case .hello(let firmware, let version):
      micConnected = true
      if micFirmware != firmware {
        micFirmware = firmware
        set("mic_firmware_version", firmware)
      }
      rememberProtocol(version)
      micPort.send("get")
      if version >= micAnimationProtocol {
        for moment in MicMoment.allCases { micPort.send("get " + moment.rawValue) }
      }
      firmwareUpdate?.heard(MicReply.hello(firmware: firmware, protocolVersion: version))
      announceUpdate()
    case .sleepAfter(let seconds):
      if micSleepPending == seconds { micSleepPending = nil }
      if micSleepAfter != seconds {
        micSleepAfter = seconds
        set("mic_sleep_after_s", seconds)
      }
    case .animation(let moment, let animation):
      if micAnimationsPending[moment] == animation { micAnimationsPending[moment] = nil }
      if micAnimations[moment] != animation {
        micAnimations[moment] = animation
        set(moment.configKey, animation.rawValue)
      }
    case .error(let reason) where firmwareUpdate?.running == true:
      firmwareUpdate?.heard(.error(reason))
    case .error(let reason):
      micSleepPending = nil
      micAnimationsPending = [:]
      failed("The mic refused the setting: " + reason)
    case .paused, .reloading, .switchingOff:
      if let reply = MicReply(line) { firmwareUpdate?.heard(reply) }
    case nil:
      break
    }
  }
  /// The settings port closed: the cable was unplugged or the mic switched off.
  func micPortClosed() {
    micConnected = false
    micSleepPending = nil
    micAnimationsPending = [:]
  }
  /// Asks the mic to switch off after `seconds` unused on batteries.
  func setMicSleepAfter(_ seconds: Int) {
    guard micConnected, seconds != micSleepShown else { return }
    micSleepPending = seconds
    micPort.send("set sleep_after_s \(seconds)")
  }
  /// Asks the mic to play `animation` at `moment`.
  func setMicAnimation(_ animation: MicAnimation, for moment: MicMoment) {
    guard micConnected, animation != micAnimationShown(moment) else { return }
    micAnimationsPending[moment] = animation
    micPort.send("set \(moment.rawValue) \(animation.rawValue)")
  }
  private func rememberProtocol(_ version: Int) {
    guard micProtocol != version else { return }
    micProtocol = version
    set("mic_protocol_version", version)
  }
  /// Finds and installs updates of Tinktone itself.
  private(set) lazy var updates = Updates(
    canAnnounce: { [weak self] in self?.canNotify == true },
    announce: { [weak self] in self?.notify($0) })
  /// Shows notifications; nil in tests and previews, where nothing is asked or shown.
  var notifier: Notifying?
  /// Whether macOS lets Tinktone show notifications, as last read.
  @Published private(set) var notifications = NotificationPermission.notAsked
  /// Settings → General → Show notifications.
  var showNotifications: Bool { config["show_notifications"] as? Bool ?? true }
  func refreshNotifications() {
    notifier?.permission { [weak self] permission in
      if self?.notifications != permission { self?.notifications = permission }
    }
  }
  /// Brings up the system prompt the first time; later answers come from System Settings.
  func askNotifications(then done: @escaping () -> Void = {}) {
    guard let notifier else { return done() }
    notifier.ask { [weak self] permission in
      self?.notifications = permission
      done()
    }
  }
  /// Whether notifications are switched on in Settings and allowed in macOS.
  var canNotify: Bool { notifier != nil && showNotifications && notifications == .allowed }
  /// Shows `notification` if it can.
  func notify(_ notification: TinktoneNotification) {
    guard canNotify else { return }
    notifier?.post(notification)
  }
  /// Follows whether the handle is held and how far, from the pilot. A held handle means the mic
  /// is awake.
  func hearPilot(_ held: Bool, position: Int) {
    if handleHeld != held { handleHeld = held }
    if handlePosition != position { handlePosition = position }
    if held && micAsleep { micAsleep = false }
  }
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
      failed("Could not adjust input volume")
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
  /// What happened last, such as a dictation that was typed.
  @Published private(set) var last = "No input yet"
  /// Why the last dictation, action or setting didn't work, for the menu; nil once one works.
  @Published private(set) var problem: String?
  /// The text of the last dictation, also when it couldn't be typed, so the menu can copy it. Kept
  /// in memory only.
  @Published private(set) var lastDictation: String?
  private func failed(_ reason: String) {
    last = reason
    problem = reason
  }
  /// Keeps what a dictation said, unless it was empty.
  func remember(_ text: String) {
    if !text.isEmpty { lastDictation = text }
  }
  @Published var verifying = false {
    didSet {
      if verifying { cancelDictation() }
    }
  }
  /// While verifying, gets each new message from the mic instead of firing actions.
  private(set) var heardMessage: ((MicMessage) -> Void)?
  /// Who set `heardMessage`, such as the setup guide or the Mic tab.
  private var listener: String?
  /// Sends each message to `hear` instead of firing actions, until `listener` stops listening.
  /// A later listener takes over from an earlier one.
  func listen(_ listener: String, _ hear: @escaping (MicMessage) -> Void) {
    self.listener = listener
    heardMessage = hear
    verifying = true
  }
  /// Ends listening, unless another listener has taken over.
  func stopListening(_ listener: String) {
    guard self.listener == listener else { return }
    self.listener = nil
    heardMessage = nil
    verifying = false
  }
  /// Gets each dictation instead of the app in front, so the setup guide can show it.
  var previewDictation: ((Result<String, Error>) -> Void)? {
    didSet { cancelDictation() }
  }
  /// Opens the setup guide.
  var showSetup: (() -> Void)?
  /// The slot (0–15) the Mic tab shows.
  @Published var selectedSlot = 0
  /// The Mic tab listens to the mic while it is shown and its window is in front.
  var buttonsTabShown = false {
    didSet { listenOnButtonsTab() }
  }
  var buttonsTabActive = false {
    didSet { listenOnButtonsTab() }
  }
  private func listenOnButtonsTab() {
    if buttonsTabShown && buttonsTabActive {
      if listener != "Mic tab" { listen("Mic tab") { [weak self] in self?.show($0) } }
    } else {
      stopListening("Mic tab")
    }
  }
  /// Shows a message the Mic tab heard: Execute pressed in a mode selects its slot.
  func show(_ message: MicMessage) {
    guard message.kind == .press, message.control == .execute,
      let slot = slotIndex(mode: message.mode, slot: message.slot)
    else { return }
    cancelRecording()
    selectedSlot = slot
    AccessibilityNotification.Announcement(slotTitle(slot)).post()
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

  private func followLanguages() {
    languages.changed = { [weak self] installed in
      if self?.speechLanguages != installed { self?.speechLanguages = installed }
    }
    // Someone who adds a language while theirs is missing wants to speak it.
    languages.ready = { [weak self] locale in
      if self?.speechReady == false { self?.set("speech_locale", locale) }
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
    languages = SpeechLanguages()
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
    loadMic()
    useFirmware(FirmwareSet.bundled)
    followLanguages()
    Task { await languages.refresh() }
    refresh()
    startMicPort()
    watchVolumes()
  }
  /// Shows the given settings without reading or writing ~/.tinktone and without touching
  /// audio devices or permissions, so the settings panes can be measured in tests.
  init(settings: Config, languages: SpeechLanguages? = nil) {
    self.languages = languages ?? SpeechLanguages(assets: NoSpeechAssets())
    config = settings
    readonly = true
    if languages != nil { followLanguages() }
    loadMic()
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
    } catch { failed(error.localizedDescription) }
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
    } catch { failed(error.localizedDescription) }
  }
  func refresh() {
    if readonly { return }
    let old = devices
    let was = mic
    mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    access = AXIsProcessTrusted()
    refreshNotifications()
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
    handlePosition = 0
    micMessage = nil
    micAsleep = false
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
    handlePosition = 0
    micMessage = nil
    micAsleep = false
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
      source.deliverData = { [weak self, weak source] messages, pilot, position in
        DispatchQueue.main.async {
          guard let self, let source, self.capture === source else { return }
          self.hearPilot(pilot, position: position)
          for message in messages { self.hear(message) }
        }
      }
      source.deliver = { [weak self, weak source] events, rms, active in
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
      failed(error.localizedDescription)
      recover()
    }
  }
  /// Acts on a new message from the mic: a listener gets it, and otherwise Execute pressed in a
  /// mode fires its slot's action.
  func hear(_ message: MicMessage) {
    micMessage = message
    if let version = message.protocolVersion { rememberProtocol(version) }
    // The state the mic repeats after saying it goes to sleep doesn't wake it.
    if message.kind == .sleep {
      micAsleep = true
    } else if message.kind != .state && micAsleep {
      micAsleep = false
    }
    if verifying {
      heardMessage?(message)
    } else if message.kind == .press, message.control == .execute,
      let slot = slotIndex(mode: message.mode, slot: message.slot)
    {
      output(mapping(slot))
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
        failed("Dictation blocked in " + (front?.localizedName ?? "this app"))
        return
      }
      dictation.start(samples, locale: speechLocale, cleanup: cleanup) { [weak self] result in
        guard let self else { return }
        if let preview = self.previewDictation {
          self.last = "Dictation shown in setup"
          return preview(result)
        }
        if case .success(let text) = result { self.remember(text) }
        guard front == NSWorkspace.shared.frontmostApplication else {
          self.failed("Not typed because the active app changed")
          return
        }
        switch result {
        case .success(let text):
          if !text.isEmpty {
            self.output("transcript", text)
          } else {
            self.failed("Nothing to type")
          }
        case .failure(let error): self.failed(error.localizedDescription)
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
      failed(
        "Dictation blocked in "
          + (NSWorkspace.shared.frontmostApplication?.localizedName ?? "this app"))
      return
    }
    guard AXIsProcessTrusted() else {
      failed("Allow Accessibility in Settings → Privacy")
      return
    }
    let posted = emit(action, text: text)
    guard posted else {
      failed("Could not send keystrokes")
      return
    }
    if DictationAlert.shouldConfirm(action: action, text: text, posted: posted) {
      alert.play(soundName)
    }
    problem = nil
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
    } catch { failed(error.localizedDescription) }
  }
}

extension Controller {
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
