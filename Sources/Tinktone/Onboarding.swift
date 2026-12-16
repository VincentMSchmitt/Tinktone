import AVFoundation
import Combine
import CoreAudio
import SwiftUI

/// The steps of the setup guide, in order.
enum SetupStep: Int, CaseIterable {
  case welcome, connect, microphone, level, tones, buttons, language, accessibility, trial, done
  /// Steps that need the mic at hand can be skipped.
  var skippable: Bool { [.connect, .level, .tones, .buttons, .trial].contains(self) }
}

/// Which mic buttons the button test has proved. The mic plays a tone only for Execute, so a
/// tone proves Execute, a tone of another slot proves Slot, and one of the other mode proves Mode.
struct ButtonTest {
  private(set) var heard = [Int]()
  var proved: Set<MicDrawing.Part> {
    var parts = Set<MicDrawing.Part>()
    if !heard.isEmpty { parts.insert(.execute) }
    if Set(heard.map { $0 % 4 }).count > 1 { parts.insert(.slot) }
    if Set(heard.map { $0 / 4 }).count > 1 { parts.insert(.mode) }
    return parts
  }
  var passed: Bool { proved.count == 3 }
  /// Records a tone and returns the buttons pressed to play it.
  @discardableResult mutating func hear(_ slot: Int) -> Set<MicDrawing.Part> {
    var pressed: Set<MicDrawing.Part> = [.execute]
    if let last = heard.last {
      if last % 4 != slot % 4 { pressed.insert(.slot) }
      if last / 4 != slot / 4 { pressed.insert(.mode) }
    }
    heard.append(slot)
    return pressed
  }
}

/// Passes once a second of audio in a row has held a healthy speech level. The meter holds
/// peaks, so a click stays up for about 5 blocks and a half-second tone for about 15.
struct LevelCheck {
  static let healthy = 0.45..<0.97
  private(set) var run = 0
  private(set) var passed = false
  mutating func hear(_ level: Double) {
    run = Self.healthy.contains(level) ? run + 1 : 0
    if run >= 20 { passed = true }
  }
}

/// The state of the setup guide. Steps that listen hook into the controller while they are open.
final class Setup: ObservableObject {
  let model: Controller
  @Published private(set) var step = SetupStep.welcome
  @Published private(set) var back = false
  @Published private(set) var buttons = ButtonTest()
  @Published private(set) var pressed = Set<MicDrawing.Part>()
  /// Whether the last tone on the button step had no mode LED, so the mic was in mode off.
  @Published private(set) var heardModeOff = false
  @Published private(set) var level = LevelCheck()
  @Published private(set) var tonesInstalled = false
  @Published private(set) var transcript = ""
  @Published private(set) var problem = ""
  @Published private(set) var welcomeLit: MicDrawing.Part?
  /// Set once the Accessibility alert was asked for; later clicks open System Settings.
  @Published private(set) var askedAccessibility = false
  /// Set when the window first shows, so the drawing can fade in.
  @Published var appeared = false
  /// Called after the last step.
  var finished: () -> Void = {}
  private var baseline = Set<String>()
  private var watchers = Set<AnyCancellable>()
  private var levelWatcher: AnyCancellable?
  private var timer: Timer?
  private var welcome: Task<Void, Never>?

  init(model: Controller) {
    self.model = model
    model.$devices.sink { [weak self] _ in
      DispatchQueue.main.async { self?.pickNewInput() }
    }.store(in: &watchers)
    // Everything the guide shows except the level, which changes 20 times a second and is
    // read only by the views that show it.
    let shown: [AnyPublisher<Void, Never>] = [
      model.$config.map { _ in }.eraseToAnyPublisher(),
      model.$devices.map { _ in }.eraseToAnyPublisher(),
      model.$mic.map { _ in }.eraseToAnyPublisher(),
      model.$access.map { _ in }.eraseToAnyPublisher(),
      model.$speechLanguages.map { _ in }.eraseToAnyPublisher(),
      model.$micDisk.map { _ in }.eraseToAnyPublisher(),
      model.$login.map { _ in }.eraseToAnyPublisher(),
      model.$gain.map { _ in }.eraseToAnyPublisher(),
      model.$adjustable.map { _ in }.eraseToAnyPublisher(),
      model.$connection.map { _ in }.eraseToAnyPublisher(),
      model.$last.map { _ in }.eraseToAnyPublisher(),
    ]
    Publishers.MergeMany(shown).sink { [weak self] in self?.objectWillChange.send() }
      .store(in: &watchers)
    enter(.welcome)
  }

