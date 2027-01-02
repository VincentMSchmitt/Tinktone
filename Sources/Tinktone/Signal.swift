import Foundation

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let folder = home.appendingPathComponent(".tinktone")
let configURL = folder.appendingPathComponent("config.json")
typealias Config = [String: Any]

/// The mic has four modes of four slots: slot `i` (0–15) is slot `i % 4 + 1` of mode `i / 4 + 1`.
let modes = 4
let slotsPerMode = 4
/// Each slot's action until the user assigns another. Modes 3 and 4 start empty.
let defaults =
  ["enter", "escape", "ctrl_c", "shift_tab", "up", "down", "noop", "noop"]
  + Array(repeating: "noop", count: 8)

/// The slot (0–15) for a mode (1–4) and a slot in it (1–4); nil for mode 0,
/// which firmware before 0.3.1 sends with no mode LED lit.
func slotIndex(mode: Int, slot: Int) -> Int? {
  guard (1...modes).contains(mode), (1...slotsPerMode).contains(slot) else { return nil }
  return (mode - 1) * slotsPerMode + slot - 1
}

/// How a slot (0–15) is shown: its mode and its place in the mode, such as "Mode 2, slot 1".
func slotTitle(_ slot: Int) -> String {
  "Mode " + String(slot / slotsPerMode + 1) + ", slot " + String(slot % slotsPerMode + 1)
}

enum SpeechEvent {
  case start([Int16])
  case audio([Int16])
  case finish
  case discard
}

/// Turns the 16 kHz input into dictations that follow the handle (ADR 9): one starts when the
/// handle is held and ends when it is released.
struct Detector {
  let config: Config
  /// Whether a dictation is open.
  private(set) var isSpeaking = false
  private var preRoll = [Int16]()
  private var voicedSamples = 0
  private var elapsedSamples = 0
  private var releasedSamples = 0
  init(_ settings: Config) {
    config = settings
  }
  func number(_ key: String, _ fallback: Double) -> Double { config[key] as? Double ?? fallback }
  /// The speech events for a block heard while the handle was `held` or not, and its RMS.
  mutating func process(_ block: [Int16], held: Bool) -> ([SpeechEvent], Double) {
    guard !block.isEmpty else { return ([], 0) }
    let energy = block.reduce(0.0) { $0 + Double($1) * Double($1) }
    let rms = sqrt(energy / Double(block.count))
    guard isSpeaking || held else {
      // Keep at most 250 ms before the handle is held.
      preRoll += block
      if preRoll.count > 4000 { preRoll.removeFirst(preRoll.count - 4000) }
      return ([], rms)
    }

    var events = [SpeechEvent]()
    if isSpeaking {
      events.append(.audio(block))
    } else {
      isSpeaking = true
      events.append(.start(preRoll + block))
      preRoll.removeAll(keepingCapacity: true)
    }
    // Only voiced samples qualify a dictation.
    elapsedSamples += block.count
    if rms >= number("voice_rms_min", 500) { voicedSamples += block.count }
    releasedSamples = held ? 0 : releasedSamples + block.count
    if Double(releasedSamples) >= 16 * number("handle_release_ms", 100)
      || Double(elapsedSamples) >= 16 * number("max_utterance_ms", 30000)
    {
      events.append(Double(voicedSamples) >= 16 * number("min_utterance_ms", 400) ? .finish : .discard)
      isSpeaking = false
      voicedSamples = 0
      elapsedSamples = 0
      releasedSamples = 0
    }
    return (events, rms)
  }
}
