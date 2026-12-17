import Foundation
import MicImage

/// The mic's boot drive, which takes a .uf2 file and flashes it. The user reaches it by fully
/// squeezing the handle and double-clicking the small button above the USB port.
struct BootDrive: Equatable {
  enum Mic: Equatable { case fxMic, ting }
  /// The drive's name for each mic, as Teenage Engineering's firmware names them too.
  static let names: [String: Mic] = ["FX MIC BOOT": .fxMic, "TING BOOT": .ting]
  /// The line of INFO_UF2.TXT that names the mic (seen 2026-12-17).
  static let model = "Model: EP-2350"
  let root: URL
  let mic: Mic

  /// The boot drive at `volume`, if its name and INFO_UF2.TXT say it is the mic's.
  static func find(_ volume: URL) -> BootDrive? {
    guard let mic = names[volume.lastPathComponent],
      let info = try? Data(contentsOf: volume.appendingPathComponent("INFO_UF2.TXT")),
      String(decoding: info, as: UTF8.self).split(whereSeparator: \.isNewline)
        .contains(where: { $0.trimmingCharacters(in: .whitespaces) == model })
    else { return nil }
    return BootDrive(root: volume, mic: mic)
  }
}

/// The firmware on a mic whose mic disk isn't TINKTONE.
enum OtherFirmware: Equatable {
  /// Teenage Engineering's, with its mic disk FX MIC DISK or TINGDISK.
  case stock(BootDrive.Mic)
  /// CircuitPython without the Tinktone firmware, with its mic disk CIRCUITPY.
  case circuitPython

  static func find(in volumes: [URL]) -> OtherFirmware? {
    for volume in volumes {
      switch volume.lastPathComponent {
      case "FX MIC DISK": return .stock(.fxMic)
      case "TINGDISK": return .stock(.ting)
      case "CIRCUITPY" where MicDisk.namesMic(volume): return .circuitPython
      default: continue
      }
    }
    return nil
  }
}

/// Teenage Engineering's firmware in a .uf2 file, to put the stock firmware back.
struct StockFirmware: Equatable {
  let mic: BootDrive.Mic
  let version: String
  init(mic: BootDrive.Mic, version: String) {
    self.mic = mic
    self.version = version
  }
  /// Tells the file apart by text in its data (seen in 1.1.2 on 2026-12-17): "; EP-2350 1.1.2",
  /// and the mic disk it names, FX MIC DISK or TINGDISK.
  init(uf2: Data) throws {
    let data: Data
    do {
      data = try UF2.data(of: uf2, named: "The file")
    } catch {
      throw Failure("\(error)")
    }
    let text = String(decoding: data, as: UTF8.self)
    let refused = Failure("The file isn’t Teenage Engineering’s firmware for the mic.")
    guard let marker = text.range(of: "; EP-2350 ") else { throw refused }
    let version = String(text[marker.upperBound...].prefix { $0.isNumber || $0 == "." })
    let fxMic = text.contains("\0FX MIC DISK\0")
    let ting = text.contains("\0TINGDISK\0")
    guard !version.isEmpty, fxMic != ting else { throw refused }
    self.init(mic: fxMic ? .fxMic : .ting, version: version)
  }
}

/// A stock firmware file the user picked: what it is, its name and its bytes.
struct StockFile: Equatable {
  let firmware: StockFirmware
  let name: String
  let data: Data
}

