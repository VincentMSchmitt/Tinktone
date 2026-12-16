import Foundation
import Testing

@testable import Tinktone

@Suite struct ToneProbeTests {
  private func tone(_ frequency: Double) -> [Int16] {
    (0..<800).map { Int16(12000 * sin(2 * Double.pi * frequency * Double($0) / 16000)) }
  }

  @Test(arguments: [1500.0, 2751.0])
  func estimatesOnAndOffBinSines(frequency: Double) throws {
    let result = ToneProbe.measure(tone(frequency))
    #expect(result.rms > 8000)
    #expect(abs(try #require(result.frequency) - frequency) < 10)
    #expect(result.purity > 0.9)
  }

  @Test func silenceHasNoFrequency() {
    let result = ToneProbe.measure([Int16](repeating: 0, count: 800))
    #expect(result.rms == 0)
    #expect(result.frequency == nil)
    #expect(result.purity == 0)
  }

  @Test func broadbandNoiseIsRejected() {
    var state: UInt32 = 0x12345678
    let noise = (0..<800).map { _ -> Int16 in
      state = 1664525 &* state &+ 1013904223
      return Int16(bitPattern: UInt16(truncatingIfNeeded: state >> 16))
    }
    let result = ToneProbe.measure(noise)
    #expect(result.rms > 0)
    #expect(result.frequency == nil)
    #expect(result.purity < 0.35)
  }
}
