import AVFoundation
import Foundation
import Speech

protocol TranscriptionEngine {
  func transcribe(_ blocks: AsyncStream<[Int16]>, locale: String) async throws -> String
}

struct AppleTranscriptionEngine: TranscriptionEngine {
  func transcribe(_ blocks: AsyncStream<[Int16]>, locale: String) async throws -> String {
    guard SpeechTranscriber.isAvailable else {
      throw Failure("Apple speech transcription is unavailable on this Mac")
    }
    let requestedLocale = Locale(identifier: locale)
    let installed = await SpeechTranscriber.installedLocales
    guard let selectedLocale = installed.first(where: {
      $0.identifier(.bcp47) == requestedLocale.identifier(.bcp47)
    }) else {
      throw Failure("On-device speech is not installed for \(locale)")
    }

    let transcriber = SpeechTranscriber(locale: selectedLocale, preset: .transcription)
    let modules: [any SpeechModule] = [transcriber]
    let format = AVAudioFormat(
      commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false)!
    let compatibleFormats = await transcriber.availableCompatibleAudioFormats
    guard compatibleFormats.contains(where: {
      $0.sampleRate == format.sampleRate && $0.channelCount == format.channelCount
        && $0.commonFormat == format.commonFormat
    }) else {
      throw Failure("Speech recognition does not support 16 kHz mono Int16 audio")
    }

    let analyzer = SpeechAnalyzer(modules: modules)
    try await analyzer.prepareToAnalyze(in: format)
    try Task.checkCancellation()

    // Convert lazily so the analyzer can consume blocks as the mic delivers them.
    let inputs = blocks.map { samples -> AnalyzerInput in
      guard !samples.isEmpty,
        let buffer = AVAudioPCMBuffer(
          pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
        let channel = buffer.int16ChannelData?.pointee
      else { throw Failure("Could not prepare audio for speech recognition") }
      buffer.frameLength = AVAudioFrameCount(samples.count)
      samples.withUnsafeBufferPointer { source in
        channel.update(from: source.baseAddress!, count: samples.count)
      }
      return AnalyzerInput(buffer: buffer)
    }

    return try await withTaskCancellationHandler {
      async let text = collectFinalResults(from: transcriber)
      do {
        try await analyzer.start(inputSequence: inputs)
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try Task.checkCancellation()
        return try await text
      } catch {
        await analyzer.cancelAndFinishNow()
        throw error
      }
    } onCancel: {
      Task { await analyzer.cancelAndFinishNow() }
    }
  }

  private func collectFinalResults(from transcriber: SpeechTranscriber) async throws -> String {
    var text = ""
    for try await result in transcriber.results where result.isFinal {
      text += String(result.text.characters)
    }
    return text
  }
}
