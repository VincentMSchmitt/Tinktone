import AVFoundation
import Foundation
import Testing

@testable import Tinktone

/// The recording `firmware/tests/data_fixture.py` made from the firmware's own code, and what it
/// says was sent.
struct DataFixture {
  let samples: [Int16]
  let held: ClosedRange<Double>
  let sent: [[UInt8]]

  init() throws {
    let wav = try #require(
      Bundle.module.url(forResource: "mic-data", withExtension: "wav", subdirectory: "Fixtures"))
    let file = try AVAudioFile(forReading: wav, commonFormat: .pcmFormatInt16, interleaved: false)
    #expect(file.processingFormat.sampleRate == 48000)
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    let channel = try #require(buffer.int16ChannelData)
    samples = Array(UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))

    let json = try #require(
      Bundle.module.url(forResource: "mic-data", withExtension: "json", subdirectory: "Fixtures"))
    let object = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
    let range = try #require(object["held"] as? [Double])
    held = range[0]...range[1]
    let messages = try #require(object["messages"] as? [[String: Any]])
    sent = try messages.map { try #require(bytes(hex: $0["message"] as? String ?? "")) }
  }
}

/// A message as the firmware would send it.
func micMessage(
  _ kind: MicMessage.Kind, _ control: MicMessage.Control? = nil, number: Int = 0, mode: Int = 1,
  slot: Int = 1, held: Bool = false, position: Int = 0
) -> MicMessage {
  let down: UInt8 = kind == .press ? 1 << (control?.rawValue ?? 0) : 0
  return MicMessage([
    kind.rawValue << 4 | UInt8(number), control?.rawValue ?? 0,
    UInt8(mode) | UInt8(slot - 1) << 3, down | (held ? 0x08 : 0), UInt8(position), 0,
  ])!
}

func bytes(hex: String) -> [UInt8]? {
  let digits = Array(hex)
  guard digits.count % 2 == 0 else { return nil }
  return stride(from: 0, to: digits.count, by: 2).map {
    UInt8(String(digits[$0...$0 + 1]), radix: 16)
  } as? [UInt8]
}

@Suite struct MicDataTests {
  @Test func crcMatchesCCITTFalse() {
    #expect(MicData.crc16(Array("123456789".utf8)) == 0x29B1)
  }

  @Test func hammingRepairsOneWrongBit() {
    // 1011 is sent as p1 p2 d1 p3 d2 d3 d4 = 0 1 1 0 0 1 1.
    let word: [UInt8] = [0, 1, 1, 0, 0, 1, 1]
    #expect(MicData.hammingDecode(word) == (0b1011, false))
    for i in 0..<7 {
      var wrong = word
      wrong[i] ^= 1
      #expect(MicData.hammingDecode(wrong) == (0b1011, true))
    }
  }

  @Test func executePressCarriesItsModeAndSlot() throws {
    // Kind 1 (press), event 3, control 2 (Execute), mode 1, slot 2, Execute down and held.
    let message = try #require(MicMessage([0x13, 0x02, 0x09, 0x0C, 0x00, 0x80]))
    #expect(message.kind == .press)
    #expect(message.number == 3)
    #expect(message.control == .execute)
    #expect((message.mode, message.slot) == (1, 2))
    #expect(message.down == [.execute])
    #expect(message.held)
    #expect(message.knob == 128)
  }

  @Test func unknownMessagesAreRefused() {
    #expect(MicMessage([0x30, 0, 0x01, 0, 0, 0]) == nil)  // kind 3
    #expect(MicMessage([0x10, 7, 0x01, 0, 0, 0]) == nil)  // control 7
    #expect(MicMessage([0x00, 0, 0x05, 0, 0, 0]) == nil)  // mode 5
    #expect(MicMessage([0x00, 0, 0x01]) == nil)
  }

