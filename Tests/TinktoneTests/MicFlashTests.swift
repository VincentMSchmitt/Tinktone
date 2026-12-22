import Foundation
import Testing

@testable import Tinktone

let bootInfo = """
  UF2 Bootloader v1.1
  Model: EP-2350
  Board-ID: 83000203 0900 2622 RYD 05249
  """

@Suite struct MicDrivesTests {
  @Test func theBootDriveIsFoundByItsNameAndModel() {
    let scratch = Scratch()
    let fxMic = scratch.put(["INFO_UF2.TXT": bootInfo], in: "A/FX MIC BOOT")
    let ting = scratch.put(["INFO_UF2.TXT": bootInfo], in: "B/TING BOOT")
    let pico = scratch.put(
      ["INFO_UF2.TXT": "UF2 Bootloader v1.0\nModel: Raspberry Pi RP2350\n"], in: "C/RP2350")
    let otherModel = scratch.put(["INFO_UF2.TXT": "Model: Pico\n"], in: "D/FX MIC BOOT")
    let noInfo = scratch.put(["x": ""], in: "E/TING BOOT")
    #expect(BootDrive.find(fxMic) == BootDrive(root: fxMic, mic: .fxMic))
    #expect(BootDrive.find(ting) == BootDrive(root: ting, mic: .ting))
    for volume in [pico, otherModel, noInfo] { #expect(BootDrive.find(volume) == nil) }
  }

  @Test func aMicDiskOfTheStockFirmwareIsFoundByItsName() {
    let scratch = Scratch()
    let fxMic = scratch.put(["readme.pdf": ""], in: "A/FX MIC DISK")
    let ting = scratch.put(["readme.pdf": ""], in: "B/TINGDISK")
    let circuitPython = scratch.put(["boot_out.txt": micBootOut], in: "C/CIRCUITPY")
    let otherBoard = scratch.put(
      ["boot_out.txt": "Board ID:raspberry_pi_pico2"], in: "D/CIRCUITPY")
    let tinktone = scratch.put(["boot_out.txt": micBootOut], in: "E/TINKTONE")
    #expect(OtherFirmware.find(in: [tinktone, fxMic]) == .stock(.fxMic))
    #expect(OtherFirmware.find(in: [ting]) == .stock(.ting))
    // CircuitPython alone happens only to a user who flashed it by hand; Tinktone leaves it to
    // them (decided 2026-12-18).
    #expect(OtherFirmware.find(in: [otherBoard, circuitPython, tinktone]) == nil)
  }
}

@Suite @MainActor struct MicDiskComingAndGoingTests {
  @Test func anUnpluggedMicDiskIsForgotten() {
    let model = Controller(settings: [:])
    let disk = URL(fileURLWithPath: "/Volumes/FX MIC DISK")
    let listed = URL(fileURLWithPath: "/Volumes/FX MIC DISK/", isDirectory: true)
    model.volumeMounted(disk, mounted: [listed])
    #expect(model.otherFirmware == .stock(.fxMic))
    // macOS still lists the disk while it says it unmounted (seen 2026-12-22).
    model.volumeUnmounted(disk, mounted: [listed])
    #expect(model.otherFirmware == nil)
  }
}

/// A .uf2 whose blocks carry `text`, 256 bytes each, as the stock firmware's do.
func uf2(carrying text: String) -> Data {
  let bytes = [UInt8](text.utf8)
  return stride(from: 0, to: bytes.count, by: 256).enumerated().reduce(into: Data()) {
    file, item in
    let piece = Data(bytes[item.element..<min(item.element + 256, bytes.count)])
    file.append(
      Block(
        address: 0x1000_0000 + UInt32(item.offset * 256), number: UInt32(item.offset),
        payload: piece + Data(count: 256 - piece.count)
      ).bytes)
  }
}

@Suite struct StockFirmwareTests {
  /// Text as it sits in Teenage Engineering's 1.1.2 (seen 2026-12-17), with "; EP-2350 1.1.2"
  /// across the end of the first block.
  func stock(disk: String, boot: String) -> String {
    String(repeating: "x", count: 245) + "OK\0; EP-2350 1.1.2\0Type \"help()\""
      + String(repeating: "y", count: 300) + "littlefs\0\(disk)\0<io.%s %p>"
      + "\na drive called \(boot) should appear"
  }

