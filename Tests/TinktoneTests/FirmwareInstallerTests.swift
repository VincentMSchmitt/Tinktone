import Foundation
import Testing

@testable import Tinktone

/// A folder in the temporary directory, removed when the test is done with it.
final class Scratch {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("tinktone-tests-" + UUID().uuidString)
  init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
  deinit { try? FileManager.default.removeItem(at: url) }
  /// Writes `files` below `folder`, creating folders on the way.
  @discardableResult func put(_ files: [String: String], in folder: String) -> URL {
    let root = url.appendingPathComponent(folder)
    for (path, text) in files {
      let file = root.appendingPathComponent(path)
      try! FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try! Data(text.utf8).write(to: file)
    }
    return root
  }
}

let micBootOut = """
  Adafruit CircuitPython 11.0.0 on 2026-12-08; Teenage Engineering ting fx EP-2350 with rp2350a
  Board ID:teenage_engineering_ep2350
  """

func data(_ files: [String: String]) -> [String: Data] { files.mapValues { Data($0.utf8) } }

@Suite struct FirmwareVersionTests {
  @Test func versionsCompareNumberByNumber() {
    #expect(FirmwareVersion("0.1.1")! < FirmwareVersion("0.2.0")!)
    #expect(FirmwareVersion("0.9.0")! < FirmwareVersion("0.10.0")!)
    #expect(FirmwareVersion("1.0.0")! > FirmwareVersion("0.99.99")!)
    #expect(FirmwareVersion("0.2.0")! == FirmwareVersion("0.2.0")!)
  }

  @Test func onlyThreeWholeNumbersAreAVersion() {
    for text in ["", "1", "0.2", "0.2.0.1", "0.2.x", "0.2.0-beta", "v0.2.0", "-1.0.0"] {
      #expect(FirmwareVersion(text) == nil, "\(text)")
    }
  }

  @Test func onlyAnOlderMicIsOfferedTheUpdate() {
    #expect(firmwareIsOlder("0.1.1", than: "0.2.0"))
    #expect(!firmwareIsOlder("0.2.0", than: "0.2.0"))
    #expect(!firmwareIsOlder("0.3.0", than: "0.2.0"))
    #expect(!firmwareIsOlder(nil, than: "0.2.0"))
    #expect(!firmwareIsOlder("0.1.1", than: nil))
    #expect(!firmwareIsOlder("odd", than: "0.2.0"))
  }
}

@Suite struct FirmwareSetTests {
  /// The repository's firmware folder.
  let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("firmware")

  @Test func theSetIsTheTopLevelModulesAndTheLibraries() throws {
    let firmware = try FirmwareSet.load(from: repository)
    let paths = Set(firmware.files.keys)
    for path in [
      "boot.py", "code.py", "mic.py", "protocol.py", "settings.py",
      "lib/adafruit_nau88l21.py", "lib/adafruit_register/i2c_bit.py",
      "lib/adafruit_register/LICENSE",
    ] {
      #expect(paths.contains(path), "\(path)")
    }
    #expect(!paths.contains { $0.hasPrefix("tests/") || $0 == "README.md" })
    #expect(!paths.contains { $0.contains("__pycache__") || $0.hasSuffix(".pyc") })
  }

  @Test func theVersionIsTheOneProtocolPyNames() throws {
    let firmware = try FirmwareSet.load(from: repository)
    let protocolText = String(decoding: firmware.files["protocol.py"]!, as: UTF8.self)
    #expect(firmware.version != nil)
    #expect(protocolText.contains("FIRMWARE_VERSION = \"\(firmware.version!)\""))
    #expect(FirmwareSet(files: data(["protocol.py": "PROTOCOL_VERSION = 3\n"])).version == nil)
  }
}

@Suite struct FirmwarePlanTests {
  let firmware = FirmwareSet(
    files: data([
      "boot.py": "boot 2", "code.py": "code 2", "mic.py": "mic 1", "lib/a.py": "a 2",
    ]))

  @Test func onlyChangedOrMissingFilesAreCopiedAndCodePyLast() {
    let plan = FirmwarePlan(
      firmware: firmware,
      disk: data([
        "boot.py": "boot 2", "code.py": "code 1", "mic.py": "mic 1",
      ]))
    #expect(plan.copies == ["lib/a.py", "code.py"])
    #expect(!plan.bootChanged)
  }

  @Test func aChangedBootPyIsNoticed() {
    let plan = FirmwarePlan(
      firmware: firmware,
      disk: data([
        "boot.py": "boot 1", "code.py": "code 2", "mic.py": "mic 1", "lib/a.py": "a 2",
      ]))
    #expect(plan.copies == ["boot.py"])
    #expect(plan.bootChanged)
  }

