import AVFoundation
import Combine
import CoreAudio
import SwiftUI

/// The steps of the setup guide, in order.
enum SetupStep: Int, CaseIterable {
  case welcome, connect, microphone, level, buttons, language, accessibility, notifications, trial,
    done
  /// Steps that need the mic at hand can be skipped, except connecting it: without the mic on
  /// both cables, the guide can't go on.
  var skippable: Bool { [.level, .buttons, .trial].contains(self) }
}

/// Which mic buttons the button test has proved: each press the mic reports proves its button.
struct ButtonTest {
  private(set) var proved = Set<MicDrawing.Part>()
  var passed: Bool { proved.count == 3 }
  mutating func hear(_ message: MicMessage) {
    let parts: [MicMessage.Control: MicDrawing.Part] = [.mode: .mode, .slot: .slot, .execute: .execute]
    if message.kind == .press, let control = message.control, let part = parts[control] {
      proved.insert(part)
    }
  }
}

/// Passes once a second of audio has held a healthy speech level. Speech dips between words, so
/// a dip of up to 0.2 s keeps the count; a longer pause starts it again.
struct LevelCheck {
  static let healthy = 0.45..<0.97
  /// The most 50 ms blocks outside the healthy level that keep the count.
  static let dip = 4
  /// The healthy blocks counted so far.
  private(set) var run = 0
  private var outside = 0
  private(set) var passed = false
  mutating func hear(_ level: Double) {
    if Self.healthy.contains(level) {
      run += 1
      outside = 0
    } else {
      outside += 1
      if outside > Self.dip { run = 0 }
    }
    if run >= 20 { passed = true }
  }
}

