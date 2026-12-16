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

/// The slot (0–15) for a mode (1–4) and a slot in it (1–4); nil in mode off.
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

/// Finds stretches of speech in the 16 kHz input and turns them into speech events.
struct Detector {
  let config: Config
  private(set) var isSpeaking = false
  private var preRoll = [Int16]()
  private var quietSamples = 0
  private var activeSamples = 0
  private var elapsedSamples = 0
  init(_ settings: Config) {
    config = settings
  }
  func number(_ key: String, _ fallback: Double) -> Double { config[key] as? Double ?? fallback }
  /// The speech events for a block, and its RMS.
  mutating func process(_ block: [Int16]) -> ([SpeechEvent], Double) {
    guard !block.isEmpty else { return ([], 0) }
    let energy = block.reduce(0.0) { $0 + Double($1) * Double($1) }
    let rms = sqrt(energy / Double(block.count))
    // Keep at most 250 ms before onset.
    let starting = !isSpeaking && rms >= number("vad_rms_start", 800)
    if !isSpeaking && !starting {
      preRoll += block
      if preRoll.count > 4000 { preRoll.removeFirst(preRoll.count - 4000) }
      return ([], rms)
    }

    var events = [SpeechEvent]()
    if starting {
      isSpeaking = true
      events.append(.start(preRoll + block))
      preRoll.removeAll(keepingCapacity: true)
    } else {
      events.append(.audio(block))
    }

    // Only voiced samples qualify a dictation. Elapsed time includes pauses
    // from onset onward, so silence can't extend a stream indefinitely.
    elapsedSamples += block.count
    if starting || rms >= number("vad_rms_end", 500) {
      activeSamples += block.count
      quietSamples = 0
    } else {
      quietSamples += block.count
    }
    if Double(elapsedSamples) >= 16 * number("max_utterance_ms", 30000)
      || Double(quietSamples) >= 16 * number("vad_hangover_ms", 800)
    {
      events.append(Double(activeSamples) >= 16 * number("min_utterance_ms", 400) ? .finish : .discard)
      isSpeaking = false
      quietSamples = 0
      activeSamples = 0
      elapsedSamples = 0
    }
    return (events, rms)
  }
}