  @Test func aMicThatIsUpToDateNeedsNothing() {
    let plan = FirmwarePlan(firmware: firmware, disk: firmware.files)
    #expect(plan.copies.isEmpty)
    #expect(plan.spaceNeeded(cluster: 512) == 0)
  }

  /// `count` bytes of one letter.
  func bytes(_ count: Int) -> Data { Data(repeating: 0x61, count: count) }

  @Test func eachFileTakesWholeClustersAndTheAppleDoubleFileWhileItIsCopied() {
    // code.py grows from one 512-byte cluster to two; macOS writes a 4096-byte "._" file too.
    let plan = FirmwarePlan(
      firmware: FirmwareSet(files: ["code.py": bytes(600)]), disk: ["code.py": bytes(100)])
    #expect(plan.spaceNeeded(cluster: 512) == 512 + 4096)
    let newFile = FirmwarePlan(firmware: FirmwareSet(files: ["lib/a.py": bytes(1)]), disk: [:])
    #expect(newFile.spaceNeeded(cluster: 512) == 512 + 4096)
  }

  @Test func aFileThatShrinksFirstMakesRoomForOneThatGrowsLater() {
    // a.py goes from four clusters to one before b.py goes from one to nine.
    let plan = FirmwarePlan(
      firmware: FirmwareSet(files: ["a.py": bytes(100), "b.py": bytes(4500)]),
      disk: ["a.py": bytes(2000), "b.py": bytes(100)])
    #expect(plan.copies == ["a.py", "b.py"])
    #expect(plan.spaceNeeded(cluster: 512) == -1536 + 4096 + 4096)
  }

  @Test func aCopyThatOnlyShrinksStillNeedsRoomForTheAppleDoubleFile() {
    let plan = FirmwarePlan(
      firmware: FirmwareSet(files: ["a.py": bytes(100)]), disk: ["a.py": bytes(9000)])
    #expect(plan.spaceNeeded(cluster: 512) == 4096)
    #expect(plan.missing(in: DiskSpace(free: 0, cluster: 512)) == 4096)
  }

  @Test func whatIsMissingIsWhatIsNeededLessWhatIsFree() {
    let plan = FirmwarePlan(
      firmware: FirmwareSet(files: ["code.py": bytes(600)]), disk: ["code.py": bytes(100)])
    #expect(plan.missing(in: DiskSpace(free: 4608, cluster: 512)) == 0)
    #expect(plan.missing(in: DiskSpace(free: 4000, cluster: 512)) == 608)
  }
}

@Suite struct MicDiskTests {
  @Test func theMicDiskIsFoundByItsNameAndBoard() {
    let scratch = Scratch()
    let other = scratch.put(["boot_out.txt": micBootOut], in: "Other")
    let wrongBoard = scratch.put(["boot_out.txt": "Board ID:raspberry_pi_pico2"], in: "A/TINKTONE")
    let mic = scratch.put(["boot_out.txt": micBootOut], in: "B/TINKTONE")
    #expect(MicDisk.find(in: [other, wrongBoard]) == nil)
    #expect(MicDisk.find(in: [other, wrongBoard, mic])?.root == mic)
    #expect(MicDisk.find(in: [scratch.url.appendingPathComponent("C/TINKTONE")]) == nil)
  }

  @Test func filesAreReadByPathAndMissingOnesLeftOut() {
    let scratch = Scratch()
    let disk = MicDisk(root: scratch.put(["code.py": "x", "lib/a.py": "a"], in: "TINKTONE"))
    #expect(
      disk.read(["code.py", "lib/a.py", "mic.py"]) == data(["code.py": "x", "lib/a.py": "a"]))
  }

  @Test func writingLeavesNoAppleDoubleFileNextToTheFile() throws {
    // macOS keeps the extended attributes of a new file on a FAT disk in a "._" file.
    let scratch = Scratch()
    let root = scratch.put(["._code.py": "attributes", "lib/._a.py": "attributes"], in: "TINKTONE")
    let disk = MicDisk(root: root)
    try disk.write(Data("new".utf8), to: "code.py")
    try disk.write(Data("a".utf8), to: "lib/a.py")
    #expect(disk.read(["._code.py", "lib/._a.py"]).isEmpty)
  }

  @Test func writingReplacesAFileAndCreatesItsFolder() throws {
    let scratch = Scratch()
    let disk = MicDisk(root: scratch.put(["code.py": "old and longer"], in: "TINKTONE"))
    try disk.write(Data("new".utf8), to: "code.py")
    try disk.write(Data("lib".utf8), to: "lib/adafruit_register/i2c_bit.py")
    #expect(
      disk.read(["code.py", "lib/adafruit_register/i2c_bit.py"])
        == data(["code.py": "new", "lib/adafruit_register/i2c_bit.py": "lib"]))
  }
}

