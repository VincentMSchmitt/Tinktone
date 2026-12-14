import AudioToolbox
import Foundation

/// Resolve only the selected capture device. Never fall back to the system default.
struct InputGain {
  private let id: AudioDeviceID
  private let address: AudioObjectPropertyAddress
  let value: Double
  let writable: Bool

  init?(uid: String) {
    var lookup = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout.size(ofValue: device))
    var key = uid as CFString
    let result = withUnsafePointer(to: &key) { pointer in
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &lookup,
        UInt32(MemoryLayout<CFString>.size), pointer, &size, &device)
    }
    guard result == noErr, device != kAudioObjectUnknown else { return nil }

    for selector in [
      kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      kAudioDevicePropertyVolumeScalar,
    ] {
      var property = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
      var scalar: Float32 = 0
      var canSet: DarwinBoolean = false
      size = UInt32(MemoryLayout.size(ofValue: scalar))
      guard AudioObjectHasProperty(device, &property),
        AudioObjectGetPropertyData(device, &property, 0, nil, &size, &scalar) == noErr,
        scalar.isFinite
      else { continue }
      writable =
        AudioObjectIsPropertySettable(device, &property, &canSet) == noErr && canSet.boolValue
      id = device
      address = property
      value = Double(max(0, min(scalar, 1)))
      return
    }
    return nil
  }

  func write(_ value: Double) -> Bool {
    guard writable, value.isFinite else { return false }
    var scalar = Float32(max(0, min(value, 1)))
    var property = address
    return AudioObjectSetPropertyData(
      id, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar) == noErr
  }
}

enum InputMeter {
  static let count = 15
  // Map -60...0 dBFS onto the display without changing detector thresholds.
  static func level(rms: Double, previous: Double) -> Double {
    let db = 20 * log10(max(1, rms) / 32768)
    return max(previous - 0.1, min(1, max(0, 1 + db / 60)))
  }
}