/// Settings → Mic → Install Tinktone Firmware… and Stock firmware from a file…: after the
/// user's click, waits for the boot drive, copies the .uf2 onto it and waits for the mic to come
/// back. A boot drive that appears without that click, or was there before, is left alone.
final class MicFlash {
  enum Job: Equatable {
    /// The .uf2 the app carries: CircuitPython and the Tinktone firmware.
    case tinktone
    /// Teenage Engineering's firmware from a file the user picked.
    case stock(StockFile)
  }
  enum State: Equatable {
    case idle
    /// Waits for the boot drive the user was asked to show.
    case waiting(Job)
    case copying(Job)
    /// The file is on the boot drive; waits for the mic disk to come back.
    case restarting(Job)
    /// No mic disk came back in time; waits for the boot drive again.
    case notBack(Job)
    /// The stock firmware is for the other mic than the boot drive's; waits for the user.
    case mismatch(Job, BootDrive)
    case failed(String)
    /// The picked file isn't Teenage Engineering's firmware; nothing was flashed.
    case refused(String)
  }
  /// How long after the boot drive goes Tinktone waits for the mic disk (decided 2026-12-17;
  /// two flashes took 4.1 s and 4.0 s).
  static let comeBackTime: TimeInterval = 20

  private(set) var state = State.idle {
    didSet { if state != oldValue { changed?(state) } }
  }
  var changed: ((State) -> Void)?
  /// Reads the .uf2 the app carries, only when it goes onto the mic.
  private let tinktone: () -> Data?
  private let copy: (Data, String, BootDrive) throws -> Void
  private let work: (@escaping () -> Void) -> Void
  private let main: (@escaping () -> Void) -> Void
  private let after: (TimeInterval, @escaping () -> Void) -> Void
  /// The boot drive the file went onto, and whether it has gone since.
  private var drive: BootDrive?
  private var driveGone = false
  /// Rises with every flash, so a timer from an earlier one does nothing.
  private var flashNumber = 0

  init(
    tinktone: @escaping () -> Data?, copy: @escaping (Data, String, BootDrive) throws -> Void,
    work: @escaping (@escaping () -> Void) -> Void,
    main: @escaping (@escaping () -> Void) -> Void,
    after: @escaping (TimeInterval, @escaping () -> Void) -> Void
  ) {
    self.tinktone = tinktone
    self.copy = copy
    self.work = work
    self.main = main
    self.after = after
  }

  /// The user's click: from now on the boot drive gets the file of `job`.
  func listen(_ job: Job) {
    flashNumber += 1
    state = .waiting(job)
  }

  /// Settings → Mic → Restore → Stock firmware from a file…: the file the user picked.
  func listen(stockFileAt url: URL) {
    do {
      let data = try Data(contentsOf: url)
      let firmware = try StockFirmware(uf2: data)
      listen(.stock(StockFile(firmware: firmware, name: url.lastPathComponent, data: data)))
    } catch {
      flashNumber += 1
      state = .refused(error.localizedDescription)
    }
  }

  /// The user goes on with the stock firmware for the other mic.
  func goOn() {
    if case .mismatch(let job, let drive) = state { flash(job, onto: drive) }
  }

  func cancel() {
    flashNumber += 1
    state = .idle
  }

  func mounted(_ volume: URL) {
    switch state {
    case .waiting(let job), .notBack(let job):
      guard let drive = BootDrive.find(volume) else { return }
      if case .stock(let file) = job, file.firmware.mic != drive.mic {
        state = .mismatch(job, drive)
      } else {
        flash(job, onto: drive)
      }
    case .restarting(let job):
      if comesBack(job, volume) { state = .idle }
    default: break
    }
  }

  /// The boot drive going is the mic restarting with the new file, even while the copy hasn't
  /// returned yet: from then on the mic disk has 20 seconds to come back.
  func unmounted(_ volume: URL) {
    guard let drive, volume.path == drive.root.path else { return }
    switch state {
    case .copying(let job), .restarting(let job):
      driveGone = true
      let number = flashNumber
      after(Self.comeBackTime) { [weak self] in
        guard let self, self.flashNumber == number, self.state == .restarting(job) else { return }
        self.state = .notBack(job)
      }
    default: break
    }
  }