@Suite struct FirmwareBackupTests {
  @Test func aBackupKeepsTheFilesTheirVersionAndTime() throws {
    let scratch = Scratch()
    let backups = FirmwareBackups(folder: scratch.url.appendingPathComponent("Mic backup"))
    let date = Date(timeIntervalSince1970: 1_797_000_000)
    try backups.save(data(["code.py": "1", "lib/a.py": "a"]), firmware: "0.1.1", at: date)
    let saved = backups.list()
    #expect(saved.count == 1)
    #expect(saved.first?.firmware == "0.1.1")
    #expect(saved.first?.date == date)
    #expect(saved.first?.files() == data(["code.py": "1", "lib/a.py": "a"]))
  }

  @Test func onlyTheNewestFiveAreKept() throws {
    let scratch = Scratch()
    let backups = FirmwareBackups(folder: scratch.url)
    for day in 0..<7 {
      try backups.save(
        data(["code.py": "\(day)"]), firmware: "0.1.\(day)",
        at: Date(timeIntervalSince1970: 1_797_000_000 + Double(day) * 86400))
    }
    #expect(backups.list().map(\.firmware) == ["0.1.6", "0.1.5", "0.1.4", "0.1.3", "0.1.2"])
  }
}

/// Plays the mic and the Mac around a firmware update: the disk is a folder, the settings port a
/// list of lines, and time moves only when a test says so.
final class UpdateBench {
  let scratch = Scratch()
  var sent = [String]()
  var unmounted = [URL]()
  var timers = [(TimeInterval, () -> Void)]()
  var states = [FirmwareUpdate.State]()
  var finished = [String]()
  var failWrites = false
  /// Every file Tinktone tried to write, in order.
  var attempts = [String]()
  /// Whether a write to a path fails, as a locked file's does.
  var refuse: (String) -> Bool = { _ in false }
  /// Whether the serial console restarts the mic after an install.
  var consoleWorks = true
  var restarts = 0
  /// Whether the disk shows as TINKTONE, as after an install and a full squeeze, or as CIRCUITPY.
  var tinktone: Bool
  let diskRoot: URL
  let update: FirmwareUpdate

  /// With `circuitPy`, the disk is a CIRCUITPY disk, which only an install finds.
  init(
    disk: [String: String], firmware: [String: String], diskFound: Bool = true,
    circuitPy: Bool = false
  ) {
    tinktone = !circuitPy
    diskRoot = scratch.put(
      disk.merging(["boot_out.txt": micBootOut]) { a, _ in a },
      in: circuitPy ? MicDisk.circuitPyName : MicDisk.name)
    let root = diskRoot
    let bench = Unowned()
    update = FirmwareUpdate(
      firmware: FirmwareSet(files: data(firmware)),
      backups: FirmwareBackups(folder: scratch.url.appendingPathComponent("Mic backup")),
      findDisk: { diskFound && bench.value?.tinktone == true ? MicDisk(root: root) : nil },
      send: { bench.value?.sent.append($0) },
      unmount: { url, done in
        bench.value?.unmounted.append(url)
        done(nil)
      },
      work: { $0() },
      main: { $0() },
      after: { seconds, action in bench.value?.timers.append((seconds, action)) },
      findCircuitPy: { diskFound && bench.value?.tinktone == false ? MicDisk(root: root) : nil },
      restart: { done in
        bench.value?.restarts += 1
        done(bench.value?.consoleWorks == true)
      }
    )
    bench.value = self
    update.changed = { [unowned self] in states.append($0) }
    update.finished = { [unowned self] in finished.append($0) }
    update.writer = { [unowned self] disk, data, path in
      attempts.append(path)
      if refuse(path) {
        throw Failure("Couldn’t open \(path) on the mic disk: Operation not permitted.")
      }
      if failWrites && path == "code.py" {
        failWrites = false
        throw Failure("The disk is full.")
      }
      try disk.write(data, to: path)
    }
  }
  final class Unowned { weak var value: UpdateBench? }

  var disk: [String: String] {
    MicDisk(root: diskRoot).read(["boot.py", "code.py", "mic.py", "protocol.py"])
      .mapValues { String(decoding: $0, as: UTF8.self) }
  }
  /// Whether the file or folder at `path` is on the disk.
  func has(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: diskRoot.appendingPathComponent(path).path)
  }
  var backups: [FirmwareBackups.Backup] {
    FirmwareBackups(folder: scratch.url.appendingPathComponent("Mic backup")).list()
  }
  /// Fires the timers that are due, as if time had passed.
  func wait() {
    let due = timers
    timers = []
    for (_, action) in due { action() }
  }
}

@Suite struct FirmwareUpdateTests {
  let new = [
    "boot.py": "boot 1", "code.py": "code 2", "protocol.py": "FIRMWARE_VERSION = \"0.2.0\"",
  ]
  let old = [
    "boot.py": "boot 1", "code.py": "code 1", "protocol.py": "FIRMWARE_VERSION = \"0.1.1\"",
  ]

