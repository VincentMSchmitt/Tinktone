import AppKit

enum ListeningState: String, CaseIterable {
  case starting = "Starting…"
  case paused = "Paused"
  case connecting = "Connecting…"
  case listening = "Listening"
  case unavailable = "Input unavailable"
  case failure = "Connection failed"
  case format = "Unsupported audio format"
  case microphone = "Microphone access required"
  case accessibility = "Accessibility access required"
  case recognition = "Speech recognition access required"
  case configuration = "Cannot read config.json"

  var color: NSColor {
    switch self {
    case .listening: return .systemGreen
    case .starting, .connecting: return .systemOrange
    default: return .systemRed
    }
  }
  var permission: String? {
    switch self {
    case .microphone: return "Microphone"
    case .accessibility: return "Accessibility"
    case .recognition: return "SpeechRecognition"
    default: return nil
    }
  }
}

final class DictationAlert {
  static let files: [URL] = {
    let directory = URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true)
    return
      ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))
      ?? [])
      .filter { ["aiff", "aif", "wav", "caf", "m4a"].contains($0.pathExtension.lowercased()) }
      .sorted {
        $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
      }
  }()
  static let names = files.map { $0.deletingPathExtension().lastPathComponent }
  private var playing: NSSound?
  static func sound(_ name: String) -> NSSound? {
    guard let index = names.firstIndex(of: name) else { return nil }
    return NSSound(contentsOf: files[index], byReference: true)
  }
  func play(_ name: String) {
    playing?.stop()
    playing = Self.sound(name)
    playing?.play()
  }
  static func shouldConfirm(action: String, text: String?, posted: Bool) -> Bool {
    posted && action == "transcript"
      && !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
}
