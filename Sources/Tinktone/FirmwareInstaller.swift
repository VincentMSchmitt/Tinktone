import Foundation

/// A firmware version in semantic versioning: three whole numbers, such as 0.2.0.
struct FirmwareVersion: Comparable {
  let numbers: [Int]
  init?(_ text: String) {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3,
      parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) })
    else { return nil }
    numbers = parts.compactMap { Int($0) }
    guard numbers.count == 3 else { return nil }
  }
  static func < (a: Self, b: Self) -> Bool { a.numbers.lexicographicallyPrecedes(b.numbers) }
}

/// Whether the mic's firmware is older than the one Tinktone carries. Unknown versions aren't.
func firmwareIsOlder(_ mic: String?, than bundled: String?) -> Bool {
  guard let mic = mic.flatMap(FirmwareVersion.init),
    let bundled = bundled.flatMap(FirmwareVersion.init)
  else { return false }
  return mic < bundled
}

/// The Tinktone firmware's files by their path on the mic disk: the modules next to code.py and
/// everything in lib/. packaging/build-swift.sh puts the same files into the app.
struct FirmwareSet {
  let files: [String: Data]

  /// The version that protocol.py names, such as "0.2.0".
  var version: String? {
    guard let text = files["protocol.py"].map({ String(decoding: $0, as: UTF8.self) }) else {
      return nil
    }
    for line in text.split(separator: "\n") where line.hasPrefix("FIRMWARE_VERSION = \"") {
      let value = line.dropFirst("FIRMWARE_VERSION = \"".count).prefix { $0 != "\"" }
      return String(value)
    }
    return nil
  }

  /// The firmware in the app, or nil when this build carries none (such as `swift run`).
  static var bundled: FirmwareSet? {
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Firmware") else {
      return nil
    }
    return try? load(from: folder)
  }

  static func load(from folder: URL) throws -> FirmwareSet {
    var files = [String: Data]()
    for name in try fm.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".py") {
      files[name] = try Data(contentsOf: folder.appendingPathComponent(name))
    }
    let lib = folder.appendingPathComponent("lib")
    if let walk = fm.enumerator(atPath: lib.path) {
      for case let path as String in walk {
        let url = lib.appendingPathComponent(path)
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), !path.contains("__pycache__"), !name.hasSuffix(".pyc"),
          (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { continue }
        files["lib/" + path] = try Data(contentsOf: url)
      }
    }
    guard !files.isEmpty else { throw Failure("No firmware in \(folder.path).") }
    return FirmwareSet(files: files)
  }
}

/// What an update copies onto the mic disk: the files that differ, code.py last, so that
/// CircuitPython, should it restart code.py while the files arrive, starts the old one.
struct FirmwarePlan {
  let copies: [String]
  /// A new boot.py runs only at the next power-on.
  let bootChanged: Bool
  /// The size of each copied file and of the file it replaces (0 if none), in the order of copies.
  private let sizes: [(new: Int, old: Int)]
  /// The size of the "._" file macOS writes next to each file while it is copied.
  static let appleDoubleSize = 4096

  init(firmware: FirmwareSet, disk: [String: Data]) {
    let changed = firmware.files.filter { disk[$0.key] != $0.value }.keys
    copies = Self.codeLast(Array(changed))
    bootChanged = changed.contains("boot.py")
    sizes = copies.map { (firmware.files[$0]?.count ?? 0, disk[$0]?.count ?? 0) }
  }
  /// The paths in order, code.py last.
  static func codeLast(_ paths: [String]) -> [String] {
    paths.filter { $0 != "code.py" }.sorted() + paths.filter { $0 == "code.py" }
  }