  @Test func aMicThatCanPauseIsPausedUpdatedAndReloaded() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    #expect(bench.sent == ["pause"])
    #expect(bench.disk["code.py"] == "code 1")
    bench.update.heard(.paused)
    #expect(bench.disk == new)
    #expect(bench.sent == ["pause", "reload"])
    bench.update.heard(.reloading)
    bench.update.heard(.hello(firmware: "0.2.0", protocolVersion: 3))
    #expect(bench.update.state == .idle)
    #expect(bench.finished == ["0.2.0"])
    #expect(bench.unmounted.isEmpty)
  }

  @Test func theOldFilesAreBackedUpFirst() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    let backups = FirmwareBackups(folder: bench.scratch.url.appendingPathComponent("Mic backup"))
    #expect(backups.list().first?.firmware == "0.1.1")
    #expect(backups.list().first?.files() == data(old))
  }

  @Test func anOlderMicIsCopiedToWithoutPausingAndAskedUntilItRuns() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.start(protocolVersion: 2, firmware: "0.1.1")
    #expect(bench.disk == new)
    #expect(bench.sent.isEmpty)
    bench.wait()
    #expect(bench.sent == ["hello"])
    bench.update.heard(.hello(firmware: "0.1.1", protocolVersion: 2))
    bench.wait()
    #expect(bench.sent == ["hello", "hello"])
    bench.update.heard(.hello(firmware: "0.2.0", protocolVersion: 3))
    #expect(bench.update.state == .idle)
    #expect(bench.finished == ["0.2.0"])
  }

  @Test func aNewBootPyEjectsTheDiskSwitchesTheMicOffAndWaitsForTheSqueeze() {
    var changedBoot = new
    changedBoot["boot.py"] = "boot 2"
    let bench = UpdateBench(disk: old, firmware: changedBoot)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.paused)
    #expect(bench.unmounted == [bench.diskRoot])
    #expect(bench.sent == ["pause", "switch off"])
    #expect(bench.update.state == .squeeze)
    bench.wait()
    #expect(bench.update.state == .squeeze)
    bench.update.heard(.hello(firmware: "0.2.0", protocolVersion: 3))
    #expect(bench.update.state == .idle)
    #expect(bench.finished == ["0.2.0"])
  }

  @Test func anOlderMicWithANewBootPyIsSwitchedOffOnceItRunsTheNewCode() {
    var changedBoot = new
    changedBoot["boot.py"] = "boot 2"
    let bench = UpdateBench(disk: old, firmware: changedBoot)
    bench.update.start(protocolVersion: 2, firmware: "0.1.1")
    bench.wait()
    bench.update.heard(.hello(firmware: "0.2.0", protocolVersion: 3))
    #expect(bench.unmounted == [bench.diskRoot])
    #expect(bench.sent == ["hello", "switch off"])
    #expect(bench.update.state == .squeeze)
  }

  @Test func aFailedCopyPutsTheOldFilesBackAndSaysWhy() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.failWrites = true
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.paused)
    #expect(bench.disk == old)
    #expect(bench.sent == ["pause", "reload"])
    #expect(bench.update.state == .failed("The disk is full. The old files are back on the mic."))
    #expect(bench.finished.isEmpty)
  }

  @Test func firmwareThatDoesNotFitIsNeitherCopiedNorAnnounced() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.space = { _ in DiskSpace(free: 1000, cluster: 512) }
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    #expect(bench.disk == old)
    #expect(bench.sent.isEmpty)
    #expect(
      bench.update.state
        == .failed(
          "The new firmware doesn’t fit on the mic disk: it needs 4 KB more than is free. "
            + "Nothing was changed."))
    let backups = FirmwareBackups(folder: bench.scratch.url.appendingPathComponent("Mic backup"))
    #expect(backups.list().isEmpty)
  }

  @Test func firmwareThatFitsExactlyIsCopied() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.space = { _ in DiskSpace(free: 4096, cluster: 512) }
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.paused)
    #expect(bench.disk == new)
  }

  @Test func aCopyThatFailsPartwayPutsBackOnlyTheFilesItChanged() {
    // mic.py is copied, then protocol.py can't be opened and keeps its old bytes.
    var three = new
    three["mic.py"] = "mic 2"
    let bench = UpdateBench(disk: old.merging(["mic.py": "mic 1"]) { a, _ in a }, firmware: three)
    bench.refuse = { $0 == "protocol.py" }
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.paused)
    #expect(bench.attempts == ["mic.py", "protocol.py", "mic.py"])
    #expect(bench.disk == old.merging(["mic.py": "mic 1"]) { a, _ in a })
    #expect(
      bench.update.state
        == .failed(
          "Couldn’t open protocol.py on the mic disk: Operation not permitted. "
            + "The old files are back on the mic."))
  }

  @Test func aFileThatCanNotBePutBackDoesNotStopTheOthers() {
    // mic.py and protocol.py are copied, code.py fails; then mic.py can't be written again.
    var three = new
    three["mic.py"] = "mic 2"
    let bench = UpdateBench(disk: old.merging(["mic.py": "mic 1"]) { a, _ in a }, firmware: three)
    bench.failWrites = true
    bench.refuse = { [unowned bench] path in
      path == "mic.py" && bench.attempts.filter { $0 == path }.count > 1
    }
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.paused)
    #expect(bench.disk["protocol.py"] == old["protocol.py"])
    #expect(bench.disk["mic.py"] == "mic 2")
    #expect(
      bench.update.state
        == .failed(
          "The disk is full. The old mic.py couldn’t be put back: Couldn’t open mic.py on the mic "
            + "disk: Operation not permitted. A copy is in "
            + "~/Library/Application Support/Tinktone/Mic backup."))
  }

  @Test func aMicThatDoesNotPauseFailsTheUpdateWithoutCopying() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.wait()
    #expect(bench.disk == old)
    #expect(bench.update.state == .failed("The mic didn’t answer. Nothing was changed."))
  }

  @Test func newFirmwareThatDoesNotStartIsReplacedByTheOldOne() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.paused)
    for _ in 0..<FirmwareUpdate.helloTries { bench.wait() }
    #expect(bench.disk == old)
    #expect(
      bench.update.state
        == .failed(
          "The new firmware didn’t start. The old files are back on the mic."))
  }

  @Test func withoutTheMicDiskNothingHappens() {
    let bench = UpdateBench(disk: old, firmware: new, diskFound: false)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    #expect(bench.sent.isEmpty)
    #expect(
      bench.update.state
        == .failed(
          "The mic disk TINKTONE isn’t on this Mac. Plug in the mic’s USB cable and try again."))
  }

  @Test func theMicRefusingToPauseFailsTheUpdate() {
    let bench = UpdateBench(disk: old, firmware: new)
    bench.update.start(protocolVersion: 3, firmware: "0.1.1")
    bench.update.heard(.error("unknown"))
    #expect(bench.disk == old)
    #expect(bench.update.state == .failed("The mic refused the update: unknown"))
  }
}

