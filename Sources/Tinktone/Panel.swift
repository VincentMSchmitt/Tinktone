import AVFoundation
import Speech
import SwiftUI
import UniformTypeIdentifiers

/// Opens a Privacy & Security pane of System Settings, such as "Microphone".
func openPrivacySettings(_ name: String) {
  NSWorkspace.shared.open(
    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + name)!)
}

/// Asks for a whisper.cpp model file and saves its path.
func chooseModelFile(_ model: Controller) {
  let panel = NSOpenPanel()
  if panel.runModal() == .OK, let url = panel.url {
    model.set("stt_model", url.path)
  }
}

/// The 15-segment input level meter.
struct LevelMeter: View {
  let level: Double
  var body: some View {
    HStack(spacing: 10) {
      ForEach(0..<InputMeter.count, id: \.self) { i in
        Capsule().fill(
          i < Int((level * Double(InputMeter.count)).rounded())
            ? Color.primary.opacity(0.85) : Color.secondary.opacity(0.25)
        )
        .frame(width: 7, height: 15)
      }
    }.accessibilityElement(children: .ignore)
      .accessibilityLabel("Input level").accessibilityValue(
        level.formatted(.percent.precision(.fractionLength(0))))
  }
}

struct Panel: View {
  @ObservedObject var model: Controller
  enum Pane { case audio, privacy, general }
  var pane: Pane = .audio
  func field<T>(_ key: String, _ fallback: T) -> Binding<T> {
    Binding(get: { model.config[key] as? T ?? fallback }, set: { model.set(key, $0) })
  }
  func chooseExcludedApp() {
    let panel = NSOpenPanel()
    panel.title = "Choose an app to exclude"
    panel.prompt = "Exclude App"
    panel.allowedContentTypes = [.application]
    panel.allowsOtherFileTypes = false
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url { model.exclude(url: url) }
  }
  func privacy(_ name: String) { openPrivacySettings(name) }
  func permission(_ name: String, _ ok: Bool, _ action: @escaping () -> Void) -> some View {
    HStack {
      Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(
        ok ? Color.green : Color.secondary)
      Text(name)
      Spacer()
      if ok {
        Text("Allowed").foregroundStyle(.secondary)
      } else {
        Button("Allow…", action: action)
      }
    }
  }
  var permissions: some View {
    Section("Permissions") {
      permission("Microphone", model.mic) {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
          AVCaptureDevice.requestAccess(for: .audio) { _ in }
        } else {
          privacy("Microphone")
        }
      }
      permission("Accessibility", model.access) {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        privacy("Accessibility")
      }
      if model.backend == "apple" {
        permission("Speech Recognition", model.speech) {
          if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            SFSpeechRecognizer.requestAuthorization { _ in }
          } else {
            privacy("SpeechRecognition")
          }
        }
      }
    }
  }
  var hardware: some View {
    Section("Mic · EP-2350") {
      HStack {
        Text(model.mounted ? "TINGDISK connected" : "Connect USB-C to load tones")
        Spacer()
        Button("Load Tones…") { model.confirm = true }.disabled(!model.mounted)
      }
      HStack {
        Text(
          model.verifying ? "Press the Execute button now" : "After restarting the mic, test a tone"
        )
        Spacer()
        Button(model.verifying ? "Cancel" : "Test Button") { model.verifying.toggle() }.disabled(
          (model.capture == nil && !model.verifying) || model.heardTone != nil)
      }
    }
  }
  var service: some View {
    Section {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "mic.fill").font(.system(size: 16, weight: .medium))
          .foregroundStyle(.white).frame(width: 28, height: 28)
          .background(Color(nsColor: .systemBlue), in: RoundedRectangle(cornerRadius: 7))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text("Listen for speech and buttons").fontWeight(.medium)
          Text("Dictate text and send keyboard shortcuts with your mic.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        Toggle("Listen for speech and buttons", isOn: field("enabled", true)).labelsHidden()
      }
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          if model.enabled { Text(model.device).lineLimit(1).truncationMode(.middle) }
          HStack(spacing: 6) {
            Circle().fill(Color(nsColor: model.status.color)).frame(width: 9, height: 9)
            Text(model.status.rawValue).foregroundStyle(.secondary)
          }
        }
        Spacer()
        if model.enabled, let pane = model.status.permission {
          Button("Open Settings…") {
            if model.status == .microphone
              && AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
            {
              AVCaptureDevice.requestAccess(for: .audio) { _ in }
            } else if model.status == .recognition
              && SFSpeechRecognizer.authorizationStatus() == .notDetermined
            {
              SFSpeechRecognizer.requestAuthorization { _ in }
            } else {
              privacy(pane)
            }
          }
        }
        if model.enabled {
          Button("Reconnect Audio") { model.restart() }
            .help("Reconnect to the selected audio input")
        }
      }
    }
  }
  var body: some View {
    Group {
      if pane == .audio {
        Form {
          service
          Section("Audio") {
            HStack(spacing: 10) {
              Text("Alert sound")
              Spacer()
              Picker("Alert sound", selection: field("alert_sound", model.soundName)) {
                Text("None").tag("")
                Divider()
                ForEach(DictationAlert.names, id: \.self) { name in Text(name).tag(name) }
              }.labelsHidden().fixedSize().help("Plays after dictation is sent")
              Button {
                model.alert.play(model.soundName)
              } label: {
                Image(systemName: "play.circle").font(.system(size: 16)).foregroundStyle(.secondary)
              }.buttonStyle(.plain).disabled(model.soundName.isEmpty).accessibilityLabel(
                "Preview alert sound"
              ).help("Preview alert sound")
            }
            Picker("Audio input", selection: field("device_name", model.device)) {
              if !model.devices.contains(model.device) {
                Text(model.device + " (offline)").tag(model.device)
              }
              ForEach(model.devices, id: \.self) { Text($0).tag($0) }
            }
            LabeledContent("Input volume") {
              HStack(spacing: 5) {
                Image(systemName: "mic.fill").imageScale(.small)
                Slider(
                  value: Binding(get: { model.gain }, set: model.setGain), in: 0...1,
                  onEditingChanged: { model.adjustingGain = $0 }
                )
                .labelsHidden().accessibilityLabel("Input volume")
                .tint(.secondary)
                .overlay(alignment: .center) {
                  HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { tick in
                      if tick > 0 { Spacer() }
                      Circle().fill(Color.secondary.opacity(0.55)).frame(width: 2, height: 2)
                    }
                  }.padding(.horizontal, 10).offset(y: 8).allowsHitTesting(false)
                    .accessibilityHidden(
                      true)
                }
                Image(systemName: "mic.fill").imageScale(.large)
              }.foregroundStyle(.secondary).frame(width: 280)
                .disabled(!model.adjustable)
                .help(
                  model.adjustable
                    ? "Adjust the selected microphone’s system input volume"
                    : "Input volume unavailable for this device")
            }
            LabeledContent("Input level") {
              LevelMeter(level: model.level).padding(.trailing, 4)
            }
          }
          Section("Transcription") {
            Picker("Engine", selection: field("stt_backend", model.backend)) {
              Text("Apple Speech").tag("apple")
              Text("MacWhisper").tag("macwhisper")
              Text("whisper.cpp").tag("whisper-cpp")
              Text("OpenAI Whisper").tag("openai-whisper")
              Text("Custom command").tag("custom")
            }
            if model.backend == "apple" {
              Picker("Language", selection: field("speech_locale", Locale.current.identifier)) {
                ForEach(
                  Array(
                    Set(
                      SFSpeechRecognizer.supportedLocales().map { $0.identifier } + [
                        Locale.current.identifier
                      ])
                  ).sorted(), id: \.self
                ) { Text(Locale.current.localizedString(forIdentifier: $0) ?? $0).tag($0) }
              }
            } else if model.backend == "custom" {
              Button("Reveal config.json to edit stt_command") {
                NSWorkspace.shared.activateFileViewerSelecting([configURL])
              }
            } else {
              TextField("Model", text: field("stt_model", ""))
              if model.backend == "whisper-cpp" {
                Button("Choose model file…") { chooseModelFile(model) }
              }
            }
          }

        }.formStyle(.grouped).toggleStyle(.switch)
      } else if pane == .privacy {
        Form {
          Section("Typing") {
            VStack(alignment: .leading, spacing: 9) {
              HStack {
                VStack(alignment: .leading, spacing: 3) {
                  Text("Apps That Can’t Receive Dictation")
                  Text(
                    "Dictation and button shortcuts won’t be sent to these apps. Drag apps here or use +."
                  )
                  .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                  chooseExcludedApp()
                } label: {
                  Image(systemName: "plus").frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless).accessibilityLabel("Add app to excluded list").help(
                  "Add app")
              }
              if model.excludedIDs.isEmpty {
                Text("No apps excluded").frame(maxWidth: .infinity, alignment: .center)
                  .foregroundStyle(.secondary).padding(.vertical, 10)
              } else {
                ForEach(model.excludedApplications) { app in
                  HStack(spacing: 9) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable()
                      .frame(
                        width: 20, height: 20)
                    Text(app.name)
                    Spacer()
                    Button {
                      model.include(app.id)
                    } label: {
                      Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("Allow " + app.name)
                  }
                  if app.id != model.excludedApplications.last?.id {
                    Divider()
                  }
                }
              }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
              guard let provider = providers.first else { return false }
              _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { _ = model.exclude(url: url) }
              }
              return true
            }
          }
          hardware
          permissions
        }.formStyle(.grouped).toggleStyle(.switch)
      } else {
        Form {
          Section("General") {
            Toggle("Start at login", isOn: Binding(get: { model.login }, set: model.toggleLogin))
            Toggle("Log dictations and actions to disk", isOn: field("log_activity", false))
            Button("Open Configuration Folder") { NSWorkspace.shared.open(folder) }
            Button("Show Setup Guide…") { model.showSetup?() }
          }
        }.formStyle(.grouped).toggleStyle(.switch)
      }
    }.confirmationDialog(
      "Back up and replace the mic's configuration and four tone files?", isPresented: $model.confirm
    ) { Button("Back up and install") { model.installTones() } }
  }
}