  func isComplete(_ step: SetupStep) -> Bool {
    switch step {
    case .welcome, .done: return true
    case .connect: return model.devices.contains(model.device)
    case .microphone: return model.mic
    case .level: return level.passed
    case .tones: return tonesInstalled && !firmwareOutdated
    case .buttons: return buttons.passed
    case .language: return model.speechReady
    case .accessibility: return model.access
    case .trial: return !transcript.isEmpty
    }
  }
  /// True when the connected mic's firmware is known to play its factory sounds instead of the
  /// tones. An unreadable version doesn't count, so it never blocks the guide.
  var firmwareOutdated: Bool { model.micDisk?.firmware.map { !$0.playsTones } ?? false }
  func forward() {
    guard let next = SetupStep(rawValue: step.rawValue + 1) else {
      close()
      model.set("onboarding_done", true)
      return finished()
    }
    go(next, back: false)
  }
  func backward() {
    guard let previous = SetupStep(rawValue: step.rawValue - 1) else { return }
    go(previous, back: true)
  }
  /// Ends the guide, for example when its window closes.
  func close() {
    leave(step)
    watchers.removeAll()
  }
  private func go(_ next: SetupStep, back: Bool) {
    leave(step)
    self.back = back
    step = next
    enter(next)
  }

  private func enter(_ step: SetupStep) {
    problem = ""
    switch step {
    case .welcome:
      welcome = Task { @MainActor [weak self] in
        for part in [MicDrawing.Part.mode, .slot, .execute, nil] {
          try? await Task.sleep(for: .milliseconds(500))
          guard !Task.isCancelled else { return }
          self?.welcomeLit = part
        }
      }
    case .connect: baseline = Set(usbInputs())
    case .level:
      levelWatcher = model.$level.sink { [weak self] in self?.level.hear($0) }
    case .buttons:
      model.listen("setup guide") { [weak self] in self?.hear($0) }
    case .accessibility where !AXIsProcessTrusted():
      timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
        guard let self, AXIsProcessTrusted() else { return }
        timer.invalidate()
        self.model.access = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
          if self.step == .accessibility { self.forward() }
        }
      }
    case .trial:
      model.previewDictation = { [weak self] result in
        switch result {
        case .success(let text) where text.isEmpty:
          self?.transcript = ""
          self?.problem = "Nothing to type. Try another dictation."
        case .success(let text):
          self?.transcript = text
          self?.problem = ""
        case .failure(let error): self?.problem = error.localizedDescription
        }
      }
    default: break
    }
  }
  private func leave(_ step: SetupStep) {
    welcome?.cancel()
    welcomeLit = nil
    timer?.invalidate()
    timer = nil
    levelWatcher = nil
    if step == .buttons {
      model.stopListening("setup guide")
    }
    if step == .trial { model.previewDictation = nil }
  }

  /// The first input that was not there when the step opened.
  static func newInput(_ inputs: [String], since baseline: Set<String>) -> String? {
    inputs.first { !baseline.contains($0) }
  }
  private func usbInputs() -> [String] {
    Capture.inputs.filter { $0.transportType == Int32(kAudioDeviceTransportTypeUSB) }
      .map(\.localizedName)
  }
  private func pickNewInput() {
    guard step == .connect else { return }
    let inputs = usbInputs()
    if let input = Self.newInput(inputs, since: baseline) { model.set("device_name", input) }
    baseline.formUnion(inputs)
  }
  private func hear(_ slot: Int) {
    // "Mode off" proves no button; it means the mic has no mode LED lit.
    guard slot != modeOff else {
      problem = "No mode LED is lit, so the mic is in mode off. Press Mode, then Execute."
      heardModeOff = true
      return
    }
    problem = ""
    heardModeOff = false
    let parts = buttons.hear(slot)
    pressed = parts
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      if self?.pressed == parts { self?.pressed = [] }
    }
  }

  func installTones() {
    tonesInstalled = model.installTones()
    problem = tonesInstalled ? "" : model.last
  }
  func allowMicrophone() {
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
      return openPrivacySettings("Microphone")
    }
    AVCaptureDevice.requestAccess(for: .audio) { _ in
      DispatchQueue.main.async { self.model.refresh() }
    }
  }
  func allowAccessibility() {
    guard !askedAccessibility else { return openPrivacySettings("Accessibility") }
    askedAccessibility = true
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
  }
}