@Suite struct UpdateRepliesTests {
  @Test func theUpdateRequestsHaveTheirReplies() {
    #expect(MicReply("ok paused") == .paused)
    #expect(MicReply("ok reloading") == .reloading)
    #expect(MicReply("ok switching off") == .switchingOff)
  }
}

@Suite @MainActor struct MicUpdateTests {
  func model(bundled: String) -> (Controller, FakeNotifier) {
    let model = Controller(settings: [:])
    let notifier = FakeNotifier()
    notifier.current = .allowed
    model.notifier = notifier
    model.refreshNotifications()
    model.useFirmware(
      FirmwareSet(files: data(["protocol.py": "FIRMWARE_VERSION = \"\(bundled)\"\n"])))
    return (model, notifier)
  }

  @Test func newFirmwareIsAnnouncedOncePerVersion() {
    let (model, notifier) = model(bundled: "0.2.0")
    model.hearMicPort("ok tinktone 0.1.1 protocol=2")
    model.hearMicPort("ok tinktone 0.1.1 protocol=2")
    #expect(model.micUpdateAvailable)
    #expect(notifier.posted.map(\.title) == ["Mic firmware 0.2.0 is ready to install"])
    #expect(notifier.posted.first?.pane == "Mic")
  }

  @Test func aMicThatIsUpToDateIsOfferedNothing() {
    let (model, notifier) = model(bundled: "0.2.0")
    model.hearMicPort("ok tinktone 0.2.0 protocol=3")
    #expect(!model.micUpdateAvailable)
    #expect(notifier.posted.isEmpty)
  }

  @Test func aBuildWithoutFirmwareOffersNothing() {
    let model = Controller(settings: ["mic_firmware_version": "0.1.1"])
    #expect(model.bundledFirmware == nil)
    #expect(!model.micUpdateAvailable)
  }
}

@Suite struct MicFirmwareNoteTests {
  func note(_ state: FirmwareUpdate.State, connected: Bool = true, available: Bool = true)
    -> String?
  {
    micFirmwareNote(state: state, connected: connected, available: available, bundled: "0.2.0")
  }

  @Test func eachStateSaysWhatHappensOrWhatToDo() {
    #expect(note(.idle) == "Tinktone has firmware 0.2.0 for the mic.")
    #expect(
      note(.idle, connected: false)
        == "Plug in the mic’s USB cable to update its firmware to 0.2.0.")
    #expect(note(.idle, available: false) == nil)
    #expect(note(.updating) == "Updating the firmware…")
    #expect(note(.squeeze, connected: false) == "Fully squeeze the handle to switch the mic on.")
    #expect(
      note(.failed("The disk is full. The old files are back on the mic."))
        == "The update failed. The disk is full. The old files are back on the mic.")
  }
}