  private func flash(_ job: Job, onto drive: BootDrive) {
    let data: Data
    let name: String
    switch job {
    case .tinktone:
      guard let tinktone = tinktone() else {
        return state = .failed("This build of Tinktone carries no firmware.")
      }
      (data, name) = (tinktone, "Tinktone.uf2")
    case .stock(let file):
      (data, name) = (file.data, file.name)
    }
    flashNumber += 1
    self.drive = drive
    driveGone = false
    state = .copying(job)
    let copy = self.copy
    let number = flashNumber
    work { [weak self] in
      var failure: Error?
      do { try copy(data, name, drive) } catch { failure = error }
      self?.main {
        guard let self, self.flashNumber == number else { return }
        // Once the mic has the whole file it restarts, and closing the file can fail.
        if let failure, !self.driveGone {
          self.state = .failed(
            "Couldn’t copy the firmware onto \(drive.root.lastPathComponent): "
              + failure.localizedDescription)
        } else {
          self.state = .restarting(job)
        }
      }
    }
  }

  /// Whether `volume` is the mic disk the job's firmware brings.
  private func comesBack(_ job: Job, _ volume: URL) -> Bool {
    switch job {
    case .tinktone: return MicDisk.find(in: [volume]) != nil
    case .stock:
      if case .stock = OtherFirmware.find(in: [volume]) { return true }
      return false
    }
  }
}

/// What Settings → Mic says about a mic on other firmware than Tinktone's.
func otherFirmwareNote(_ firmware: OtherFirmware) -> String {
  let only = " Tinktone works only with the Tinktone firmware."
  switch firmware {
  case .stock: return "The mic runs Teenage Engineering’s firmware." + only
  case .circuitPython: return "The mic runs CircuitPython without the Tinktone firmware." + only
  }
}

/// What Settings → Mic says during a flash, or nil.
func micFlashNote(_ state: MicFlash.State) -> String? {
  func mic(_ mic: BootDrive.Mic) -> String { mic == .fxMic ? "FX MIC" : "Ting" }
  switch state {
  case .idle: return nil
  case .waiting(let job):
    let what: String
    switch job {
    case .tinktone: what = "installs the Tinktone firmware"
    case .stock(let file):
      what =
        "flashes Teenage Engineering’s firmware \(file.firmware.version) for the "
        + mic(file.firmware.mic)
    }
    return "Fully squeeze the handle and double-click the small button above the USB port. "
      + "Tinktone then \(what). Flashing erases the mic disk and the files on it. Keep the "
      + "handle fully squeezed until the mic restarts."
  case .copying: return "Copying the firmware onto the boot drive. Keep the handle fully squeezed."
  case .restarting: return "Keep the handle fully squeezed until the mic restarts."
  case .notBack:
    return "The mic didn’t come back. To try again, fully squeeze the handle and double-click "
      + "the small button above the USB port."
  case .mismatch(let job, let drive):
    guard case .stock(let file) = job else { return nil }
    return "This firmware is for the \(mic(file.firmware.mic)), but the boot drive is "
      + "\(drive.root.lastPathComponent), the \(mic(drive.mic))’s. Whether that does any harm "
      + "isn’t known."
  case .failed(let reason): return "The flash failed. " + reason
  case .refused(let reason): return reason + " Nothing was flashed."
  }
}

/// Writes `data` as a new file on the boot drive, which flashes the mic once it has all of it.
func copyToBootDrive(_ data: Data, named name: String, onto drive: BootDrive) throws {
  func failure() -> Failure { Failure(String(cString: strerror(errno)) + ".") }
  let file = open(drive.root.appendingPathComponent(name).path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
  guard file >= 0 else { throw failure() }
  defer { close(file) }
  try data.withUnsafeBytes { bytes in
    var written = 0
    while written < bytes.count {
      let count = Darwin.write(file, bytes.baseAddress! + written, bytes.count - written)
      guard count > 0 else { throw failure() }
      written += count
    }
  }
  guard fsync(file) == 0 else { throw failure() }
}
