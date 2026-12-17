import Foundation
import IOKit
import IOKit.serial

/// Restarts the mic through CircuitPython's serial console, as `firmware/README.md` does by hand
/// after the first install: Ctrl-C stops the code, a key enters the REPL, and
/// `microcontroller.reset()` restarts the mic. The restart closes the console, which says it
/// worked. The bytes and the clock come from outside, so tests can play the console.
final class ConsoleRestart {
  static let resetLine = "import microcontroller; microcontroller.reset()\r"
  /// How long the code has to stop after Ctrl-C before the key that enters the REPL, in seconds.
  static let keyWait: TimeInterval = 0.5
  /// How long the REPL has to show its prompt, in seconds.
  static let promptWait: TimeInterval = 2
  /// How long the console has to close after the reset line, in seconds.
  static let closeWait: TimeInterval = 5
  /// How often Tinktone tries to reach the prompt.
  static let tries = 2

  private let write: (String) -> Void
  private let after: (TimeInterval, @escaping () -> Void) -> Void
  private let done: (Bool) -> Void

  private enum Step {
    case none, stopping, prompting, resetting, finished
  }
  private var step = Step.none
  /// Rises with every step, so a timer from an earlier step does nothing.
  private var stepNumber = 0
  private var tried = 0
  /// The end of what the console printed since the key that enters the REPL.
  private var printed = ""

  /// `done` is called once: true when the console closed after the reset line.
  init(
    write: @escaping (String) -> Void,
    after: @escaping (TimeInterval, @escaping () -> Void) -> Void,
    done: @escaping (Bool) -> Void
  ) {
    self.write = write
    self.after = after
    self.done = done
  }

  func start() {
    guard step == .none else { return }
    stop()
  }

  /// Text the console printed.
  func heard(_ text: String) {
    guard step == .prompting else { return }
    printed = String((printed + text).suffix(64))
    guard printed.contains(">>> ") else { return }
    go(.resetting)
    write(Self.resetLine)
    wait(Self.closeWait) { $0.finish(false) }
  }

  /// The console closed: the mic restarted, or its cable was unplugged.
  func closed() {
    finish(step == .resetting)
  }

  private func stop() {
    tried += 1
    go(.stopping)
    write("\u{3}")
    wait(Self.keyWait) { me in
      me.go(.prompting)
      me.printed = ""
      me.write("\r")
      me.wait(Self.promptWait) { me in
        if me.tried < Self.tries { me.stop() } else { me.finish(false) }
      }
    }
  }

  /// Runs `action` after `seconds` unless another step began in the meantime.
  private func wait(_ seconds: TimeInterval, _ action: @escaping (ConsoleRestart) -> Void) {
    let number = stepNumber
    after(seconds) { [weak self] in
      guard let self, self.stepNumber == number else { return }
      action(self)
    }
  }

  private func go(_ next: Step) {
    step = next
    stepNumber += 1
  }

  private func finish(_ restarted: Bool) {
    guard step != .finished else { return }
    go(.finished)
    done(restarted)
  }
}

/// The mic's serial console on a mic without the Tinktone firmware's boot.py, found by the mic's
/// USB IDs, which CircuitPython gives the EP-2350 (USB_VID and USB_PID in its board files), and
/// by the name CircuitPython gives the console's data interface, such as "CircuitPython CDC data".
/// macOS hangs each port's file under its data interface.
enum MicConsole {
  static let vendor = 0x239A
  static let product = 0x8176

  static func isConsole(interface: String?, vendor: Int?, product: Int?) -> Bool {
    guard vendor == Self.vendor, product == Self.product, let interface else { return false }
    return interface.hasSuffix(" CDC data")
  }

  /// The console's file, such as /dev/cu.usbmodem1101, or nil when no mic console is there.
  static func path() -> String? {
    var services: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &services)
        == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(services) }
    var found: String?
    while case let service = IOIteratorNext(services), service != 0 {
      defer { IOObjectRelease(service) }
      guard found == nil,
        isConsole(
          interface: usbInterfaceName(service), vendor: usbNumber(service, "idVendor"),
          product: usbNumber(service, "idProduct"))
      else { continue }
      found =
        IORegistryEntryCreateCFProperty(
          service, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? String
    }
    return found
  }

  /// The console while a restart runs, kept until it is done.
  private static var running: ConsolePort?

  /// Restarts the mic through its console and says on the main queue whether it could.
  static func restart(_ done: @escaping (Bool) -> Void) {
    guard running == nil, let path = path(), let port = ConsolePort(path: path) else {
      return DispatchQueue.main.async { done(false) }
    }
    running = port
    port.restart { restarted in
      running = nil
      done(restarted)
    }
  }
}

/// An open serial console that runs a ConsoleRestart.
private final class ConsolePort {
  private let descriptor: Int32
  private var reader: DispatchSourceRead?
  private var restart: ConsoleRestart?

  init?(path: String) {
    let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
    guard fd >= 0 else { return nil }
    // Nobody else may type into it while Tinktone does.
    guard ioctl(fd, TIOCEXCL) == 0 else {
      close(fd)
      return nil
    }
    var settings = termios()
    tcgetattr(fd, &settings)
    cfmakeraw(&settings)
    settings.c_cflag |= tcflag_t(CLOCAL | CREAD)
    tcsetattr(fd, TCSANOW, &settings)
    tcflush(fd, TCIOFLUSH)
    descriptor = fd
  }

  func restart(_ done: @escaping (Bool) -> Void) {
    let fd = descriptor
    let restart = ConsoleRestart(
      write: { text in
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
      },
      after: { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) },
      done: { [weak self] restarted in
        self?.shut()
        done(restarted)
      })
    self.restart = restart
    let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    reader.setEventHandler { [weak self] in self?.read() }
    reader.setCancelHandler { close(fd) }
    self.reader = reader
    reader.resume()
    restart.start()
  }

  private func read() {
    var buffer = [UInt8](repeating: 0, count: 256)
    let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
    if count < 0 && (errno == EAGAIN || errno == EINTR) { return }
    // Nothing more to read: the mic restarted or was unplugged.
    guard count > 0 else { return closed() }
    restart?.heard(String(decoding: buffer[..<count], as: UTF8.self))
  }

  private func closed() {
    let restart = self.restart
    shut()
    restart?.closed()
  }

  private func shut() {
    reader?.cancel()
    reader = nil
    restart = nil
  }
}

/// The name of the USB interface a serial port hangs under.
func usbInterfaceName(_ service: io_object_t) -> String? {
  for key in ["kUSBString", "USB Interface Name"] {
    if let name = usbProperty(service, key) as? String { return name }
  }
  return nil
}

/// A number of the USB device a serial port belongs to, such as its idVendor.
func usbNumber(_ service: io_object_t, _ key: String) -> Int? {
  usbProperty(service, key) as? Int
}

private func usbProperty(_ service: io_object_t, _ key: String) -> Any? {
  IORegistryEntrySearchCFProperty(
    service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
    IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
}