@Suite struct FirmwareRestoreTests {
  let bundled = [
    "boot.py": "boot 1", "code.py": "code 3", "protocol.py": "FIRMWARE_VERSION = \"0.2.1\"",
    "lib/new.py": "new",
  ]
  let older = [
    "boot.py": "boot 1", "code.py": "code 1", "protocol.py": "FIRMWARE_VERSION = \"0.1.1\"",
  ]

  @Test func aRestorePointIsCopiedBackLikeAnUpdate() {
    let bench = UpdateBench(disk: bundled, firmware: bundled)
    bench.update.start(
      protocolVersion: 3, firmware: "0.2.1", restoring: FirmwareSet(files: data(older)))
    #expect(bench.update.restoring)
    bench.update.heard(.paused)
    #expect(bench.disk == older)
    #expect(bench.sent == ["pause", "reload"])
    bench.update.heard(.hello(firmware: "0.1.1", protocolVersion: 2))
    #expect(bench.update.state == .idle)
    #expect(bench.finished == ["0.1.1"])
  }

  @Test func theFilesOnTheMicAreBackedUpBeforeARestore() {
    let bench = UpdateBench(disk: bundled, firmware: bundled)
    bench.update.start(
      protocolVersion: 3, firmware: "0.2.1", restoring: FirmwareSet(files: data(older)))
    let backups = FirmwareBackups(folder: bench.scratch.url.appendingPathComponent("Mic backup"))
    #expect(backups.list().first?.firmware == "0.2.1")
    #expect(backups.list().first?.files() == data(bundled))
  }

  @Test func aRestorePointThatDoesNotFitIsNotCopied() {
    let bench = UpdateBench(disk: bundled, firmware: bundled)
    bench.update.space = { _ in DiskSpace(free: 0, cluster: 512) }
    bench.update.start(
      protocolVersion: 3, firmware: "0.2.1", restoring: FirmwareSet(files: data(older)))
    #expect(bench.disk == bundled.filter { $0.key != "lib/new.py" })
    #expect(bench.sent.isEmpty)
    #expect(
      bench.update.state
        == .failed(
          "The restore point doesn’t fit on the mic disk: it needs 4 KB more than is free. "
            + "Nothing was changed."))
  }

  @Test func anUpdateAfterARestoreCopiesTheBundledFirmwareAgain() {
    let bench = UpdateBench(disk: bundled, firmware: bundled)
    bench.update.start(
      protocolVersion: 3, firmware: "0.2.1", restoring: FirmwareSet(files: data(older)))
    bench.update.heard(.paused)
    bench.update.heard(.hello(firmware: "0.1.1", protocolVersion: 2))
    bench.update.start(protocolVersion: 2, firmware: "0.1.1")
    #expect(!bench.update.restoring)
    #expect(bench.disk["code.py"] == "code 3")
  }

  @Test func restorePointsNameTheirFirmwareAndTime() {
    let backup = FirmwareBackups.Backup(
      folder: URL(fileURLWithPath: "/x"), firmware: "0.1.1",
      date: Date(timeIntervalSince1970: 1_797_514_830))
    let title = restorePointTitle(backup)
    #expect(title.hasPrefix("Firmware 0.1.1, "))
    #expect(!title.contains("·"))
    let unknown = FirmwareBackups.Backup(
      folder: URL(fileURLWithPath: "/x"), firmware: nil, date: Date())
    #expect(restorePointTitle(unknown).hasPrefix("Unknown firmware, "))
  }

  @Test func theNoteSaysWhenItIsARestore() {
    #expect(
      micFirmwareNote(
        state: .updating, connected: true, available: false, bundled: "0.2.1", restoring: true)
        == "Restoring the firmware…")
    #expect(
      micFirmwareNote(
        state: .failed("The disk is full."), connected: true, available: false, bundled: "0.2.1",
        restoring: true) == "The restore failed. The disk is full.")
  }
}

