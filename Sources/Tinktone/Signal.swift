import Foundation

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let folder = home.appendingPathComponent(".tinktone")
let configURL = folder.appendingPathComponent("config.json")
let defaults = ["enter", "escape", "ctrl_c", "shift_tab", "up", "down", "noop", "noop"]
let frequencies = [1500, 2300, 3100, 3900, 2751, 4218, 5685, 7153]
typealias Config = [String: Any]

/// The slot the detector reports for a tone played with no mode LED lit. It fires no action, so
/// with no mode LED the mic's buttons are off while dictation goes on.
let buttonsOff = 8
/// With no mode LED the mic plays the tone files unchanged. They sit three semitones below
/// mode A, and the presets for mode LEDs 1–4 raise them to mode A and mode B.
let buttonsOffRatio = pow(2, -3.0 / 12)

/// How a slot (0–7) is shown: its mode and its place in the mode, such as "Mode B · Slot 1".
func slotTitle(_ slot: Int) -> String {
  if slot == buttonsOff { return "Buttons off" }
  return "Mode " + (slot < 4 ? "A" : "B") + " · Slot " + String(slot % 4 + 1)
}

/// What the button test shows for a tone it heard.
func testResult(_ slot: Int) -> String {
  slot == buttonsOff ? "Buttons off · no mode LED" : "Verified " + slotTitle(slot)
}

enum SpeechEvent {
  case start([Int16])
  case audio([Int16])
  case finish
  case discard
}

struct Detector {
  let config: Config
  let coefficients: [Double]
  var cooldown = 0, last: Int?
  /// Blocks in a row without the held tone (`last`); the tone counts as released after
  /// `tone_release_ms` of them.
  private var absent = 0
  private(set) var isSpeaking = false
  /// Whether the mic's handle is held. The mic passes audio only then; released, the input
  /// carries just the adapter's own noise, far below even a quiet room heard through the mic.
  private(set) var handleHeld = false
  /// Blocks in a row below `handle_rms_min`; the handle counts as released after
  /// `handle_release_ms` of them.
  private var handleQuiet = 0
  private var preRoll = [Int16]()
  private var quietSamples = 0
  private var activeSamples = 0
  private var elapsedSamples = 0
  init(_ settings: Config) {
    config = settings
    let tones = settings["tones"] as? [String: Double] ?? [:]
    let slots = frequencies.enumerated().map {
      tones[String($0.offset + 1)] ?? Double($0.element)
    }
    let off = slots.prefix(4).map { $0 * buttonsOffRatio }
    coefficients = (slots + off).map { 2 * cos(2 * Double.pi * $0 / 16000) }
  }
  func number(_ key: String, _ fallback: Double) -> Double { config[key] as? Double ?? fallback }
  mutating func process(_ block: [Int16]) -> (Int?, [SpeechEvent], Double) {
    guard !block.isEmpty else { return (nil, [], 0) }
    let energy = block.reduce(0.0) { $0 + Double($1) * Double($1) }
    let rms = sqrt(energy / Double(block.count))
    if rms >= number("handle_rms_min", 10) {
      handleQuiet = 0
      handleHeld = true
    } else {
      handleQuiet += 1
      if Double(handleQuiet * 50) >= number("handle_release_ms", 300) { handleHeld = false }
    }
    var tone = false
    var slot: Int?
    let waiting = cooldown > 0
    cooldown = max(0, cooldown - 1)
    // A new tone needs `tone_rms_min`. A held tone is followed down to half of it, so a quiet
    // block in the middle of a tone neither ends it nor leaks into the dictation.
    let minimum = number("tone_rms_min", 1000)
    var held = false
    if rms >= minimum || (last != nil && rms >= minimum / 2) {
      let powers = coefficients.map { c -> Double in
        var a = 0.0
        var b = 0.0
        for sample in block {
          let next = Double(sample) + c * a - b
          b = a
          a = next
        }
        return a * a + b * b - c * a * b
      }
      let i = powers.indices.max { powers[$0] < powers[$1] }!
      tone =
        powers[i] >= number("tone_dominance_min", 0.9) * powers.reduce(0, +)
        && powers[i] >= number("tone_tonality_min", 0.5) * energy * Double(block.count) / 2
      if tone && i == last {
        held = true
      } else if tone && rms >= minimum && !waiting && last != i {
        held = true
        last = i
        slot = i < frequencies.count ? i : buttonsOff
        cooldown = max(1, Int(number("tone_debounce_ms", 300) / 50))
      }
    }
    absent = held ? 0 : absent + 1
    if Double(absent * 50) >= number("tone_release_ms", 150) { last = nil }
    // Keep at most 250 ms before onset. Tone samples are zeroed before entering the
    // pre-roll so a button press cannot leak into a later speech event.
    let clean = tone ? [Int16](repeating: 0, count: block.count) : block
    let starting = !isSpeaking && !tone && rms >= number("vad_rms_start", 800)
    if !isSpeaking && !starting {
      preRoll += clean
      if preRoll.count > 4000 { preRoll.removeFirst(preRoll.count - 4000) }
      return (slot, [], rms)
    }

    var events = [SpeechEvent]()
    if starting {
      isSpeaking = true
      events.append(.start(preRoll + clean))
      preRoll.removeAll(keepingCapacity: true)
    } else {
      events.append(.audio(clean))
    }

    // Only voiced samples qualify a dictation. Elapsed time includes pauses
    // from onset onward, so silence can't extend a stream indefinitely.
    elapsedSamples += block.count
    if starting || (!tone && rms >= number("vad_rms_end", 500)) {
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
    return (slot, events, rms)
  }
}
