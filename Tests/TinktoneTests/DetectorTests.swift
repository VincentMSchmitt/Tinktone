import AVFoundation
import Foundation
import Testing

@testable import Tinktone

/// Feeds a recorded fixture through a fresh detector in 50 ms blocks, with the handle held
/// throughout, and returns the speech it passed on.
func replay(_ name: String) throws -> [[Int16]] {
  let url = try #require(
    Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Fixtures"))
  let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
  let block = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 800))
  var detector = Detector([:])
  var clips = [[Int16]]()
  while file.framePosition + 800 <= file.length {
    try file.read(into: block, frameCount: 800)
    let channel = try #require(block.int16ChannelData)
    let samples = Array(UnsafeBufferPointer(start: channel[0], count: 800))
    let (events, _) = detector.process(samples, held: true)
    for event in events {
      switch event {
      case .start(let samples), .audio(let samples): clips.append(samples)
      case .finish, .discard: break
      }
    }
  }
  return clips
}

let silence = [Int16](repeating: 0, count: 800)
let voiced = [Int16](repeating: 2000, count: 800)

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
  @Test(arguments: [(0, "Mode 1, slot 1"), (3, "Mode 1, slot 4"), (9, "Mode 3, slot 2"), (15, "Mode 4, slot 4")])
  func slotsAreShownByModeAndSlot(slot: Int, title: String) {
    #expect(slotTitle(slot) == title)
  }

  @Test func fourModesOfFourSlots() {
    #expect(slotIndex(mode: 1, slot: 1) == 0)
    #expect(slotIndex(mode: 2, slot: 1) == 4)
    #expect(slotIndex(mode: 4, slot: 4) == 15)
    #expect(slotIndex(mode: 0, slot: 2) == nil)
    #expect(slotIndex(mode: 5, slot: 1) == nil)
    #expect(defaults.count == 16)
  }

  @Test func recordedSpeechStreamsWhileTheHandleIsHeld() throws {
    #expect(try replay("speech").flatMap { $0 }.count > 80000)
  }

  @Test func nothingIsDictatedWhileTheHandleIsReleased() {
    var detector = Detector([:])
    for _ in 0..<40 { #expect(detector.process(voiced, held: false).0.isEmpty) }
    #expect(!detector.isSpeaking)
  }

  @Test func pausesDontEndADictationWhileTheHandleIsHeld() {
    var detector = Detector([:])
    #expect(eventText(detector.process(voiced, held: true).0) == "start")
    for _ in 0..<9 { _ = detector.process(voiced, held: true) }
    for _ in 0..<60 { #expect(eventText(detector.process(silence, held: true).0) == "audio") }
    #expect(detector.isSpeaking)
  }

  @Test func releasingTheHandleEndsTheDictationAfter100Ms() {
    var detector = Detector([:])
    for _ in 0..<10 { _ = detector.process(voiced, held: true) }
    #expect(eventText(detector.process(silence, held: false).0) == "audio")
    #expect(eventText(detector.process(silence, held: false).0) == "audio,finish")
    #expect(!detector.isSpeaking)
  }

  @Test func oneMissedPilotBlockDoesntSplitADictation() {
    var detector = Detector([:])
    for _ in 0..<10 { _ = detector.process(voiced, held: true) }
    #expect(eventText(detector.process(voiced, held: false).0) == "audio")
    #expect(eventText(detector.process(voiced, held: true).0) == "audio")
    #expect(eventText(detector.process(voiced, held: false).0) == "audio")
    #expect(detector.isSpeaking)
  }

  @Test func aSqueezeWithoutSpeechIsDiscarded() {
    var detector = Detector([:])
    #expect(eventText(detector.process(silence, held: true).0) == "start")
    for _ in 0..<20 { _ = detector.process(silence, held: true) }
    _ = detector.process(silence, held: false)
    #expect(eventText(detector.process(silence, held: false).0) == "audio,discard")
  }

  @Test func minimumDurationUsesVoicedSamplesPrecisely() {
    let release = [Int16](repeating: 0, count: 1600)
    var detector = Detector([:])
    _ = detector.process([Int16](repeating: 2000, count: 6399), held: true)
    #expect(eventText(detector.process([Int16](repeating: 2000, count: 1), held: true).0) == "audio")
    #expect(eventText(detector.process(release, held: false).0) == "audio,finish")

    var short = Detector([:])
    _ = short.process([Int16](repeating: 2000, count: 6399), held: true)
    #expect(eventText(short.process(release, held: false).0) == "audio,discard")
  }

  @Test func preRollIsBounded() {
    var detector = Detector([:])
    for _ in 0..<8 { _ = detector.process([Int16](repeating: 100, count: 800), held: false) }
    let (start, _) = detector.process(voiced, held: true)
    guard case .start(let samples)? = start.first else { Issue.record("expected start event"); return }
    #expect(samples.count == 4800)
    #expect(samples.prefix(4000).allSatisfy { $0 == 100 })
    #expect(samples.suffix(800).allSatisfy { $0 == 2000 })
  }

  @Test func longDictationIsSplitAndGoesOnWhileHeld() {
    var detector = Detector(["max_utterance_ms": 100.0, "min_utterance_ms": 10.0])
    #expect(eventText(detector.process(voiced, held: true).0) == "start")
    #expect(eventText(detector.process(voiced, held: true).0) == "audio,finish")
    #expect(eventText(detector.process(voiced, held: true).0) == "start")
  }
}
