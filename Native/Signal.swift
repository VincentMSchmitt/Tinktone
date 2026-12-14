import Foundation

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let folder = home.appendingPathComponent(".tink-agent")
let configURL = folder.appendingPathComponent("config.json")
let defaults = ["enter", "escape", "ctrl_c", "shift_tab", "up", "down", "noop", "noop"]
let frequencies = [1500, 2300, 3100, 3900, 2751, 4218, 5685, 7153]
typealias Config = [String: Any]

struct Detector {
  let config: Config
  let coefficients: [Double]
  var cooldown = 0, last: Int?, quiet = 0
  var speech = [Int16]()
  init(_ settings: Config) {
    config = settings
    let tones = settings["tones"] as? [String: Double] ?? [:]
    coefficients = frequencies.enumerated().map {
      2 * cos(2 * Double.pi * (tones[String($0.offset + 1)] ?? Double($0.element)) / 16000)
    }
  }
  func number(_ key: String, _ fallback: Double) -> Double { config[key] as? Double ?? fallback }
  mutating func process(_ block: [Int16]) -> (Int?, [Int16]?, Double) {
    let energy = block.reduce(0.0) { $0 + Double($1) * Double($1) }
    let rms = sqrt(energy / Double(block.count))
    var tone = false
    var slot: Int?
    let waiting = cooldown > 0
    cooldown = max(0, cooldown - 1)
    if rms < number("tone_rms_min", 1000) {
      last = nil
    } else {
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
      if tone && !waiting && last != i {
        last = i
        slot = i
        cooldown = max(1, Int(number("tone_debounce_ms", 300) / 50))
      }
    }
    if !tone && rms >= (speech.isEmpty ? number("vad_rms_start", 800) : number("vad_rms_end", 500))
    {
      speech += block
      quiet = 0
    } else if !speech.isEmpty {
      quiet += 1
    }
    if !speech.isEmpty
      && (Double(quiet * 50) >= number("vad_hangover_ms", 800)
        || Double(speech.count) >= 16 * number("max_utterance_ms", 30000))
    {
      let result = speech
      speech = []
      quiet = 0
      return (
        slot, Double(result.count) >= 16 * number("min_utterance_ms", 400) ? result : nil, rms
      )
    }
    return (slot, nil, rms)
  }
}

func wav(_ samples: [Int16]) -> Data {
  var data = Data("RIFF".utf8)
  func word<T: FixedWidthInteger>(_ x: T) {
    withUnsafeBytes(of: x.littleEndian) { data.append(contentsOf: $0) }
  }
  word(UInt32(36 + samples.count * 2))
  data.append(contentsOf: "WAVEfmt ".utf8)
  word(UInt32(16))
  word(UInt16(1))
  word(UInt16(1))
  word(UInt32(16000))
  word(UInt32(32000))
  word(UInt16(2))
  word(UInt16(16))
  data.append(contentsOf: "data".utf8)
  word(UInt32(samples.count * 2))
  samples.withUnsafeBytes { data.append(contentsOf: $0) }
  return data
}