  /// The most free space the copy takes from the disk at any moment, on a disk that gives files
  /// whole `cluster`-byte clusters. While a file is copied the disk holds the larger of the old
  /// and the new file, and the "._" file.
  func spaceNeeded(cluster: Int) -> Int {
    func onDisk(_ bytes: Int) -> Int { (bytes + cluster - 1) / cluster * cluster }
    var used = 0
    var most = 0
    for size in sizes {
      let after = used + onDisk(size.new) - onDisk(size.old)
      most = max(most, max(used, after) + onDisk(Self.appleDoubleSize))
      used = after
    }
    return most
  }

  /// How many bytes the copy needs beyond what is free.
  func missing(in space: DiskSpace) -> Int {
    max(0, spaceNeeded(cluster: space.cluster) - space.free)
  }
}

/// The free space on a disk, and the size of the clusters it gives files.
struct DiskSpace: Equatable {
  let free: Int
  let cluster: Int
}

/// The mic disk, where the firmware's files live.
struct MicDisk {
  static let name = "TINKTONE"
  static let board = "Board ID:teenage_engineering_ep2350"
  let root: URL

  /// The mounted volume named TINKTONE whose boot_out.txt names the EP-2350.
  static func find(in volumes: [URL]) -> MicDisk? {
    volumes.first { $0.lastPathComponent == name && namesMic($0) }.map(MicDisk.init)
  }
  /// Whether the volume's boot_out.txt, which CircuitPython writes, names the EP-2350.
  static func namesMic(_ volume: URL) -> Bool {
    let bootOut = (try? Data(contentsOf: volume.appendingPathComponent("boot_out.txt")))
      .map { String(decoding: $0, as: UTF8.self) }
    return bootOut?.split(whereSeparator: \.isNewline).contains { $0 == board } == true
  }
  static func mounted() -> MicDisk? {
    find(
      in: fm.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes])
        ?? [])
  }

  /// The free space on the disk, or nil when macOS can't tell.
  func space() -> DiskSpace? {
    var info = statfs()
    guard statfs(root.path, &info) == 0, info.f_bsize > 0 else { return nil }
    return DiskSpace(free: Int(info.f_bavail) * Int(info.f_bsize), cluster: Int(info.f_bsize))
  }

  /// The files at `paths` that are on the disk.
  func read(_ paths: [String]) -> [String: Data] {
    var files = [String: Data]()
    for path in paths {
      if let data = try? Data(contentsOf: root.appendingPathComponent(path)) { files[path] = data }
    }
    return files
  }

  /// Writes the bytes, waits until the disk has them, and reads them back. macOS gives a file
  /// an app creates the com.apple.provenance attribute, which a FAT disk keeps in a "._" file
  /// next to it; that file goes, so only the firmware's own files are on the mic disk.
  func write(_ data: Data, to path: String) throws {
    try writeBytes(data, to: path)
    let url = root.appendingPathComponent(path)
    let appleDouble = url.deletingLastPathComponent().appendingPathComponent(
      "._" + url.lastPathComponent)
    if unlink(appleDouble.path) != 0 && errno != ENOENT {
      throw posixFailure("remove", "._" + path)
    }
  }
  private func writeBytes(_ data: Data, to path: String) throws {
    let url = root.appendingPathComponent(path)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let file = open(url.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    guard file >= 0 else { throw posixFailure("open", path) }
    defer { close(file) }
    let written = data.withUnsafeBytes { bytes in
      bytes.isEmpty ? 0 : Darwin.write(file, bytes.baseAddress, bytes.count)
    }
    guard written == data.count else { throw posixFailure("write", path) }
    guard fsync(file) == 0 else { throw posixFailure("sync", path) }
    // fsync leaves the bytes in the disk's own cache; this asks the disk to keep them.
    _ = fcntl(file, F_FULLFSYNC)
    guard (try? Data(contentsOf: url)) == data else {
      throw Failure("\(path) on the mic disk doesn’t match what was written.")
    }
  }
  private func posixFailure(_ action: String, _ path: String) -> Failure {
    Failure("Couldn’t \(action) \(path) on the mic disk: \(String(cString: strerror(errno))).")
  }
}