  @Test func teenageEngineeringsFilesAreToldApartByTheirText() throws {
    #expect(
      try StockFirmware(uf2: uf2(carrying: stock(disk: "FX MIC DISK", boot: "FX MIC BOOT")))
        == StockFirmware(mic: .fxMic, version: "1.1.2"))
    #expect(
      try StockFirmware(uf2: uf2(carrying: stock(disk: "TINGDISK", boot: "TING BOOT")))
        == StockFirmware(mic: .ting, version: "1.1.2"))
  }

  @Test func aFileThatIsNotTeenageEngineeringsFirmwareIsRefused() {
    let circuitPython =
      "Adafruit CircuitPython 11.0.0 on 2026-12-08; Teenage Engineering ting fx EP-2350"
    for file in [
      Data("not a uf2".utf8), uf2(carrying: circuitPython),
      uf2(carrying: "OK\0; EP-2350 1.1.2\0 no disk named"),
      uf2(carrying: "littlefs\0FX MIC DISK\0 no version"),
      uf2(carrying: "; EP-2350 1.1.2\0FX MIC DISK\0TINGDISK\0"),
    ] {
      #expect(throws: Failure.self) { try StockFirmware(uf2: file) }
    }
  }
}

/// A MicFlash with a clock the test moves, work done at once, and copies it records.
final class FlashBench {
  let scratch = Scratch()
  var now: TimeInterval = 0
  var timers = [(at: TimeInterval, run: () -> Void)]()
  var copies = [(data: Data, name: String, drive: URL)]()
  var copyFailure: Error?
  /// Whether the boot drive goes while the copy runs, before the copy returns.
  var goneDuringCopy = false
  lazy var flash: MicFlash = {
    let flash = MicFlash(
      tinktone: { Data("tinktone uf2".utf8) },
      copy: { [unowned self] data, name, drive in
        if goneDuringCopy { flash.unmounted(drive.root) }
        if let copyFailure { throw copyFailure }
        copies.append((data, name, drive.root))
      },
      work: { $0() }, main: { $0() },
      after: { [unowned self] delay, run in timers.append((now + delay, run)) })
    return flash
  }()

  func wait(_ seconds: TimeInterval) {
    now += seconds
    let due = timers.filter { $0.at <= now }
    timers.removeAll { $0.at <= now }
    for timer in due { timer.run() }
  }
  func bootDrive(_ name: String = "FX MIC BOOT") -> URL {
    scratch.put(["INFO_UF2.TXT": bootInfo], in: UUID().uuidString + "/" + name)
  }
  func micDisk(_ name: String = "TINKTONE") -> URL {
    scratch.put(["boot_out.txt": micBootOut], in: UUID().uuidString + "/" + name)
  }
}

@Suite struct MicFlashTests {
  @Test func afterTheClickTheBootDriveGetsTheFirmwareAndTheMicComesBack() {
    let bench = FlashBench()
    let flash = bench.flash
    flash.listen(.tinktone)
    #expect(flash.state == .waiting(.tinktone))
    let drive = bench.bootDrive()
    flash.mounted(drive)
    #expect(bench.copies.map(\.name) == ["Tinktone.uf2"])
    #expect(bench.copies.first?.data == Data("tinktone uf2".utf8))
    #expect(bench.copies.first?.drive == drive)
    #expect(flash.state == .restarting(.tinktone))
    flash.unmounted(drive)
    bench.wait(4)
    flash.mounted(bench.micDisk())
    #expect(flash.state == .idle)
    bench.wait(30)
    #expect(flash.state == .idle)
  }

  @Test func aMicThatDoesNotComeBackIn20SecondsIsReportedAndTheBootDriveIsAwaitedAgain() {
    let bench = FlashBench()
    let flash = bench.flash
    flash.listen(.tinktone)
    let drive = bench.bootDrive()
    flash.mounted(drive)
    bench.wait(60)  // the 20 seconds start only when the boot drive goes
    #expect(flash.state == .restarting(.tinktone))
    flash.unmounted(drive)
    bench.wait(19.9)
    #expect(flash.state == .restarting(.tinktone))
    bench.wait(0.2)
    #expect(flash.state == .notBack(.tinktone))
    flash.mounted(bench.bootDrive())
    #expect(bench.copies.count == 2)
    #expect(flash.state == .restarting(.tinktone))
  }