/// Teenage Engineering's firmware downloads for the EP-2350.
let firmwareDownloads = URL(string: "https://teenage.engineering/downloads/ep-2350")!

/// A status line whose circle turns into a checkmark when its condition is met.
struct StatusLine: View {
  let done: Bool
  let text: String
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    Label {
      Text(text).foregroundStyle(done ? .primary : .secondary)
    } icon: {
      Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
        .foregroundStyle(done ? Color.green : Color.secondary)
        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
        .symbolEffect(.bounce, value: reduceMotion ? false : done)
    }.animation(.default, value: done)
  }
}

/// Redraws its content on every change of the level or the handle, so the rest of the guide
/// doesn’t.
struct LevelReader<Content: View>: View {
  @ObservedObject var model: Controller
  let content: (Double, Bool) -> Content
  var body: some View { content(model.level, model.handleHeld) }
}

struct SetupView: View {
  @ObservedObject var setup: Setup
  /// Not observed: the guide redraws through `setup`, and only `LevelReader` follows the level.
  let model: Controller
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var step: SetupStep { setup.step }
  private var motion: Animation {
    reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.4, bounce: 0.25)
  }

  private var progress: some View {
    HStack(spacing: 6) {
      ForEach(SetupStep.allCases, id: \.self) { item in
        Capsule()
          .fill(item.rawValue <= step.rawValue ? Color.accentColor : Color.secondary.opacity(0.25))
          .frame(width: item == step ? 22 : 7, height: 7)
      }
    }.accessibilityElement(children: .ignore)
      .accessibilityLabel("Step \(step.rawValue + 1) of \(SetupStep.allCases.count)")
  }
  /// The drawing follows the handle on every step and glows with the level on the steps that
  /// listen to speech.
  private var drawing: some View {
    LevelReader(model: model) { level, held in
      drawing(held: held, glow: [.level, .trial].contains(step) ? level : 0)
    }
  }
  private func drawing(held: Bool, glow: Double) -> some View {
    let heard = setup.buttons.heard.last ?? 0
    let bank = step != .buttons ? 0 : setup.heardModeOff ? nil : heard / 4
    let slot = step == .buttons ? heard % 4 : 0
    return MicDrawing(
      mode: MicDrawing.mode(bank: bank),
      slot: slot,
      lit: step == .welcome
        ? Set([setup.welcomeLit].compactMap { $0 })
        : step == .connect ? [.lineOut] : step == .buttons ? setup.pressed : [],
      checked: step == .buttons ? setup.buttons.proved : [],
      squeeze: held ? 1 : 0,
      title: slotTitle(bank.map { $0 * 4 + slot } ?? modeOff),
      glow: glow
    )
    .opacity(setup.appeared ? 1 : 0)
    .scaleEffect(setup.appeared || reduceMotion ? 1 : 0.94)
    .animation(.easeOut(duration: 0.6), value: setup.appeared)
    .onAppear { setup.appeared = true }
  }
  private func numbered(_ lines: [String]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(lines.indices, id: \.self) { i in
        Label {
          Text(lines[i]).fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "\(i + 1).circle.fill").foregroundStyle(.secondary)
        }
      }
    }
  }
  private var nextButton: String {
    let proved = setup.buttons.proved
    if proved.isEmpty { return "Waiting for a tone…" }
    return "Now press " + (proved.contains(.slot) ? "Mode" : "Slot") + ", then Execute."
  }
  /// What the capture is doing, when it is not listening.
  private var listening: String? {
    model.connection == .listening ? nil : model.connection.rawValue
  }

  private var title: String {
    switch step {
    case .welcome: return "Welcome to Tinktone"
    case .connect: return "Connect the Mic"
    case .microphone: return "Allow Microphone Access"
    case .level: return "Check the Level"
    case .tones: return "Load the Tones"
    case .buttons: return "Test the Buttons"
    case .language: return "Choose a Language"
    case .accessibility: return "Allow Accessibility"
    case .trial: return "Try It"
    case .done: return "You’re All Set"
    }
  }
  private var message: String {
    switch step {
    case .welcome:
      return
        "Squeeze the handle and talk to type in any app. Press the mic’s buttons to send keys."
    case .connect: return "The mic sends its sound through a USB audio adapter."
    case .microphone:
      return "Tinktone listens to the mic to hear your speech and the button tones."
    case .level:
      return "Squeeze the handle and say a few words. Aim for the middle of the meter."
    case .tones:
      return "Tinktone hears the mic’s buttons as short tones. Put them on the mic once."
    case .buttons:
      return
        "Press Execute. Then press Slot and Execute. Then press Mode and Execute. No keys are sent."
    case .language: return "Choose a language installed on this Mac for speech recognition."
    case .accessibility:
      return "Tinktone needs Accessibility access to type your dictation and send keys."
    case .trial: return "Squeeze the handle, say something, and let go."
    case .done:
      return "Tinktone now runs in the menu bar."
    }
  }

  @ViewBuilder private var content: some View {
    switch step {
    case .welcome: EmptyView()
    case .connect:
      numbered([
        "Plug a 3.5 mm cable into the mic’s line-out.",
        "Plug the other end into the mic jack of your USB audio adapter.",
        "Connect the adapter to your Mac.",
      ])
      Picker(
        "Input",
        selection: Binding(get: { model.device }, set: { model.set("device_name", $0) })
      ) {
        if !model.devices.contains(model.device) {
          Text(model.device + " (offline)").tag(model.device)
        }
        ForEach(model.devices, id: \.self) { Text($0).tag($0) }
      }.frame(maxWidth: 300)
      StatusLine(
        done: setup.isComplete(.connect),
        text: setup.isComplete(.connect) ? "Connected" : "Waiting for the adapter…")
    case .microphone:
      if model.mic {
        StatusLine(done: true, text: "Microphone access allowed")
      } else {
        Button(
          AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
            ? "Allow Microphone…" : "Open System Settings…", action: setup.allowMicrophone)
      }
    case .level:
      LevelReader(model: model) { level, _ in LevelMeter(level: level) }
      HStack(spacing: 6) {
        Image(systemName: "mic.fill").imageScale(.small)
        Slider(value: Binding(get: { model.gain }, set: model.setGain), in: 0...1) {
          Text("Input volume")
        } onEditingChanged: { model.adjustingGain = $0 }
          .labelsHidden()
        Image(systemName: "mic.fill").imageScale(.large)
      }.foregroundStyle(.secondary).frame(width: 240).disabled(!model.adjustable)
        .help(model.adjustable ? "Input volume" : "Input volume unavailable for this device")
      StatusLine(
        done: setup.level.passed,
        text: setup.level.passed ? "Your voice comes through clearly" : listening ?? "Listening…")
    case .tones:
      if !model.mounted {
        numbered(["Connect the mic to your Mac with USB-C.", "Wait for the mic’s disk to appear."])
      }
      StatusLine(
        done: model.mounted, text: model.connectedDiskLabel ?? "Waiting for the mic’s disk…")
      if let firmware = model.micDisk?.firmware {
        if firmware.playsTones {
          StatusLine(done: true, text: "Firmware " + firmware.description)
        } else {
          Label(
            "Firmware " + firmware.description + " · update to " + MicFirmware.minimum.description
              + " or newer",
            systemImage: "exclamationmark.triangle.fill"
          ).symbolRenderingMode(.multicolor)
          Text(
            "This firmware plays the mic’s own sounds instead of the tones. Hold the handle, double-click the button above USB-C, and drag the new firmware onto the BOOT disk."
          ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Link("Download Firmware", destination: firmwareDownloads)
        }
      }
      if setup.tonesInstalled {
        StatusLine(done: true, text: "Tones installed")
        Text("Eject the mic’s disk, then turn the mic off and on again.")
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Button("Back Up and Install", action: setup.installTones).disabled(!model.mounted)
        if !setup.firmwareOutdated {
          Button("My mic already has the Tinktone tones", action: setup.forward)
            .buttonStyle(.link)
        }
      }
    case .buttons:
      StatusLine(
        done: setup.buttons.passed,
        text: setup.buttons.passed ? "All three buttons work" : listening ?? nextButton)
    case .language:
      languagePicker(model)
    case .accessibility:
      if model.access {
        StatusLine(done: true, text: "Accessibility allowed")
      } else {
        Button(
          setup.askedAccessibility ? "Open System Settings…" : "Allow Accessibility…",
          action: setup.allowAccessibility)
        Text("Turn on Tinktone in the list. This step finishes by itself.")
          .font(.callout).foregroundStyle(.secondary)
      }
    case .trial:
      Group {
        if model.last == "Transcribing…" {
          ProgressView().controlSize(.small)
        } else if setup.transcript.isEmpty {
          Text(listening ?? "Your words appear here.").foregroundStyle(.secondary)
        } else {
          Text(setup.transcript).textSelection(.enabled)
            .transition(.opacity)
        }
      }.frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .animation(motion, value: setup.transcript)
        .accessibilityLabel(setup.transcript.isEmpty ? "No dictation yet" : setup.transcript)
    case .done:
      HStack(spacing: 10) {
        Image(systemName: "mic.fill")
          .symbolEffect(.pulse, isActive: !reduceMotion)
          .frame(width: 34, height: 24)
          .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
          .accessibilityHidden(true)
        Text("Click this icon for status and settings.")
      }
      Toggle("Start at login", isOn: Binding(get: { model.login }, set: model.toggleLogin))
        .toggleStyle(.switch)
    }
    if !setup.problem.isEmpty {
      Text(setup.problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      progress.padding(.top, 18).animation(reduceMotion ? nil : motion, value: step)
      HStack(spacing: 28) {
        drawing
        VStack(alignment: .leading, spacing: 14) {
          Text(title).font(.title.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
          Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          content
        }.frame(width: 330, height: 300, alignment: .topLeading)
          .id(step)
          .transition(
            reduceMotion
              ? .opacity
              : .asymmetric(
                insertion: .offset(x: setup.back ? -24 : 24).combined(with: .opacity),
                removal: .opacity))
      }.frame(maxHeight: .infinity)
      HStack {
        if step != .welcome { Button("Back", action: setup.backward) }
        Spacer()
        if step.skippable && step != .tones && !setup.isComplete(step) {
          Button("Skip", action: setup.forward)
        }
        Button(step == .done ? "Finish" : "Continue", action: setup.forward)
          .keyboardShortcut(.defaultAction)
          .disabled(!setup.isComplete(step))
      }.controlSize(.large).padding(20)
    }
    .frame(width: 720, height: 480)
    .animation(motion, value: step)
  }
}