/// Copies of the firmware files that were on the mic disk before an update, newest first.
struct FirmwareBackups {
  /// How many backups are kept.
  static let kept = 5
  static let standard = FirmwareBackups(
    folder: home.appendingPathComponent("Library/Application Support/Tinktone/Mic backup"))
  let folder: URL

  struct Backup: Identifiable {
    var id: URL { folder }
    let folder: URL
    let firmware: String?
    let date: Date
    func files() -> [String: Data] {
      (try? FirmwareSet.load(from: folder.appendingPathComponent("files")))?.files ?? [:]
    }
  }

  /// Saves `files` with the firmware version they make up, then drops the oldest backups.
  func save(_ files: [String: Data], firmware: String?, at date: Date) throws {
    let name = ISO8601DateFormatter.string(
      from: date, timeZone: .current,
      formatOptions: [.withFullDate, .withTime, .withColonSeparatorInTime])
    let backup = folder.appendingPathComponent(name.replacingOccurrences(of: ":", with: "."))
    let disk = MicDisk(root: backup.appendingPathComponent("files"))
    for (path, data) in files {
      let url = disk.root.appendingPathComponent(path)
      try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url)
    }
    var info: [String: Any] = ["date": date.timeIntervalSince1970]
    if let firmware { info["firmware"] = firmware }
    try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
      .write(to: backup.appendingPathComponent("backup.json"))
    for old in list().dropFirst(Self.kept) { try? fm.removeItem(at: old.folder) }
  }

  func list() -> [Backup] {
    let folders = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return folders.compactMap { url -> Backup? in
      guard let data = try? Data(contentsOf: url.appendingPathComponent("backup.json")),
        let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let seconds = info["date"] as? Double
      else { return nil }
      return Backup(
        folder: url, firmware: info["firmware"] as? String,
        date: Date(timeIntervalSince1970: seconds))
    }.sorted { $0.date > $1.date }
  }
}

/// Puts the firmware Tinktone carries onto a mic that runs the Tinktone firmware (ADR 8).
///
/// It backs up the files on the mic disk, asks a mic with protocol 3 or later to pause
/// CircuitPython's reload, copies the changed files, and asks the mic to reload. A mic before
/// protocol 3 restarts code.py by itself once the files are there. A new boot.py runs only at
/// power-on, so then Tinktone ejects the disk and asks the mic to switch off: fully squeezing the
/// handle switches it on with the new firmware. If the copy fails, or the new firmware doesn't
/// answer, the old files go back. A restore puts a backup back the same way.
final class FirmwareUpdate {
  enum State: Equatable {
    case idle
    case updating
    /// The mic switched off for its new boot.py and waits to be fully squeezed.
    case squeeze
    case failed(String)
  }
  /// The protocol version that brought pause, reload and switch off.
  static let pauseProtocol = 3
  /// How long the mic has to answer pause, in seconds.
  static let answerTime: TimeInterval = 3
  /// How often, a second apart, Tinktone asks the restarted mic for its version before it gives
  /// up and puts the old files back.
  static let helloTries = 20

  private(set) var state = State.idle {
    didSet { if state != oldValue { changed?(state) } }
  }
  var changed: ((State) -> Void)?
  /// Called with the new version once the mic runs it.
  var finished: ((String) -> Void)?
  /// Writes one file; tests replace it to make writes fail.
  var writer: (MicDisk, Data, String) throws -> Void = { try $0.write($1, to: $2) }
  /// The free space on the mic disk; tests replace it to fill the disk.
  var space: (MicDisk) -> DiskSpace? = { $0.space() }