  @Test func decodesEveryFrameTheFirmwareSent() throws {
    let fixture = try DataFixture()
    var receiver = MicDataReceiver()
    var heard = [MicMessage]()
    // Chunks that don't line up with bits or blocks, as the capture delivers them.
    for chunk in stride(from: 0, to: fixture.samples.count, by: 1234) {
      heard += receiver.process(Array(fixture.samples[chunk..<min(chunk + 1234, fixture.samples.count)]))
    }
    #expect(receiver.intactFrames == fixture.sent.count)
    #expect(receiver.damagedFrames == 0)

    var expected = [MicMessage]()
    for bytes in fixture.sent {
      let message = try #require(MicMessage(bytes))
      if message.kind != .state, let last = expected.last, last == message { continue }
      expected.append(message)
    }
    #expect(heard == expected)
    let executes = heard.filter { $0.kind == .press && $0.control == .execute }
    #expect(executes.map { [$0.mode, $0.slot] } == [[1, 2]])
  }

  @Test func pilotFollowsTheHandle() throws {
    let fixture = try DataFixture()
    var receiver = MicDataReceiver()
    let chunk = 960
    var wrong = [Double]()
    for start in stride(from: 0, to: fixture.samples.count - chunk, by: chunk) {
      _ = receiver.process(Array(fixture.samples[start..<start + chunk]))
      let seconds = Double(start + chunk) / 48000
      let margin = 0.05
      if seconds > fixture.held.lowerBound + margin && seconds < fixture.held.upperBound - margin {
        if !receiver.pilot { wrong.append(seconds) }
      } else if seconds < fixture.held.lowerBound - margin || seconds > fixture.held.upperBound + margin {
        if receiver.pilot { wrong.append(seconds) }
      }
    }
    #expect(wrong.isEmpty)
  }
}

@Suite struct InputPipelineTests {
  /// The firmware's recording holds the handle from 0.8 to 5.0 s, with loud speech in between.
  @Test func dictationFollowsThePilotInTheRecording() throws {
    let fixture = try DataFixture()
    var pipeline = InputPipeline(Detector([:]))
    var events = [(String, Double)]()
    var at = 0
    for chunk in stride(from: 0, to: fixture.samples.count, by: 1024) {
      let end = min(chunk + 1024, fixture.samples.count)
      for block in pipeline.process(Array(fixture.samples[chunk..<end])).blocks {
        at += 800
        for event in block.events {
          switch event {
          case .start: events.append(("start", Double(at) / 16000))
          case .finish: events.append(("finish", Double(at) / 16000))
          case .discard: events.append(("discard", Double(at) / 16000))
          case .audio: break
          }
        }
      }
    }
    #expect(events.map(\.0) == ["start", "finish"])
    let start = try #require(events.first?.1), finish = try #require(events.last?.1)
    #expect(abs(start - fixture.held.lowerBound) < 0.1)
    #expect(abs(finish - fixture.held.upperBound - 0.1) < 0.1)
  }
}

@Suite struct DiagnosticsTests {
  @Test func recordingGivesOneTypedDictationAndThePilotAroundIt() throws {
    let fixture = try DataFixture()
    var pipeline = InputPipeline(Detector([:]))
    var notes = [String]()
    for chunk in stride(from: 0, to: fixture.samples.count, by: 1024) {
      _ = pipeline.process(Array(fixture.samples[chunk..<min(chunk + 1024, fixture.samples.count)]))
      notes += pipeline.diagnostics.take()
    }
    #expect(notes.filter { $0.hasPrefix("pilot on") }.count == 1)
    #expect(notes.filter { $0.hasPrefix("pilot off") }.count == 1)
    let dictations = notes.filter { $0.hasPrefix("dictation") }
    #expect(dictations.count == 1)
    #expect(dictations.first?.hasPrefix("dictation typed") == true)
    #expect(dictations.first?.contains("0 pilot gaps") == true)
    #expect(dictations.first?.contains("because the handle was released") == true)
    #expect(notes.contains("message: press Execute in mode 1, slot 2; handle held; position 0; knob 0"))
  }
}
