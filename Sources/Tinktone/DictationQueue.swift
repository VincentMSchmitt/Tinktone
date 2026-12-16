import Foundation

/// Called on the main queue. Speech can start while Apple finalizes the previous
/// dictation, but only completed, accepted results may be typed, in capture order.
final class DictationQueue {
  private final class Job {
    let input: AsyncStream<[Int16]>.Continuation
    let deliver: (Result<String, Error>) -> Void
    var task: Task<Void, Never>?
    var result: Result<String, Error>?

    init(_ input: AsyncStream<[Int16]>.Continuation, deliver: @escaping (Result<String, Error>) -> Void) {
      self.input = input
      self.deliver = deliver
    }

    func cancel() {
      task?.cancel()
      input.finish()
    }
  }

  private let engine: any TranscriptionEngine
  private let corrections: IntelligentCleanup
  private var active: Job?
  private var pending = [Job]()
  var isActive: Bool { active != nil }

  init(
    engine: any TranscriptionEngine = AppleTranscriptionEngine(),
    model: any CorrectionModel = AppleCorrectionModel()
  ) {
    corrections = IntelligentCleanup(model: model)
    self.engine = engine
  }

  func start(
    _ samples: [Int16], locale: String, cleanup: DictationCleanup,
    deliver: @escaping (Result<String, Error>) -> Void
  ) {
    discard()
    let (blocks, input) = AsyncStream<[Int16]>.makeStream()
    let job = Job(input, deliver: deliver)
    active = job
    input.yield(samples)
    job.task = Task { @MainActor [weak self, weak job, engine, corrections] in
      let result: Result<String, Error>
      do {
        try Task.checkCancellation()
        let text = try await engine.transcribe(blocks, locale: locale)
        try Task.checkCancellation()
        let final = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanup == .intelligent {
          result = .success(try await corrections.process(final, locale: locale))
        } else {
          result = .success(cleanup.process(final, locale: locale))
        }
      } catch {
        result = .failure(error)
      }
      guard !Task.isCancelled, let job else { return }
      job.result = result
      self?.drain()
    }
  }

  func append(_ samples: [Int16]) {
    active?.input.yield(samples)
  }

  func finish() {
    guard let job = active else { return }
    active = nil
    pending.append(job)
    job.input.finish()
    drain()
  }

  private func drain() {
    while let job = pending.first, let result = job.result {
      pending.removeFirst()
      job.deliver(result)
    }
  }

  func discard() {
    active?.cancel()
    active = nil
  }

  func reset() {
    discard()
    for job in pending { job.cancel() }
    pending.removeAll()
  }

  deinit { reset() }
}