  /// The firmware this build carries.
  private let firmware: FirmwareSet
  /// What goes on the mic: the bundled firmware, or a restore point.
  private var target: FirmwareSet
  /// Whether the running or last job put a restore point back.
  private(set) var restoring = false
  private let backups: FirmwareBackups
  private let findDisk: () -> MicDisk?
  private let send: (String) -> Void
  private let unmount: (URL, @escaping (Error?) -> Void) -> Void
  private let work: (@escaping () -> Void) -> Void
  private let main: (@escaping () -> Void) -> Void
  private let after: (TimeInterval, @escaping () -> Void) -> Void

  private enum Step: Equatable {
    case none, preparing, pausing, copying, starting, ejecting, squeeze
  }
  private var step = Step.none
  /// Rises with every step, so a timer from an earlier step does nothing.
  private var stepNumber = 0
  private var disk: MicDisk?
  private var plan: FirmwarePlan?
  private var before = [String: Data]()
  private var paused = false
  private var helloCount = 0

  init(
    firmware: FirmwareSet, backups: FirmwareBackups, findDisk: @escaping () -> MicDisk?,
    send: @escaping (String) -> Void,
    unmount: @escaping (URL, @escaping (Error?) -> Void) -> Void,
    work: @escaping (@escaping () -> Void) -> Void,
    main: @escaping (@escaping () -> Void) -> Void,
    after: @escaping (TimeInterval, @escaping () -> Void) -> Void
  ) {
    self.firmware = firmware
    target = firmware
    self.backups = backups
    self.findDisk = findDisk
    self.send = send
    self.unmount = unmount
    self.work = work
    self.main = main
    self.after = after
  }

  var version: String? { firmware.version }
  var running: Bool { step != .none }

  /// Starts the update of a mic that answered hello with `protocolVersion` and `firmware`, or,
  /// with `backup`, puts that restore point back the same way.
  func start(
    protocolVersion: Int, firmware micFirmware: String, restoring backup: FirmwareSet? = nil
  ) {
    guard !running else { return }
    target = backup ?? firmware
    restoring = backup != nil
    state = .updating
    go(.preparing)
    let paths = Array(Set(firmware.files.keys).union(target.files.keys))
    let backups = self.backups
    let findDisk = self.findDisk
    let space = self.space
    let target = self.target
    let what = restoring ? "The restore point" : "The new firmware"
    work { [weak self] in
      var outcome: Result<(MicDisk, [String: Data]), Error>
      if let disk = findDisk() {
        let before = disk.read(paths)
        // A copy that runs out of space can leave the mic disk with files that are neither
        // the old nor the new ones (#28), so nothing starts unless all of it fits.
        let plan = FirmwarePlan(firmware: target, disk: before)
        let missing = space(disk).map { plan.missing(in: $0) }
        if let missing, missing > 0 {
          outcome = .failure(
            Failure(
              "\(what) doesn’t fit on the mic disk: it needs \((missing + 1023) / 1024) KB more "
                + "than is free. Nothing was changed."))
        } else {
          do {
            try backups.save(before, firmware: micFirmware, at: Date())
            outcome = .success((disk, before))
          } catch {
            outcome = .failure(
              Failure("Couldn’t back up the mic’s files: \(error.localizedDescription)"))
          }
        }
      } else {
        outcome = .failure(
          Failure(
            "The mic disk TINKTONE isn’t on this Mac. Plug in the mic’s USB cable and try again."))
      }
      self?.main { self?.prepared(outcome, protocolVersion: protocolVersion) }
    }
  }

  private func prepared(_ outcome: Result<(MicDisk, [String: Data]), Error>, protocolVersion: Int) {
    switch outcome {
    case .failure(let error): fail(error.localizedDescription)
    case .success(let (disk, before)):
      self.disk = disk
      self.before = before
      plan = FirmwarePlan(firmware: target, disk: before)
      if protocolVersion >= Self.pauseProtocol {
        go(.pausing)
        send("pause")
        let number = stepNumber
        after(Self.answerTime) { [weak self] in
          guard let self, self.stepNumber == number else { return }
          self.fail("The mic didn’t answer. Nothing was changed.")
        }
      } else {
        copy()
      }
    }
  }

