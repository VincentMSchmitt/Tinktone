import Foundation
import Testing

@testable import Tinktone

func sine(_ frequency: Double, amplitude: Double = 10000, seconds: Double = 0.5) -> [Int16] {
  (0..<Int(48000 * seconds)).map { Int16(amplitude * sin(2 * Double.pi * frequency * Double($0) / 48000)) }
}

func rms(_ samples: some Collection<Int16>) -> Double {
  (samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
}

@Suite struct DownsamplerTests {
  /// The output's level relative to the input's, in dB, after the filter has settled.
  func gain(_ frequency: Double) -> Double {
    var downsampler = Downsampler()
    let input = sine(frequency)
    let output = downsampler.process(input)
    return 20 * log10(max(rms(output.dropFirst(200)), 1e-9) / rms(input))
  }

  @Test(arguments: [1261.0, 1500, 3900, 7153])
  func tonesPass(frequency: Double) {
    #expect(abs(gain(frequency)) < 0.5)
  }

  @Test(arguments: [15000.0, 16000, 18000])
  func dataAndPilotAreRemoved(frequency: Double) {
    #expect(gain(frequency) < -70)
  }

  @Test func outputIsAThirdAsLong() {
    var downsampler = Downsampler()
    let output = downsampler.process(sine(1000, seconds: 1))
    #expect(abs(output.count - 16000) <= Downsampler.filter.count / 3)
  }

  @Test func chunksGiveTheSameOutputAsOneBlock() {
    let input = sine(1500, seconds: 0.2).enumerated().map { $0.element &+ Int16($0.offset % 7) }
    var whole = Downsampler()
    let expected = whole.process(input)
    var chunked = Downsampler()
    var output = [Int16]()
    var at = 0
    for size in [1, 2, 500, 1000, 37, 4096] + Array(repeating: 1500, count: 10) where at < input.count {
      output += chunked.process(Array(input[at..<min(at + size, input.count)]))
      at += size
    }
    #expect(output == expected)
  }

  @Test func firmwareDataFiresNoTone() throws {
    let fixture = try DataFixture()
    var downsampler = Downsampler()
    var detector = Detector([:])
    var hits = [Int]()
    let samples = downsampler.process(fixture.samples)
    for start in stride(from: 0, to: samples.count - 800, by: 800) {
      if let hit = detector.process(Array(samples[start..<start + 800])).0 { hits.append(hit) }
    }
    #expect(hits.isEmpty)
  }
}
