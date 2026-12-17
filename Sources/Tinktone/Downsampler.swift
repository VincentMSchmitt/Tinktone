import Accelerate

/// Turns the 48 kHz input into the 16 kHz that dictation uses. It low-passes first, so the
/// pilot and the data of the Tinktone firmware (9–19.5 kHz) don't fold down into the voice.
struct Downsampler {
  static let factor = 3
  /// A windowed sinc (Blackman), cut off at 8.2 kHz: the voice, which the firmware low-passes
  /// at 7 kHz, passes unchanged, and everything from 9 kHz up is at least 75 dB down.
  static let filter: [Float] = {
    let length = 241
    let cutoff = 8200.0 / 48000
    let middle = Double(length - 1) / 2
    let taps = (0..<length).map { i -> Double in
      let t = Double(i) - middle
      let sinc = t == 0 ? 2 * cutoff : sin(2 * Double.pi * cutoff * t) / (Double.pi * t)
      let phase = 2 * Double.pi * Double(i) / Double(length - 1)
      return sinc * (0.42 - 0.5 * cos(phase) + 0.08 * cos(2 * phase))
    }
    let sum = taps.reduce(0, +)
    return taps.map { Float($0 / sum) }
  }()

  private var pending = [Float]()

  /// The 16 kHz samples for the next 48 kHz `samples`. The filter delays them by 2.5 ms.
  mutating func process(_ samples: [Int16]) -> [Int16] {
    pending += samples.map(Float.init)
    let length = Self.filter.count
    guard pending.count >= length else { return [] }
    let count = (pending.count - length) / Self.factor + 1
    var output = [Float](repeating: 0, count: count)
    vDSP_desamp(
      pending, vDSP_Stride(Self.factor), Self.filter, &output, vDSP_Length(count),
      vDSP_Length(length))
    pending.removeFirst(count * Self.factor)
    return output.map { Int16(max(-32768, min(32767, $0.rounded()))) }
  }
}
