import AVFoundation

final class Capture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  let session = AVCaptureSession()
  let queue = DispatchQueue(label: "Tinktone audio")
  var samples = [Int16]()
  var detector: Detector
  /// The input comes at 48 kHz, so the data of the Tinktone firmware arrives; the detector and
  /// dictation get it at 16 kHz.
  private var downsampler = Downsampler()
  private var receiver = MicDataReceiver()
  private var pilot = false
  /// Gets each block's tone, speech events, RMS, whether speech is on, and whether the handle
  /// is held. An RMS below 0 means the input's format is unsupported.
  var deliver: ((Int?, [SpeechEvent], Double, Bool, Bool) -> Void)?
  /// Gets the new messages from the Tinktone firmware and whether its pilot is heard, whenever
  /// either changes. Nothing is decoded while it is nil.
  var deliverData: (([MicMessage], Bool) -> Void)?
  static var inputs: [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
    ).devices
  }
  init(_ config: Config, device: AVCaptureDevice) throws {
    detector = Detector(config)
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
      deliver?(nil, [], -1, false, false)
      return
    }
    guard data.dataLength > 0, data.dataLength % 2 == 0 else { return }
    var chunk = [Int16](repeating: 0, count: data.dataLength / 2)
    let status = chunk.withUnsafeMutableBytes {
      CMBlockBufferCopyDataBytes(
        data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
    }
    guard status == 0 else { return }
    if let deliverData {
      let messages = receiver.process(chunk)
      if !messages.isEmpty || receiver.pilot != pilot {
        pilot = receiver.pilot
        deliverData(messages, pilot)
      }
    }
    samples += downsampler.process(chunk)
    while samples.count >= 800 {
      let block = Array(samples.prefix(800))
      let (slot, events, rms) = detector.process(block)
      samples.removeFirst(800)
      deliver?(slot, events, rms, detector.isSpeaking, detector.handleHeld)
    }
  }
}
struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
