import AVFoundation
import Speech
import Testing

@testable import Tinktone

@Suite struct TranscriptionTests {
  // Never install assets for a test. The recorded fixture contains German speech.
  @Test func transcribesRecordingSplitIntoLiveBlocksWhenGermanIsInstalled() async throws {
    guard SpeechTranscriber.isAvailable,
      await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == "de-DE" })
    else { return }
    let url = try #require(
      Bundle.module.url(forResource: "speech", withExtension: "wav", subdirectory: "Fixtures"))
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    let channel = try #require(buffer.int16ChannelData)
    let samples = Array(UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))
    let blocks = AsyncStream<[Int16]> { continuation in
      for start in stride(from: 0, to: samples.count, by: 800) {
        continuation.yield(Array(samples[start..<min(start + 800, samples.count)]))
      }
      continuation.finish()
    }
    let text = try await AppleTranscriptionEngine().transcribe(blocks, locale: "de-DE")
    #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  @Test func rejectsLocaleWithoutInstalledSpeechAssets() async {
    let blocks = AsyncStream<[Int16]> { $0.finish() }
    await #expect(throws: Failure.self) {
      try await AppleTranscriptionEngine().transcribe(blocks, locale: "zz-ZZ")
    }
  }
}