  /// A line the mic answered on its settings port.
  func heard(_ reply: MicReply) {
    switch (step, reply) {
    case (.pausing, .paused):
      paused = true
      copy()
    case (.pausing, .error(let reason)):
      fail("The mic refused the \(restoring ? "restore" : "update"): " + reason)
    case (.starting, .hello(let version, _)), (.squeeze, .hello(let version, _)):
      guard target.version == nil || version == target.version else { return }
      if step == .starting && plan?.bootChanged == true {
        switchOff()
      } else {
        done(version)
      }
    default: break
    }
  }

  private func copy() {
    guard let disk, let plan else { return }
    go(.copying)
    let files = target.files
    let before = self.before
    let writer = self.writer
    work { [weak self] in
      var failure: String?
      do {
        for path in plan.copies { try writer(disk, files[path]!, path) }
      } catch {
        failure =
          error.localizedDescription + " "
          + Self.putBack(plan.copies, from: before, on: disk, with: writer)
      }
      self?.main { self?.copied(failure) }
    }
  }

  private func copied(_ failure: String?) {
    if let failure {
      if paused { send("reload") }
      return fail(failure)
    }
    if paused && plan?.bootChanged == true {
      return switchOff()
    }
    go(.starting)
    if paused { send("reload") }
    helloCount = 0
    askForVersion()
  }

  /// Asks the restarted mic for its version, a second apart, until it runs the new firmware.
  private func askForVersion() {
    let number = stepNumber
    after(1) { [weak self] in
      guard let self, self.stepNumber == number, self.step == .starting else { return }
      self.helloCount += 1
      if self.helloCount >= Self.helloTries { return self.giveUp() }
      self.send("hello")
      self.askForVersion()
    }
  }

  private func giveUp() {
    guard let disk, let plan else { return }
    go(.copying)
    let before = self.before
    let writer = self.writer
    work { [weak self] in
      let note = Self.putBack(plan.copies, from: before, on: disk, with: writer)
      let started = self?.restoring == true ? "The restored firmware" : "The new firmware"
      self?.main { self?.fail(started + " didn’t start. " + note) }
    }
  }

  private func switchOff() {
    guard let disk else { return }
    go(.ejecting)
    // Ejected first, so macOS doesn't warn that the disk left without being ejected.
    unmount(disk.root) { [weak self] _ in
      self?.main {
        guard let self, self.step == .ejecting else { return }
        self.go(.squeeze)
        self.state = .squeeze
        self.send("switch off")
      }
    }
  }

  /// Writes back what was at `paths` before the update where the mic disk now holds something
  /// else, and says how that went. A file that can't be written back doesn't stop the others
  /// (#30). A file that is new with the update stays: the old code doesn't import it.
  private static func putBack(
    _ paths: [String], from before: [String: Data], on disk: MicDisk,
    with writer: (MicDisk, Data, String) throws -> Void
  ) -> String {
    var failures = [String]()
    for path in FirmwarePlan.codeLast(paths) {
      guard let data = before[path], disk.read([path])[path] != data else { continue }
      do {
        try writer(disk, data, path)
      } catch {
        failures.append("The old \(path) couldn’t be put back: \(error.localizedDescription)")
      }
    }
    guard !failures.isEmpty else { return "The old files are back on the mic." }
    return failures.joined(separator: " ")
      + " A copy is in ~/Library/Application Support/Tinktone/Mic backup."
  }

  private func go(_ next: Step) {
    step = next
    stepNumber += 1
  }

  private func done(_ version: String) {
    reset()
    state = .idle
    finished?(version)
  }

  private func fail(_ reason: String) {
    reset()
    state = .failed(reason)
  }

  private func reset() {
    go(.none)
    disk = nil
    plan = nil
    before = [:]
    paused = false
  }
}
