import AVFoundation
import Foundation
import Testing

@testable import Tinktone

/// Feeds a recorded fixture through a fresh detector in 50 ms blocks and returns
/// the detected slots, numbered from 1.
func replay(_ name: String) throws -> [Int] {
  let url = try #require(
    Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Fixtures"))
  let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
  let block = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 800))
  var detector = Detector([:])
  var hits = [Int]()
  while file.framePosition + 800 <= file.length {
    try file.read(into: block, frameCount: 800)
    let channel = try #require(block.int16ChannelData)
    let samples = Array(UnsafeBufferPointer(start: channel[0], count: 800))
    if let hit = detector.process(samples).0 { hits.append(hit + 1) }
  }
  return hits
}

let silence = [Int16](repeating: 0, count: 800)

/// Runs 450 ms of speech-level noise and 750 ms of silence through the detector,
/// checks that no clip is released early, and returns the clip released by the next block.
func gatedClip(_ detector: inout Detector) throws -> [Int16] {
  for _ in 0..<9 { _ = detector.process([Int16](repeating: 2000, count: 800)) }
  for _ in 0..<15 { #expect(detector.process(silence).1 == nil) }
  return try #require(detector.process(silence).1)
}

@Suite struct DetectorTests {
  @Test func recordedTonesFireTheFirstFourSlots() throws {
    #expect(try replay("tones").prefix(4) == [1, 2, 3, 4])
  }

  @Test func recordedSpeechFiresNoSlot() throws {
    #expect(try replay("speech").isEmpty)
  }

  @Test func eachSlotFiresOnceWhileItsToneIsHeld() {
    var detector = Detector([:])
    for (slot, f) in frequencies.enumerated() {
      let signal = (0..<800).map { Int16(11000 * sin(2 * Double.pi * Double(f * $0) / 16000)) }
      for i in 0..<18 {
        let (hit, clip, _) = detector.process(signal)
        #expect(hit == (i == 0 ? slot : nil))
        #expect(clip == nil)
      }
      _ = detector.process(silence)
    }
    #expect(detector.speech.isEmpty)
  }

  @Test func voiceIsReleasedAsOneClipAfterTheHangover() throws {
    var detector = Detector([:])
    let clip = try gatedClip(&detector)
    #expect(clip.count == 7200)
    #expect(wav(clip).count == 14444)
  }

  @Test func customBackendTranscribesWithItsCommand() throws {
    var detector = Detector([:])
    let clip = try gatedClip(&detector)
    let transcript = try transcribe(
      clip, ["stt_backend": "custom", "stt_command": ["/bin/echo", "hello"]])
    #expect(transcript == "hello")
  }
}
