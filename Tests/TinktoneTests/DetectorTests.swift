import AVFoundation
import Foundation
import Testing

@testable import Tinktone

/// Feeds a recorded fixture through a fresh detector in 50 ms blocks and returns
/// the detected slots, numbered from 1.
func replay(_ name: String) throws -> (hits: [Int], clips: [[Int16]]) {
  let url = try #require(
    Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Fixtures"))
  let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
  let block = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 800))
  var detector = Detector([:])
  var hits = [Int]()
  var clips = [[Int16]]()
  while file.framePosition + 800 <= file.length {
    try file.read(into: block, frameCount: 800)
    let channel = try #require(block.int16ChannelData)
    let samples = Array(UnsafeBufferPointer(start: channel[0], count: 800))
    let (hit, events, _) = detector.process(samples)
    if let hit { hits.append(hit + 1) }
    for event in events {
      switch event {
      case .start(let samples), .audio(let samples): clips.append(samples)
      case .finish, .discard: break
      }
    }
  }
  return (hits, clips)
}

let silence = [Int16](repeating: 0, count: 800)

func eventText(_ events: [SpeechEvent]) -> String {
  events.map {
    switch $0 {
    case .start: return "start"
    case .audio: return "audio"
    case .finish: return "finish"
    case .discard: return "discard"
    }
  }.joined(separator: ",")
}

@Suite struct DetectorTests {
  @Test(arguments: [
    (0, "Mode A · Slot 1"), (3, "Mode A · Slot 4"), (4, "Mode B · Slot 1"), (7, "Mode B · Slot 4"),
  ])
  func slotsAreShownByModeAndSlot(slot: Int, title: String) {
    #expect(slotTitle(slot) == title)
  }

  @Test func recordedTonesFireTheFirstFourSlots() throws {
    #expect(try replay("tones").hits.prefix(4) == [1, 2, 3, 4])
  }

  @Test func recordedSpeechFiresNoSlot() throws {
    #expect(try replay("speech").hits.isEmpty)
  }

  @Test func eachSlotFiresOnceWhileItsToneIsHeld() {
    var detector = Detector([:])
    for (slot, f) in frequencies.enumerated() {
      let signal = (0..<800).map { Int16(11000 * sin(2 * Double.pi * Double(f * $0) / 16000)) }
      for i in 0..<18 {
        let (hit, events, _) = detector.process(signal)
        #expect(hit == (i == 0 ? slot : nil))
        #expect(events.isEmpty)
      }
      _ = detector.process(silence)
    }
    #expect(!detector.isSpeaking)
  }

  /// With no mode LED the mic plays the tone files unchanged. Each of those tones is heard once as
  /// "buttons off", fires no slot, and is kept out of the dictation.
  @Test(arguments: [1500.0, 2300, 3100, 3900])
  func buttonsOffTonesFireNoSlot(modeA: Double) {
    var detector = Detector([:])
    let f = modeA * buttonsOffRatio
    let signal = (0..<800).map { Int16(11000 * sin(2 * Double.pi * f * Double($0) / 16000)) }
    for i in 0..<18 {
      let (hit, events, _) = detector.process(signal)
      #expect(hit == (i == 0 ? buttonsOff : nil))
      #expect(events.isEmpty)
    }
    #expect(!detector.isSpeaking)
  }

  /// A 50 ms block of noise at about the given RMS.
  private func hiss(_ rms: Double) -> [Int16] {
    (0..<800).map { i in Int16(i % 2 == 0 ? rms : -rms) }
  }

  @Test func handleCountsAsHeldWhileTheMicPassesItsNoise() {
    var detector = Detector([:])
    _ = detector.process(hiss(2))
    #expect(!detector.handleHeld)
    _ = detector.process(hiss(50))
    #expect(detector.handleHeld)
    // A single quiet block doesn't release it; `handle_release_ms` (300 ms) of them do.
    _ = detector.process(hiss(2))
    #expect(detector.handleHeld)
    for _ in 0..<5 { _ = detector.process(hiss(2)) }
    #expect(!detector.handleHeld)
  }

  private func sine(_ amplitude: Double, _ frequency: Double = 1500) -> [Int16] {
    (0..<800).map { Int16(amplitude * sin(2 * Double.pi * frequency * Double($0) / 16000)) }
  }

