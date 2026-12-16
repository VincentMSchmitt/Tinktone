import Foundation
import Testing

@testable import Tinktone

private struct EchoEngine: TranscriptionEngine {
  let received: AsyncStream<Int16>.Continuation
  func transcribe(_ blocks: AsyncStream<[Int16]>, locale: String) async throws -> String {
    var text = ""
    for await block in blocks {
      for sample in block {
        received.yield(sample)
        text += String(sample)
      }
    }
    if text == "12" { try await Task.sleep(for: .milliseconds(50)) }
    return text
  }
}

private struct PhraseEngine: TranscriptionEngine {
  let phrase: String
  func transcribe(_ blocks: AsyncStream<[Int16]>, locale: String) async throws -> String {
    for await _ in blocks {}
    return phrase
  }
}

private struct WaitingModel: CorrectionModel {
  let signal: AsyncStream<String>.Continuation

  func accepts(original: String, edit: String, locale: String) async throws -> Bool {
    signal.yield("started")
    defer { signal.yield("stopped") }
    try await Task.sleep(for: .seconds(30))
    return true
  }
}

@Suite @MainActor struct DictationQueueTests {
  @Test(.timeLimit(.minutes(1))) func resetDuringModelCallSuppressesFallback() async {
    let (observed, signal) = AsyncStream<String>.makeStream()
    var events = observed.makeAsyncIterator()
    let queue = DictationQueue(
      engine: PhraseEngine(phrase: "Make the button blue, scratch that, make it green."),
      model: WaitingModel(signal: signal))
    queue.start([1], locale: "en_US", cleanup: .intelligent) { _ in
      Issue.record("Cancelled cleanup delivered a result")
    }
    queue.finish()
    #expect(await events.next() == "started")
    queue.reset()
    #expect(await events.next() == "stopped")
  }

  @Test(.timeLimit(.minutes(1))) func eachDictationKeepsItsOwnCleanupMode() async {
    let queue = DictationQueue(engine: PhraseEngine(phrase: "Please, um, keep SwiftUI."))
    let (outputs, output) = AsyncStream<String>.makeStream()
    var results = outputs.makeAsyncIterator()
    for mode in [DictationCleanup.natural, .verbatim] {
      queue.start([1], locale: "en_US", cleanup: mode) { result in
        output.yield((try? result.get()) ?? "failed")
      }
      queue.finish()
    }
    #expect(await results.next() == "Please keep SwiftUI.")
    #expect(await results.next() == "Please, um, keep SwiftUI.")
  }

  @Test(.timeLimit(.minutes(1))) func streamsBeforeFinishAndDeliversInOrder() async {
    let (observed, signal) = AsyncStream<Int16>.makeStream()
    var samples = observed.makeAsyncIterator()
    let queue = DictationQueue(engine: EchoEngine(received: signal))
    let (outputs, output) = AsyncStream<String>.makeStream()
    var results = outputs.makeAsyncIterator()
    var deliveries = 0
    func receive(_ result: Result<String, Error>) {
      deliveries += 1
      output.yield((try? result.get()) ?? "failed")
    }
    queue.start([1], locale: "de_DE", cleanup: .verbatim, deliver: receive)
    #expect(await samples.next() == 1)
    queue.append([2])
    #expect(await samples.next() == 2)
    #expect(deliveries == 0)
    queue.finish()
    queue.start([3], locale: "de_DE", cleanup: .verbatim, deliver: receive)
    queue.finish()
    #expect(await results.next() == "12")
    #expect(await results.next() == "3")
    #expect(deliveries == 2)
  }

  @Test(.timeLimit(.minutes(1))) func discardAndResetSuppressOutput() async {
    let (observed, signal) = AsyncStream<Int16>.makeStream()
    var samples = observed.makeAsyncIterator()
    let queue = DictationQueue(engine: EchoEngine(received: signal))
    queue.start([4], locale: "de_DE", cleanup: .verbatim) { _ in Issue.record("Discarded speech was delivered") }
    #expect(await samples.next() == 4)
    queue.discard()
    queue.start([1, 2], locale: "de_DE", cleanup: .verbatim) { _ in Issue.record("Cancelled speech was delivered") }
    #expect(await samples.next() == 1)
    queue.finish()
    queue.reset()
    #expect(!queue.isActive)
    await Task.yield()
  }
}