@Suite struct CircuitPyDiskTests {
  @Test func aCircuitPyDiskOfTheMicIsFoundByItsNameAndBoard() {
    let scratch = Scratch()
    let tinktone = scratch.put(["boot_out.txt": micBootOut], in: "A/TINKTONE")
    let otherBoard = scratch.put(["boot_out.txt": "Board ID:raspberry_pi_pico2"], in: "B/CIRCUITPY")
    let mic = scratch.put(["boot_out.txt": micBootOut], in: "C/CIRCUITPY")
    #expect(MicDisk.find(in: [tinktone, otherBoard], named: MicDisk.circuitPyName) == nil)
    #expect(
      MicDisk.find(in: [tinktone, otherBoard, mic], named: MicDisk.circuitPyName)?.root == mic)
    #expect(MicDisk.find(in: [mic]) == nil)
  }

  @Test func removingAFileTakesItsAppleDoubleFileAlong() throws {
    let scratch = Scratch()
    let disk = MicDisk(
      root: scratch.put(["boot.py": "b", "._boot.py": "attributes", "lib/x/a.py": "a"], in: "D"))
    try disk.remove("boot.py")
    try disk.remove("mic.py")
    #expect(disk.read(["boot.py", "._boot.py"]).isEmpty)
    try disk.remove("lib/x/")
    #expect(disk.read(["lib/x/a.py"]).count == 1)
    try disk.remove("lib/x/a.py")
    try disk.remove("lib/x/")
    #expect(!FileManager.default.fileExists(atPath: disk.root.appendingPathComponent("lib/x").path))
  }

  @Test func theFoldersAFileWouldNeedAreListedDeepestFirst() {
    let scratch = Scratch()
    let disk = MicDisk(root: scratch.put(["lib/old.py": "o"], in: "D"))
    #expect(
      disk.missingFolders(of: ["code.py", "lib/a.py", "lib/x/y/b.py", "lib/x/c.py"])
        == ["lib/x/y/", "lib/x/"])
  }
}

@Suite struct FirmwareInstallTests {
  let firmware = [
    "boot.py": "boot 1", "code.py": "code 2", "protocol.py": "FIRMWARE_VERSION = \"0.2.1\"",
    "lib/register/bit.py": "bit",
  ]
  let circuitPython = ["code.py": "print('Hello World!')", "lib/other.py": "other"]