  @Test func aBootDriveWithoutTheClickOrAfterCancelIsLeftAlone() {
    let bench = FlashBench()
    let flash = bench.flash
    flash.mounted(bench.bootDrive())
    flash.listen(.tinktone)
    flash.mounted(bench.micDisk())  // not a boot drive
    flash.mounted(bench.bootDrive("RP2350"))
    #expect(flash.state == .waiting(.tinktone))
    flash.cancel()
    #expect(flash.state == .idle)
    flash.mounted(bench.bootDrive("TING BOOT"))
    #expect(bench.copies.isEmpty)
    #expect(flash.state == .idle)
  }

  @Test func aCopyThatFailsSaysWhyWhileTheBootDriveIsStillThere() {
    let bench = FlashBench()
    bench.copyFailure = Failure("No space left on device.")
    let flash = bench.flash
    flash.listen(.tinktone)
    flash.mounted(bench.bootDrive())
    #expect(
      flash.state == .failed("Couldn’t copy the firmware onto FX MIC BOOT: No space left on device."))
  }

  @Test func aCopyThatEndsWithAnErrorAfterTheMicTookTheFileStillCountsAsAFlash() {
    let bench = FlashBench()
    let flash = bench.flash
    let drive = bench.bootDrive()
    // The mic restarts as soon as it has the whole file, so the boot drive can go before the
    // copy returns, and closing the file then fails.
    bench.copyFailure = Failure("Input/output error.")
    bench.goneDuringCopy = true
    flash.listen(.tinktone)
    flash.mounted(drive)
    #expect(flash.state == .restarting(.tinktone))
    bench.wait(20.1)
    #expect(flash.state == .notBack(.tinktone))
  }

  let fxMicFile = StockFile(
    firmware: StockFirmware(mic: .fxMic, version: "1.1.2"),
    name: "ep-2350_fx_mic_firmware_1_1_2.uf2", data: Data("stock".utf8))

  @Test func theStockFirmwareGoesOnUnderItsOwnNameAndTheStockMicDiskEndsTheFlash() {
    let bench = FlashBench()
    let flash = bench.flash
    flash.listen(.stock(fxMicFile))
    let drive = bench.bootDrive("FX MIC BOOT")
    flash.mounted(drive)
    #expect(bench.copies.map(\.name) == ["ep-2350_fx_mic_firmware_1_1_2.uf2"])
    #expect(bench.copies.first?.data == Data("stock".utf8))
    flash.unmounted(drive)
    flash.mounted(bench.micDisk())  // TINKTONE isn't what the stock firmware brings
    #expect(flash.state == .restarting(.stock(fxMicFile)))
    flash.mounted(bench.scratch.put(["readme.pdf": ""], in: "S/FX MIC DISK"))
    #expect(flash.state == .idle)
  }

  @Test func theStockFirmwareForTheOtherMicWaitsForTheUsersYes() {
    let bench = FlashBench()
    let flash = bench.flash
    flash.listen(.stock(fxMicFile))
    let ting = BootDrive(root: bench.bootDrive("TING BOOT"), mic: .ting)
    flash.mounted(ting.root)
    #expect(flash.state == .mismatch(.stock(fxMicFile), ting))
    #expect(bench.copies.isEmpty)
    flash.goOn()
    #expect(bench.copies.map(\.drive) == [ting.root])
    #expect(flash.state == .restarting(.stock(fxMicFile)))
  }
}

extension MicFlashTests {
  @Test func aPickedStockFileIsNamedOrRefusedBeforeTheBootDriveIsAwaited() throws {
    let bench = FlashBench()
    let good = bench.scratch.url.appendingPathComponent("ep-2350_ting_firmware_1_1_2.uf2")
    try uf2(carrying: "OK\0; EP-2350 1.1.2\0littlefs\0TINGDISK\0").write(to: good)
    bench.flash.listen(stockFileAt: good)
    let file = StockFile(
      firmware: StockFirmware(mic: .ting, version: "1.1.2"),
      name: "ep-2350_ting_firmware_1_1_2.uf2", data: try Data(contentsOf: good))
    #expect(bench.flash.state == .waiting(.stock(file)))
    let notes = bench.scratch.url.appendingPathComponent("notes.uf2")
    try Data("notes".utf8).write(to: notes)
    bench.flash.listen(stockFileAt: notes)
    #expect(
      bench.flash.state
        == .refused("The file isn’t a UF2 file: its size isn’t a multiple of 512."))
    bench.flash.mounted(bench.bootDrive("TING BOOT"))
    #expect(bench.copies.isEmpty)
  }
}

