import AVFoundation
import AppKit
import Testing

@testable import Tinktone

func replay(_ name: String) throws -> [Int] {
  let file = try AVAudioFile(
    forReading: Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Fixtures")!,
    commonFormat: .pcmFormatInt16, interleaved: false)
  let block = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 800)!
  var detector = Detector([:])
  var hits = [Int]()
  while file.framePosition + 800 <= file.length {
    try file.read(into: block, frameCount: 800)
    let samples = Array(UnsafeBufferPointer(start: block.int16ChannelData![0], count: 800))
    if let hit = detector.process(samples).0 { hits.append(hit + 1) }
  }
  print(name, hits)
  return hits
}
@Test @MainActor func checks() throws {
  let tones = try replay("tones")
  let speech = try replay("speech")
  precondition(tones.prefix(4) == [1, 2, 3, 4] && speech.isEmpty)
  var detector = Detector([:])
  let silence = [Int16](repeating: 0, count: 800)
  for (slot, f) in frequencies.enumerated() {
    let signal = (0..<800).map { Int16(11000 * sin(2 * Double.pi * Double(f * $0) / 16000)) }
    for i in 0..<18 {
      let (hit, clip, _) = detector.process(signal)
      precondition(hit == (i == 0 ? slot : nil) && clip == nil)
    }
    _ = detector.process(silence)
  }
  for _ in 0..<9 { _ = detector.process([Int16](repeating: 2000, count: 800)) }
  for _ in 0..<15 { precondition(detector.process(silence).1 == nil) }
  let clip = detector.process(silence).1!
  precondition(clip.count == 7200 && wav(clip).count == 14444)
  let transcript = try transcribe(
    clip, ["stt_backend": "custom", "stt_command": ["/bin/echo", "hello"]])
  precondition(transcript == "hello")
  print("Eight slots, held buttons, voice gating, WAV and custom transcription passed")
  print("Available input count", Capture.inputs.count)

  for (code, flags, name) in [
    (UInt16(53), NSEvent.ModifierFlags(), "⎋"), (8, [.shift, .command], "⇧⌘C"),
    (123, [.control, .option], "⌃⌥←"),
  ] {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
      context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: code
    )!
    let saved = Shortcut(event: event)
    let loaded = Shortcut(saved.id)!
    precondition(
      loaded.code == code && loaded.label == name && loaded.flags.rawValue == flags.rawValue)
  }
  precondition(Shortcut("shortcut:999:0:bad") == nil && Shortcut("enter") == nil)
  print("Shortcut recording and persistence passed")

  precondition(InputGain(uid: "Tinktone.missing.test-device") == nil)
  precondition(InputMeter.level(rms: 0, previous: 0) == 0)
  precondition(InputMeter.level(rms: 32768, previous: 0) == 1)
  precondition(abs(InputMeter.level(rms: 3276.8, previous: 0) - 2.0 / 3) < 0.001)
  precondition(InputMeter.level(rms: 0, previous: 1) == 0.9)
  for input in Capture.inputs {
    let gain = InputGain(uid: input.uniqueID)
    print("Gain readable", gain != nil, "writable", gain?.writable == true)
  }

  precondition(DictationAlert.sound("") == nil)
  for name in DictationAlert.names { precondition(DictationAlert.sound(name) != nil) }
  precondition(DictationAlert.shouldConfirm(action: "transcript", text: "hello", posted: true))
  precondition(!DictationAlert.shouldConfirm(action: "transcript", text: "hello", posted: false))
  precondition(!DictationAlert.shouldConfirm(action: "transcript", text: " ", posted: true))
  precondition(!DictationAlert.shouldConfirm(action: "type:yes", text: nil, posted: true))
  precondition(!DictationAlert.shouldConfirm(action: "enter", text: nil, posted: true))
  for state in ListeningState.allCases {
    if state == .paused { precondition(state.color == .systemRed) }
    precondition(
      (state.permission != nil) == [.microphone, .accessibility, .recognition].contains(state))
  }
  print(
    "Verified", DictationAlert.names.count, "sound files, dictation-only feedback and status actions")
}