  /// A quiet tone can dip just under `tone_rms_min` for one block, as recorded on the mic. It stays
  /// one press, and the quiet block is kept out of the dictation.
  @Test func toneThatDipsBelowTheMinimumFiresOnce() {
    var detector = Detector([:])
    let loud = sine(1600), dip = sine(1350)  // RMS about 1131 and 955
    var hits = [Int]()
    for block in [loud, loud, dip] + Array(repeating: loud, count: 9) {
      let (hit, events, _) = detector.process(block)
      if let hit { hits.append(hit) }
      #expect(events.isEmpty)
    }
    #expect(hits == [0])
    #expect(!detector.isSpeaking)
  }

  /// Two presses of the same slot, with the mic's noise floor between them, are two presses.
  @Test func samePressedTwiceWithAGapFiresTwice() {
    var detector = Detector([:])
    var state: UInt32 = 1
    let noise = (0..<800).map { _ -> Int16 in
      state = 1664525 &* state &+ 1013904223
      return Int16(Int32(state >> 16) % 2000 - 1000)  // RMS about 577, under vad_rms_start
    }
    var hits = [Int]()
    for block in Array(repeating: sine(1600), count: 10) + Array(repeating: noise, count: 4)
      + Array(repeating: sine(1600), count: 10)
    {
      if let hit = detector.process(block).0 { hits.append(hit) }
    }
    #expect(hits == [0, 0])
  }

  @Test func buttonsOffIsShownAsSuch() {
    #expect(slotTitle(buttonsOff) == "Buttons off")
    #expect(testResult(buttonsOff) == "Buttons off · no mode LED")
    #expect(testResult(4) == "Verified Mode B · Slot 1")
  }

  @Test func recordedSpeechProducesStreamingSpeechEvents() throws {
    let result = try replay("speech")
    #expect(result.hits.isEmpty)
    #expect(result.clips.flatMap { $0 }.count > 80000)
  }

  @Test func speechKeepsQuietBlocksAndFinishesAfterConfiguredHangover() {
    var detector = Detector([:])
    let voiced = [Int16](repeating: 2000, count: 800)
    #expect(eventText(detector.process(voiced).1) == "start")
    for _ in 0..<7 { _ = detector.process(voiced) }
    #expect(eventText(detector.process(silence).1) == "audio")
    for _ in 0..<14 { #expect(eventText(detector.process(silence).1) == "audio") }
    #expect(eventText(detector.process(silence).1) == "audio,finish")
    #expect(!detector.isSpeaking)
  }

  @Test func minimumDurationUsesVoicedSamplesPrecisely() {
    var detector = Detector(["min_utterance_ms": 400.0, "vad_hangover_ms": 50.0])
    _ = detector.process([Int16](repeating: 2000, count: 6399))
    #expect(eventText(detector.process([Int16](repeating: 2000, count: 1)).1) == "audio")
    #expect(eventText(detector.process([Int16](repeating: 0, count: 800)).1) == "audio,finish")

    var short = Detector(["min_utterance_ms": 400.0, "vad_hangover_ms": 50.0])
    _ = short.process([Int16](repeating: 2000, count: 6399))
    #expect(eventText(short.process([Int16](repeating: 0, count: 800)).1) == "audio,discard")
  }

  @Test func preRollIsBoundedAndDetectedToneIsZeroed() {
    var detector = Detector([:])
    for _ in 0..<8 { _ = detector.process([Int16](repeating: 100, count: 800)) }
    let tone = (0..<800).map { Int16(11000 * sin(2 * Double.pi * 1500 * Double($0) / 16000)) }
    let (hit, events, _) = detector.process(tone)
    #expect(hit == 0)
    #expect(events.isEmpty)
    let (_, start, _) = detector.process([Int16](repeating: 2000, count: 800))
    guard case .start(let samples)? = start.first else { Issue.record("expected start event"); return }
    #expect(samples.count == 4800)
    #expect(samples.prefix(3200).allSatisfy { $0 == 100 })
    #expect(samples.dropFirst(3200).prefix(800).allSatisfy { $0 == 0 })
    #expect(samples.suffix(800).allSatisfy { $0 == 2000 })
    let (_, audio, _) = detector.process(tone)
    guard case .audio(let masked)? = audio.first else { Issue.record("missing audio"); return }
    #expect(masked == silence)
  }

  @Test func maximumUtteranceIsCappedBySamples() {
    var detector = Detector(["max_utterance_ms": 100.0, "min_utterance_ms": 10.0])
    let (_, first, _) = detector.process([Int16](repeating: 2000, count: 800))
    #expect(eventText(first) == "start")
    let (_, end, _) = detector.process([Int16](repeating: 2000, count: 800))
    #expect(eventText(end) == "audio,finish")
    #expect(!detector.isSpeaking)
  }

}
