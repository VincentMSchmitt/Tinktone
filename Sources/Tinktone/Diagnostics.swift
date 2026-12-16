import Foundation

/// Notes what happens around each squeeze of the handle, to find out why a dictation fails: the
/// pilot coming and going, the firmware's messages, and for each dictation how it went.
struct DictationDiagnostics {
  private var pilot = false
  private var held = false
  private var blocks = 0
  private var voicedBlocks = 0
  private var gaps = 0
  private var voice = [Double]()
  private var pilotLevels = [Double]()
  private var noiseMax = 0.0
  private var notes = [String]()

  mutating func pilot(_ on: Bool, level: Double, noise: Double) {
    guard on != pilot else { return }
    pilot = on
    notes.append("pilot " + (on ? "on" : "off") + ": pilot \(Int(level)), noise \(Int(noise))")
  }

  mutating func message(_ message: MicMessage) {
    let what: String
    switch message.kind {
    case .state: what = "state"
    case .press, .release:
      let control = ["Mode", "Slot", "Execute"][Int(message.control?.rawValue ?? 0)]
      what = (message.kind == .press ? "press " : "release ") + control
    }
    notes.append(
      "message: \(what) in mode \(message.mode), slot \(message.slot); handle "
        + (message.held ? "held" : "released")
        + "; position \(message.position); knob \(message.knob)")
  }

  /// One 50 ms block at 16 kHz: its speech events, RMS, and the pilot when it was processed.
  mutating func block(
    _ events: [SpeechEvent], rms: Double, held: Bool, pilotLevel: Double, noise: Double,
    voiceMin: Double
  ) {
    for event in events {
      switch event {
      case .start:
        blocks = 0
        voicedBlocks = 0
        gaps = 0
        voice = []
        pilotLevels = []
        noiseMax = 0
        self.held = true
        record(rms: rms, held: held, pilotLevel: pilotLevel, noise: noise, voiceMin: voiceMin)
      case .audio:
        record(rms: rms, held: held, pilotLevel: pilotLevel, noise: noise, voiceMin: voiceMin)
      case .finish, .discard:
        let typed: Bool
        if case .finish = event { typed = true } else { typed = false }
        notes.append(summary(typed: typed, endedHeld: held))
      }
    }
  }

  private mutating func record(
    rms: Double, held: Bool, pilotLevel: Double, noise: Double, voiceMin: Double
  ) {
    blocks += 1
    if rms >= voiceMin { voicedBlocks += 1 }
    // A gap is the pilot missing and coming back within the same dictation.
    if !self.held && held { gaps += 1 }
    self.held = held
    voice.append(rms)
    pilotLevels.append(pilotLevel)
    noiseMax = max(noiseMax, noise)
  }

  private func summary(typed: Bool, endedHeld: Bool) -> String {
    func seconds(_ blocks: Int) -> String { String(format: "%.2f s", Double(blocks) * 0.05) }
    func median(_ values: [Double]) -> Int { values.isEmpty ? 0 : Int(values.sorted()[values.count / 2]) }
    return "dictation " + (typed ? "typed" : "dropped") + ": " + seconds(blocks) + " long, "
      + seconds(voicedBlocks) + " voiced; voice RMS median \(median(voice)), peak \(Int(voice.max() ?? 0)); "
      + "pilot lowest \(Int(pilotLevels.min() ?? 0)), median \(median(pilotLevels)); "
      + "noise highest \(Int(noiseMax)); \(gaps) pilot gaps; ended "
      + (endedHeld ? "at the 30 s limit" : "because the handle was released")
  }

  /// The notes since the last call.
  mutating func take() -> [String] {
    defer { notes = [] }
    return notes
  }
}

/// Appends the diagnostics to ~/Library/Logs/Tinktone-diagnostics.log.
enum DiagnosticLog {
  static let url = home.appendingPathComponent("Library/Logs/Tinktone-diagnostics.log")
  static func write(_ lines: [String]) {
    guard !lines.isEmpty else { return }
    let stamp = ISO8601DateFormatter.string(
      from: Date(), timeZone: .current,
      formatOptions: [.withFullDate, .withFullTime, .withFractionalSeconds])
    let text = lines.map { stamp + "  " + $0 + "\n" }.joined()
    if !fm.fileExists(atPath: url.path) { try? Data().write(to: url) }
    guard let log = try? FileHandle(forWritingTo: url) else { return }
    defer { try? log.close() }
    _ = try? log.seekToEnd()
    try? log.write(contentsOf: Data(text.utf8))
  }
}