/// The state of the setup guide. Steps that listen hook into the controller while they are open.
final class Setup: ObservableObject {
  let model: Controller
  @Published private(set) var step = SetupStep.welcome
  @Published private(set) var back = false
  @Published private(set) var buttons = ButtonTest()
  @Published private(set) var level = LevelCheck()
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
      model.$notifications.map { _ in }.eraseToAnyPublisher(),
      model.$speechLanguages.map { _ in }.eraseToAnyPublisher(),
      model.$micMessage.map { _ in }.eraseToAnyPublisher(),
      model.$micConnected.map { _ in }.eraseToAnyPublisher(),
      model.$otherFirmware.map { _ in }.eraseToAnyPublisher(),
      model.$flashState.map { _ in }.eraseToAnyPublisher(),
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
    case .connect: return connectWaitsFor == nil
    case .microphone: return model.mic
    case .level: return level.passed
    case .buttons: return buttons.passed
    case .language: return model.speechReady
    case .accessibility: return model.access
    // Either answer to the system prompt is fine: Continue asks it.
    case .notifications: return true
    case .trial: return !transcript.isEmpty
    }
  }
  func forward() {
    guard let next = SetupStep(rawValue: step.rawValue + 1) else {
      close()
      model.set("onboarding_done", true)
      return finished()
    }
    // Continue brings up the system prompt, and the guide goes on after any answer.
    if step == .notifications && model.notifications == .notAsked {
      return model.askNotifications { [weak self] in
        guard let self, self.step == .notifications else { return }
        self.go(next, back: false)
      }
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
      levelWatcher = model.inputLevel.$value.sink { [weak self] in self?.level.hear($0) }
    case .buttons:
      model.listen("setup guide") { [weak self] in self?.buttons.hear($0) }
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

  /// What Connect the Mic asks for, in order. The USB-C cable shows the mic disk, by which
  /// Tinktone tells Teenage Engineering's firmware apart, and carries the settings port.
  static let connectSteps = [
    "Plug a 3.5 mm cable into the mic’s line-out.",
    "Plug the other end into the mic jack of your USB audio adapter.",
    "Connect the adapter to your Mac.",
    "Plug the mic’s USB-C cable into your Mac too, so Tinktone can check its firmware.",
  ]

  /// What Connect the Mic still waits for, or nil once both are there.
  var connectWaitsFor: String? {
    Self.connectWaitsFor(
      adapter: model.devices.contains(model.device), connected: model.micConnected,
      other: model.otherFirmware)
  }
  /// What Connect the Mic still waits for: the adapter, then the mic over its USB-C cable, which
  /// shows as an answer on the settings port or as the mic disk of Teenage Engineering's
  /// firmware. Nil once both are there.
  static func connectWaitsFor(adapter: Bool, connected: Bool, other: OtherFirmware?) -> String? {
    if !adapter { return "Waiting for the adapter…" }
    if !connected && other == nil { return "Waiting for the mic’s USB-C cable…" }
    return nil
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

/// What Test the Buttons says while buttons are left to press, or nil while the offer to install
/// or a flash speaks instead. Only sure signs tell the firmware: Tinktone data on the line-out or
/// an answer on the settings port, or the mic disk of Teenage Engineering's firmware. Silence
/// could be either, so it asks for the mic's USB-C cable.
func buttonStepLine(
  left: [String], heard: Bool, connected: Bool, other: OtherFirmware?, flash: MicFlash.State
) -> String? {
  // The mic disk is gone while the mic is on its boot drive, so a running flash comes first.
  guard flashOffered(flash) else { return nil }
  if heard || connected { return "Now press " + ListFormatter.localizedString(byJoining: left) + "." }
  if other != nil { return nil }
  return "Plug the mic’s USB-C cable into your Mac so Tinktone can check its firmware."
}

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

/// The label of the button that goes on, as wide on the last step as on the others: macOS keeps
/// the width of a focused button's ring when the button changes its own.
struct ForwardLabel: View {
  let done: Bool
  var body: some View {
    Text("Continue").hidden().overlay { Text(done ? "Finish" : "Continue").fixedSize() }
  }
}

/// Redraws its content on every change of the level or the handle, so the rest of the guide
/// doesn’t.
struct LevelReader<Content: View>: View {
  @ObservedObject var model: Controller
  @ObservedObject private var input: InputLevel
  private let content: (Double, Bool, Int) -> Content
  init(model: Controller, @ViewBuilder content: @escaping (Double, Bool, Int) -> Content) {
    self.model = model
    input = model.inputLevel
    self.content = content
  }
  var body: some View { content(input.value, model.handleHeld, model.handlePosition) }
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
    LevelReader(model: model) { level, held, position in
      drawing(held: held, position: position, glow: [.level, .trial].contains(step) ? level : 0)
    }
  }
  private func drawing(held: Bool, position: Int, glow: Double) -> some View {
    var drawing = MicDrawing(
      lit: step == .welcome
        ? Set([setup.welcomeLit].compactMap { $0 })
        : step == .connect ? [.lineOut] : [],
      held: held, squeeze: held ? 1 : 0,
      title: slotTitle(0),
      glow: glow
    )
    // On the button step the drawing follows the mic.
    if step == .buttons, let message = model.micMessage {
      drawing = MicDrawing(live: message, held: held, position: position)
      drawing.glow = glow
    }
    if step == .buttons { drawing.checked = setup.buttons.proved }
    return drawing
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
  private var buttonLine: String? {
    let names: [(MicDrawing.Part, String)] = [(.mode, "Mode"), (.slot, "Slot"), (.execute, "Execute")]
    return buttonStepLine(
      left: names.filter { !setup.buttons.proved.contains($0.0) }.map(\.1),
      heard: model.micMessage != nil, connected: model.micConnected,
      other: model.otherFirmware, flash: model.flashState)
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
    case .buttons: return "Test the Buttons"
    case .language: return "Choose a Language"
    case .accessibility: return "Allow Accessibility"
    case .notifications: return "Allow Notifications"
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
      return "Tinktone listens to the mic to hear your speech and its buttons."
    case .level:
      return "Squeeze the handle and say a few words. Aim for the middle of the meter."
    case .buttons:
      return "Press Mode, Slot and Execute on the mic. No keys are sent."
    case .language: return "Choose the language you speak. If it’s missing, add it with Manage Languages… in the menu."
    case .accessibility:
      return "Tinktone needs Accessibility access to type your dictation and send keys."
    case .notifications:
      return "Tinktone tells you when a firmware update for the mic is ready."
    case .trial: return "Squeeze the handle, say something, and let go."
    case .done:
      return "Tinktone now runs in the menu bar."
    }
  }

  @ViewBuilder private var content: some View {
    switch step {
    case .welcome: EmptyView()
    case .connect:
      numbered(Setup.connectSteps)
      Picker(
        "Input",
        selection: Binding(get: { model.device }, set: { model.set("device_name", $0) })
      ) {
        if !model.devices.contains(model.device) {
          Text(model.device + " (offline)").tag(model.device)
        }
        ForEach(model.devices, id: \.self) { Text($0).tag($0) }
      }.frame(maxWidth: 300)
      StatusLine(done: setup.connectWaitsFor == nil, text: setup.connectWaitsFor ?? "Connected")
    case .microphone:
      if model.mic {
        StatusLine(done: true, text: "Microphone access allowed")
      } else {
        Button(
          AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
            ? "Allow Microphone…" : "Open System Settings…", action: setup.allowMicrophone)
      }
    case .level:
      LevelReader(model: model) { level, _, _ in LevelMeter(level: level) }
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
    case .buttons:
      if setup.buttons.passed {
        StatusLine(done: true, text: "All three buttons work")
      } else if let text = listening ?? buttonLine {
        StatusLine(done: false, text: text)
      }
      MicFlashControls(model: model)
    case .language:
      LanguageControls(model: model)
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
    case .notifications:
      switch model.notifications {
      case .notAsked:
        Text("Continue asks macOS to allow them. You can turn them off in Settings → General.")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      case .allowed:
        StatusLine(done: true, text: "Notifications allowed")
      case .denied:
        StatusLine(done: false, text: "Notifications are off in System Settings")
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
        Image(nsImage: MicSymbol.filled.image(nil) ?? NSImage())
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
        if step.skippable && !setup.isComplete(step) {
          Button("Skip", action: setup.forward)
        }
        Button(action: setup.forward) { ForwardLabel(done: step == .done) }
          .keyboardShortcut(.defaultAction)
          .disabled(!setup.isComplete(step))
      }.controlSize(.large).padding(20)
    }
    .frame(width: 720, height: 480)
    .animation(motion, value: step)
  }
}
