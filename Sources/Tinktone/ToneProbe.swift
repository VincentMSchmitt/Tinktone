import Foundation

/// A diagnostic estimate for one mono 16 kHz audio block.
struct ToneProbe {
  let rms: Double
  let frequency: Double?
  let purity: Double

  static func measure(_ block: [Int16]) -> ToneProbe {
    guard !block.isEmpty else { return ToneProbe(rms: 0, frequency: nil, purity: 0) }
    let samples = block.map(Double.init)
    let mean = samples.reduce(0, +) / Double(samples.count)
    let centered = samples.map { $0 - mean }
    let energy = centered.reduce(0) { $0 + $1 * $1 }
    let rms = sqrt(energy / Double(samples.count))
    guard rms > 0 else { return ToneProbe(rms: 0, frequency: nil, purity: 0) }

    var size = 1
    while size < samples.count { size <<= 1 }
    var real = [Double](repeating: 0, count: size)
    var imaginary = [Double](repeating: 0, count: size)
    let denominator = Double(max(1, samples.count - 1))
    for index in samples.indices {
      let window = 0.5 - 0.5 * cos(2 * Double.pi * Double(index) / denominator)
      real[index] = centered[index] * window
    }
    fft(real: &real, imaginary: &imaginary)

    let binWidth = 16000.0 / Double(size)
    let lower = max(1, Int(ceil(100 / binWidth)))
    let upper = min(size / 2 - 1, Int(floor(7900 / binWidth)))
    guard lower <= upper else { return ToneProbe(rms: rms, frequency: nil, purity: 0) }
    let powers = (0..<size / 2).map { real[$0] * real[$0] + imaginary[$0] * imaginary[$0] }
    guard let peak = (lower...upper).max(by: { powers[$0] < powers[$1] }) else {
      return ToneProbe(rms: rms, frequency: nil, purity: 0)
    }

    let left = log(max(powers[peak - 1], 1e-30))
    let center = log(max(powers[peak], 1e-30))
    let right = log(max(powers[peak + 1], 1e-30))
    let curvature = left - 2 * center + right
    let offset = abs(curvature) > 1e-12 ? 0.5 * (left - right) / curvature : 0
    let frequency = (Double(peak) + offset) * binWidth
    let purity = sinusoidPurity(centered, frequency: frequency)
    return ToneProbe(rms: rms, frequency: purity >= 0.35 ? frequency : nil, purity: purity)
  }

  private static func sinusoidPurity(_ samples: [Double], frequency: Double) -> Double {
    var cc = 0.0, ss = 0.0, cs = 0.0, xc = 0.0, xs = 0.0, energy = 0.0
    for (index, sample) in samples.enumerated() {
      let phase = 2 * Double.pi * frequency * Double(index) / 16000
      let c = cos(phase), s = sin(phase)
      cc += c * c
      ss += s * s
      cs += c * s
      xc += sample * c
      xs += sample * s
      energy += sample * sample
    }
    let determinant = cc * ss - cs * cs
    guard energy > 0, determinant > 0 else { return 0 }
    let explained = (ss * xc * xc - 2 * cs * xc * xs + cc * xs * xs) / determinant
    return min(1, max(0, explained / energy))
  }

  private static func fft(real: inout [Double], imaginary: inout [Double]) {
    let count = real.count
    var reversed = 0
    for index in 1..<count {
      var bit = count >> 1
      while reversed & bit != 0 { reversed ^= bit; bit >>= 1 }
      reversed ^= bit
      if index < reversed {
        real.swapAt(index, reversed)
        imaginary.swapAt(index, reversed)
      }
    }

    var length = 2
    while length <= count {
      let angle = -2 * Double.pi / Double(length)
      let stepReal = cos(angle), stepImaginary = sin(angle)
      for start in stride(from: 0, to: count, by: length) {
        var twiddleReal = 1.0, twiddleImaginary = 0.0
        for offset in 0..<length / 2 {
          let even = start + offset, odd = even + length / 2
          let oddReal = real[odd] * twiddleReal - imaginary[odd] * twiddleImaginary
          let oddImaginary = real[odd] * twiddleImaginary + imaginary[odd] * twiddleReal
          real[odd] = real[even] - oddReal
          imaginary[odd] = imaginary[even] - oddImaginary
          real[even] += oddReal
          imaginary[even] += oddImaginary
          (twiddleReal, twiddleImaginary) = (
            twiddleReal * stepReal - twiddleImaginary * stepImaginary,
            twiddleReal * stepImaginary + twiddleImaginary * stepReal)
        }
      }
      length <<= 1
    }
  }
}