  @Test func theWholeFirmwareGoesOnAndTheConsoleRestartsTheMic() {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.update.install()
    #expect(bench.update.installing)
    #expect(
      bench.disk
        == ["boot.py": "boot 1", "code.py": "code 2", "protocol.py": firmware["protocol.py"]!])
    #expect(bench.has("lib/register/bit.py"))
    #expect(bench.has("lib/other.py"))
    #expect(bench.sent.isEmpty)
    #expect(bench.unmounted == [bench.diskRoot])
    #expect(bench.restarts == 1)
    #expect(bench.update.state == .squeeze)
    bench.update.heard(.hello(firmware: "0.2.1", protocolVersion: 3))
    #expect(bench.update.state == .idle)
    #expect(bench.finished == ["0.2.1"])
  }

  @Test func theReplacedFilesAreBackedUpAsCircuitPythonCodeWithWhatTheInstallAdds() {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.update.install()
    let backup = bench.backups.first
    #expect(backup?.circuitPython == true)
    #expect(backup?.firmware == nil)
    #expect(backup?.files() == data(["code.py": circuitPython["code.py"]!]))
    #expect(backup?.added == ["boot.py", "lib/register/bit.py", "protocol.py", "lib/register/"])
  }

  @Test func whenTheConsoleCanNotRestartTheMicTheUserIsAskedTo() {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.consoleWorks = false
    bench.update.install()
    #expect(bench.update.state == .restartByHand)
    bench.update.heard(.hello(firmware: "0.2.1", protocolVersion: 3))
    #expect(bench.update.state == .idle)
    #expect(bench.finished == ["0.2.1"])
  }

  @Test func aFailedInstallPutsBackWhatItReplacedAndTakesAwayWhatItAdded() {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.failWrites = true
    bench.update.install()
    #expect(bench.disk == ["code.py": circuitPython["code.py"]!])
    #expect(!bench.has("lib/register"))
    #expect(bench.has("lib/other.py"))
    #expect(bench.restarts == 0)
    #expect(bench.update.state == .failed("The disk is full. The old files are back on the mic."))
  }

  @Test func anInstallThatDoesNotFitChangesNothing() {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.update.space = { _ in DiskSpace(free: 1000, cluster: 512) }
    bench.update.install()
    #expect(bench.disk == ["code.py": circuitPython["code.py"]!])
    #expect(bench.backups.isEmpty)
    #expect(
      bench.update.state
        == .failed(
          "The Tinktone firmware doesn’t fit on the mic disk: it needs 5 KB more than is free. "
            + "Nothing was changed."))
  }

  @Test func withoutACircuitPyDiskNothingIsInstalled() {
    let bench = UpdateBench(
      disk: circuitPython, firmware: firmware, diskFound: false, circuitPy: true)
    bench.update.install()
    #expect(
      bench.update.state
        == .failed(
          "The mic disk CIRCUITPY isn’t on this Mac. Plug in the mic’s USB cable and try "
            + "again."))
  }

  @Test func puttingTheBackupBackLeavesTheCircuitPythonCodeAsItWas() throws {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.update.install()
    bench.update.heard(.hello(firmware: "0.2.1", protocolVersion: 3))
    bench.tinktone = true
    let backup = try #require(bench.backups.first)
    bench.update.start(
      protocolVersion: 3, firmware: "0.2.1", restoring: FirmwareSet(files: backup.files()),
      removing: backup.added, toCircuitPy: true)
    bench.update.heard(.paused)
    #expect(bench.disk == ["code.py": circuitPython["code.py"]!])
    #expect(!bench.has("lib/register"))
    #expect(bench.has("lib/other.py"))
    #expect(bench.sent == ["pause", "switch off"])
    #expect(bench.update.state == .squeeze)
    bench.update.circuitPyAppeared()
    #expect(bench.update.state == .idle)
  }

  @Test func aRestoreThatFailsWritesBackWhatItRemoved() throws {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.update.install()
    bench.update.heard(.hello(firmware: "0.2.1", protocolVersion: 3))
    bench.tinktone = true
    let backup = try #require(bench.backups.first)
    bench.failWrites = true
    bench.update.start(
      protocolVersion: 3, firmware: "0.2.1", restoring: FirmwareSet(files: backup.files()),
      removing: backup.added, toCircuitPy: true)
    bench.update.heard(.paused)
    #expect(
      bench.disk
        == ["boot.py": "boot 1", "code.py": "code 2", "protocol.py": firmware["protocol.py"]!])
    #expect(bench.has("lib/register/bit.py"))
    #expect(bench.update.state == .failed("The disk is full. The old files are back on the mic."))
  }

  @Test func aCircuitPyDiskEndsOnlyARestoreBackToCircuitPython() {
    let bench = UpdateBench(disk: circuitPython, firmware: firmware, circuitPy: true)
    bench.update.install()
    bench.update.circuitPyAppeared()
    #expect(bench.update.state == .squeeze)
  }

  @Test func theInstallIsNamedInTheNotesAndTheRestorePoint() {
    #expect(
      micFirmwareNote(
        state: .idle, connected: false, available: false, bundled: "0.2.1", installable: true)
        == "The mic runs CircuitPython without the Tinktone firmware. Install Firmware puts "
        + "firmware 0.2.1 on it.")
    #expect(
      micFirmwareNote(
        state: .updating, connected: false, available: false, bundled: "0.2.1", installing: true)
        == "Installing the firmware…")
    #expect(
      micFirmwareNote(
        state: .failed("The disk is full."), connected: false, available: false, bundled: "0.2.1",
        installing: true) == "The install failed. The disk is full.")
    #expect(
      micFirmwareNote(state: .restartByHand, connected: false, available: false, bundled: "0.2.1")
        == "Click the small button above the USB port once to switch the mic off, then fully "
        + "squeeze the handle to switch it on.")
    let backup = FirmwareBackups.Backup(
      folder: URL(fileURLWithPath: "/x"), firmware: nil, date: Date(), circuitPython: true)
    #expect(restorePointTitle(backup).hasPrefix("CircuitPython code, "))
  }

  @Test func aBackupFromAnInstallKeepsItsMarks() throws {
    let scratch = Scratch()
    let backups = FirmwareBackups(folder: scratch.url)
    try backups.save(
      data(["code.py": "x"]), firmware: nil, at: Date(), circuitPython: true,
      added: ["boot.py", "lib/x/"])
    #expect(backups.list().first?.circuitPython == true)
    #expect(backups.list().first?.added == ["boot.py", "lib/x/"])
    try backups.save(data(["code.py": "y"]), firmware: "0.2.1", at: Date() + 1)
    #expect(backups.list().first?.circuitPython == false)
    #expect(backups.list().first?.added == [])
  }
}

@Suite @MainActor struct MicInstallTests {
  func model() -> Controller {
    let model = Controller(settings: [:])
    model.useFirmware(
      FirmwareSet(files: data(["protocol.py": "FIRMWARE_VERSION = \"0.2.1\"\n"])))
    return model
  }

  @Test func aCircuitPyDiskIsOfferedTheInstall() {
    let model = model()
    #expect(!model.micInstallAvailable)
    model.circuitPyChanged(true)
    #expect(model.micInstallAvailable)
    model.circuitPyChanged(false)
    #expect(!model.micInstallAvailable)
  }

  @Test func aMicThatAnswersOnItsSettingsPortIsNotOfferedTheInstall() {
    let model = model()
    model.circuitPyChanged(true)
    model.hearMicPort("ok tinktone 0.2.1 protocol=3")
    #expect(!model.micInstallAvailable)
  }

  @Test func aBuildWithoutFirmwareOffersNoInstall() {
    let model = Controller(settings: [:])
    model.circuitPyChanged(true)
    #expect(!model.micInstallAvailable)
  }
}
