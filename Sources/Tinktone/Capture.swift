import AVFoundation

final class Capture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  let session = AVCaptureSession()
  let queue = DispatchQueue(label: "Tinktone audio")
  private var pipeline: InputPipeline
  private var pilot = false
  private var position = 0
  /// Gets each block's speech events, RMS and whether speech is on. An RMS below 0 means the
  /// input's format is unsupported.
  var deliver: (([SpeechEvent], Double, Bool) -> Void)?
  /// Gets the new messages from the Tinktone firmware, whether its pilot is heard, and the
  /// handle position its pitch says, whenever any of them changes.
  var deliverData: (([MicMessage], Bool, Int) -> Void)?
  static var inputs: [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
    ).devices
  }
  init(_ config: Config, device: AVCaptureDevice) throws {
    pipeline = InputPipeline(Detector(config))
    super.init()
    let input = try AVCaptureDeviceInput(device: device)
    let output = AVCaptureAudioDataOutput()
    output.audioSettings = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: MicData.rate, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
    ]
    output.setSampleBufferDelegate(self, queue: queue)
    guard session.canAddInput(input) else { throw Failure("Cannot open input") }
    session.addInput(input)
    guard session.canAddOutput(output) else { throw Failure("Cannot attach audio output") }
    session.addOutput(output)
  }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let data = buffer.dataBuffer,
      let format = buffer.formatDescription?.audioStreamBasicDescription,
      format.mSampleRate == Double(MicData.rate), format.mBytesPerFrame == 2, format.mChannelsPerFrame == 1
    else {
      deliver?([], -1, false)
      return
    }
    guard data.dataLength > 0, data.dataLength % 2 == 0 else { return }
    var chunk = [Int16](repeating: 0, count: data.dataLength / 2)
    let status = chunk.withUnsafeMutableBytes {
      CMBlockBufferCopyDataBytes(
        data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
    }
    guard status == 0 else { return }
    let (messages, blocks) = pipeline.process(chunk)
    if !messages.isEmpty || pipeline.pilot != pilot || pipeline.position != position {
      pilot = pipeline.pilot
      position = pipeline.position
      deliverData?(messages, pilot, position)
    }
    for block in blocks { deliver?(block.events, block.rms, block.speaking) }
  }
}

/// What the 48 kHz input gives: the firmware's messages, whether its pilot is heard and the
/// handle position its pitch says, and for
/// every 50 ms block at 16 kHz the speech events, RMS and whether a dictation is open. The
/// dictation follows the pilot (ADR 9).
struct InputPipeline {
  struct Block {
    let events: [SpeechEvent]
    let rms: Double
    let speaking: Bool
  }
  private var detector: Detector
  private var downsampler = Downsampler()
  private var receiver = MicDataReceiver()
  private var samples = [Int16]()
  var pilot: Bool { receiver.pilot }
  var position: Int { receiver.position }
  init(_ detector: Detector) { self.detector = detector }
  mutating func process(_ chunk: [Int16]) -> (messages: [MicMessage], blocks: [Block]) {
    let messages = receiver.process(chunk)
    samples += downsampler.process(chunk)
    var blocks = [Block]()
    while samples.count >= 800 {
      let (events, rms) = detector.process(Array(samples.prefix(800)), held: receiver.pilot)
      samples.removeFirst(800)
      blocks.append(Block(events: events, rms: rms, speaking: detector.isSpeaking))
    }
    return (messages, blocks)
  }
}
struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
