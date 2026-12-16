import AVFoundation

final class Capture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  let session = AVCaptureSession()
  let queue = DispatchQueue(label: "Tinktone audio")
  var samples = [Int16]()
  var detector: Detector
  /// Gets each block's tone, speech events, RMS, whether speech is on, and whether the handle
  /// is held. An RMS below 0 means the input's format is unsupported.
  var deliver: ((Int?, [SpeechEvent], Double, Bool, Bool) -> Void)?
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
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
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
      format.mSampleRate == 16000, format.mBytesPerFrame == 2, format.mChannelsPerFrame == 1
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
    samples += chunk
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