@Suite struct MicFlashTextTests {
  let steps =
    "Fully squeeze the handle and double-click the small button above the USB port."
  let erases =
    "Flashing erases the mic disk and the files on it. Keep the handle fully squeezed until the mic restarts."

  @Test func aMicOnOtherFirmwareIsNamed() {
    #expect(
      otherFirmwareNote(.stock(.fxMic))
        == "The mic runs Teenage Engineering’s firmware. Tinktone works only with the Tinktone firmware."
    )
    #expect(otherFirmwareNote(.stock(.ting)) == otherFirmwareNote(.stock(.fxMic)))
  }

  @Test func eachStepOfTheFlashSaysWhatToDo() {
    let stock = StockFile(
      firmware: StockFirmware(mic: .ting, version: "1.1.2"), name: "t.uf2", data: Data())
    #expect(
      micFlashNote(.waiting(.tinktone))
        == "\(steps) Tinktone then installs the Tinktone firmware. \(erases)")
    #expect(
      micFlashNote(.waiting(.stock(stock)))
        == "\(steps) Tinktone then flashes Teenage Engineering’s firmware 1.1.2 for the Ting. \(erases)"
    )
    #expect(
      micFlashNote(.copying(.tinktone))
        == "Copying the firmware onto the boot drive. Keep the handle fully squeezed.")
    #expect(
      micFlashNote(.restarting(.tinktone))
        == "Keep the handle fully squeezed until the mic restarts.")
    #expect(
      micFlashNote(.notBack(.tinktone))
        == "The mic didn’t come back. To try again, fully squeeze the handle and double-click the small button above the USB port."
    )
    let drive = BootDrive(root: URL(fileURLWithPath: "/Volumes/FX MIC BOOT"), mic: .fxMic)
    #expect(
      micFlashNote(.mismatch(.stock(stock), drive))
        == "This firmware is for the Ting, but the boot drive is FX MIC BOOT, the FX MIC’s. Whether that does any harm isn’t known."
    )
    #expect(micFlashNote(.failed("Couldn’t copy.")) == "The flash failed. Couldn’t copy.")
    #expect(
      micFlashNote(.refused("The file isn’t Teenage Engineering’s firmware for the mic."))
        == "The file isn’t Teenage Engineering’s firmware for the mic. Nothing was flashed.")
    #expect(micFlashNote(.idle) == nil)
  }
}

@Suite struct MicFlashPanelTests {
  @Test func theFirmwareRowNamesOtherFirmwareWhileItsMicDiskIsThere() {
    #expect(firmwareShown(.stock(.ting), read: "0.2.1") == "Teenage Engineering’s")
    #expect(firmwareShown(nil, read: "0.2.1") == "0.2.1")
    #expect(firmwareShown(nil, read: nil) == "Not read yet")
  }

  @Test func theInstallIsOfferedOnlyForTeenageEngineeringsFirmware() {
    let drive = BootDrive(root: URL(fileURLWithPath: "/Volumes/TING BOOT"), mic: .ting)
    #expect(installOffered(.stock(.fxMic), canInstall: true, flash: .idle))
    #expect(installOffered(.stock(.ting), canInstall: true, flash: .failed("x")))
    // A mic disk named TINKTONE or CIRCUITPY gets no offer, nor does a build without the .uf2.
    #expect(!installOffered(nil, canInstall: true, flash: .idle))
    #expect(!installOffered(.stock(.ting), canInstall: false, flash: .idle))
    #expect(!installOffered(.stock(.ting), canInstall: true, flash: .waiting(.tinktone)))
    #expect(!installOffered(.stock(.ting), canInstall: true, flash: .mismatch(.tinktone, drive)))
  }

  @Test func aFlashCanStartOnlyWhileNoneWaitsOrRuns() {
    let drive = BootDrive(root: URL(fileURLWithPath: "/Volumes/TING BOOT"), mic: .ting)
    for state: MicFlash.State in [.idle, .failed("x"), .refused("x")] {
      #expect(flashOffered(state))
    }
    for state: MicFlash.State in [
      .waiting(.tinktone), .copying(.tinktone), .restarting(.tinktone), .notBack(.tinktone),
      .mismatch(.tinktone, drive),
    ] {
      #expect(!flashOffered(state))
    }
  }
}
