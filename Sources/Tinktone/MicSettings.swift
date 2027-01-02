import Foundation
import IOKit
import IOKit.serial

/// One line the Tinktone firmware answers on its settings port (docs/mic-settings.md).
enum MicReply: Equatable {
  /// The answer to `hello`: the firmware's version and the protocol version it speaks.
  case hello(firmware: String, protocolVersion: Int)
  /// The answer to `get` and to `set sleep_after_s`: the sleep time the mic uses and keeps.
  case sleepAfter(Int)
  /// The answer to `get` and `set` of an animation: the one the mic plays at that moment.
  case animation(MicMoment, MicAnimation)
  /// The mic refused a request, and why.
  case error(String)
  /// The answers to the requests of a firmware update (FirmwareUpdate).
  case paused, reloading, switchingOff

  /// Nil for a line that isn't one of the replies above.
  init?(_ line: String) {
    let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
    if words.first == "error" {
      self = .error(words.dropFirst().joined(separator: " "))
      return
    }
    guard words.first == "ok" else { return nil }
    switch words.dropFirst().joined(separator: " ") {
    case "paused": self = .paused; return
    case "reloading": self = .reloading; return
    case "switching off": self = .switchingOff; return
    default: break
    }
    if words.count == 4, words[1] == "tinktone", words[3].hasPrefix("protocol="),
      let version = Int(words[3].dropFirst("protocol=".count))
    {
      self = .hello(firmware: words[2], protocolVersion: version)
    } else if words.count == 2, words[1].hasPrefix("sleep_after_s="),
      let seconds = Int(words[1].dropFirst("sleep_after_s=".count))
    {
      self = .sleepAfter(seconds)
    } else if words.count == 2, let equals = words[1].firstIndex(of: "="),
      let moment = MicMoment(rawValue: String(words[1][..<equals])),
      let animation = MicAnimation(rawValue: String(words[1][words[1].index(after: equals)...]))
    {
      self = .animation(moment, animation)
    } else {
      return nil
    }
  }
}

/// The protocol version that brought the settings port.
let micSettingsProtocol = 2
/// The protocol version that brought the LED animations.
let micAnimationProtocol = 4

/// The sleep times the Hardware tab offers, in seconds.
let sleepAfterList = [60, 300, 600, 900, 1800, 3600]

/// The sleep times to offer: the list, and the mic's own value if it isn't in it.
func sleepAfterChoices(current: Int?) -> [Int] {
  guard let current, !sleepAfterList.contains(current) else { return sleepAfterList }
  return (sleepAfterList + [current]).sorted()
}

/// A sleep time as the Hardware tab names it, such as "5 minutes".
func sleepAfterTitle(_ seconds: Int) -> String {
  if seconds == 3600 { return "1 hour" }
  guard seconds % 60 == 0 else { return "\(seconds) seconds" }
  return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes"
}

/// What keeps a setting that came with the protocol version `needs` from being changed now, or nil
/// when it can be.
func micSettingNote(
  connected: Bool, protocolVersion: Int?, needs: Int = micSettingsProtocol
) -> String? {
  if let protocolVersion, protocolVersion < needs {
    return "Update the mic’s firmware to change this."
  }
  return connected ? nil : "Plug in the mic’s USB cable to change this."
}

/// Finds the mic's settings port when the mic's USB cable is plugged in, and passes on each line
/// it answers. macOS names the port's file after the USB socket, so the port is found by the
/// name the firmware gives it.
final class MicSettingsPort {
  static let interfaceName = "Tinktone Settings"
  /// Each line the mic sends, on the main queue.
  var heard: ((String) -> Void)?
  /// The port was opened (true) or closed (false), on the main queue.
  var changed: ((Bool) -> Void)?
  private var notifications: IONotificationPortRef?
  private var appeared: io_iterator_t = 0
  private var reader: DispatchSourceRead?
  private var descriptor: Int32 = -1
  private var pending = [UInt8]()

  /// Starts watching for the port, and opens it if it is there already.
  func start() {
    guard notifications == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else {
      return
    }
    notifications = port
    IONotificationPortSetDispatchQueue(port, .main)
    let me = Unmanaged.passUnretained(self).toOpaque()
    IOServiceAddMatchingNotification(
      port, kIOFirstMatchNotification, IOServiceMatching(kIOSerialBSDServiceValue),
      { context, iterator in
        guard let context else { return }
        Unmanaged<MicSettingsPort>.fromOpaque(context).takeUnretainedValue().found(iterator)
      }, me, &appeared)
    found(appeared)
  }

  /// Sends one request line, if the port is open.
  func send(_ request: String) {
    guard descriptor >= 0 else { return }
    let bytes = Array((request + "\n").utf8)
    _ = bytes.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
  }

  var isOpen: Bool { descriptor >= 0 }

  private func found(_ iterator: io_iterator_t) {
    // Every new serial port: taking them all re-arms the notification.
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      guard descriptor < 0, interfaceName(service) == Self.interfaceName,
        let path = IORegistryEntryCreateCFProperty(
          service, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue() as? String
      else { continue }
      open(path)
    }
  }

  private func interfaceName(_ service: io_object_t) -> String? {
    for key in ["kUSBString", "USB Interface Name"] {
      if let name = IORegistryEntrySearchCFProperty(
        service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? String
      {
        return name
      }
    }
    return nil
  }

  private func open(_ path: String) {
    let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
    guard fd >= 0 else { return }
    // Nobody else may open it while Tinktone has it.
    guard ioctl(fd, TIOCEXCL) == 0 else {
      close(fd)
      return
    }
    var settings = termios()
    tcgetattr(fd, &settings)
    cfmakeraw(&settings)
    settings.c_cflag |= tcflag_t(CLOCAL | CREAD)
    tcsetattr(fd, TCSANOW, &settings)
    tcflush(fd, TCIOFLUSH)
    descriptor = fd
    pending = []
    let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    reader.setEventHandler { [weak self] in self?.read() }
    reader.setCancelHandler { close(fd) }
    self.reader = reader
    reader.resume()
    changed?(true)
  }

  private func read() {
    var buffer = [UInt8](repeating: 0, count: 256)
    let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
    if count < 0 && (errno == EAGAIN || errno == EINTR) { return }
    // Nothing more to read: the mic was unplugged or switched off.
    guard count > 0 else { return shut() }
    for byte in buffer[..<count] {
      if byte == 0x0A {
        heard?(String(decoding: pending, as: UTF8.self))
        pending = []
      } else if pending.count < 256 {
        pending.append(byte)
      }
    }
  }

  private func shut() {
    reader?.cancel()
    reader = nil
    descriptor = -1
    pending = []
    changed?(false)
  }
}
