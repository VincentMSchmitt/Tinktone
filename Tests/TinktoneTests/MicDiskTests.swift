import DiskArbitration
import Foundation
import Testing

@testable import Tinktone

@Suite struct MicDiskTests {
  private func volume(_ path: String, name: String = "TINGDISK") -> (URL, [String: Any]) {
    let description: [String: Any] = [
      kDADiskDescriptionDeviceProtocolKey as String: "USB",
      kDADiskDescriptionDeviceModelKey as String: "EP-2350 DRIVE",
      kDADiskDescriptionDeviceVendorKey as String: "TEENAGE",
      kDADiskDescriptionMediaWritableKey as String: true,
      kDADiskDescriptionVolumeKindKey as String: "msdos",
      kDADiskDescriptionVolumeNameKey as String: name,
    ]
    return (URL(fileURLWithPath: path, isDirectory: true), description)
  }

  @Test(arguments: ["TINGDISK", "FX MIC DISK", "My renamed mic volume"])
  func acceptsKnownAndRenamedEP2350Volumes(name: String) {
    let candidate = volume("/Volumes/" + name, name: name)
    #expect(MicDisk.select([candidate]) == MicDisk(url: candidate.0, name: name))
  }

  @Test func rejectsBootVolume() {
    #expect(MicDisk.select([volume("/")]) == nil)
  }

  @Test(arguments: ["FX MIC BOOT", "TING BOOT"])
  func rejectsMicBootPartitions(name: String) {
    #expect(MicDisk.select([volume("/Volumes/" + name, name: name)]) == nil)
  }

  @Test(arguments: [
    (kDADiskDescriptionDeviceProtocolKey as String, "Thunderbolt"),
    (kDADiskDescriptionDeviceModelKey as String, "Other disk"),
    (kDADiskDescriptionDeviceVendorKey as String, "Other vendor"),
    (kDADiskDescriptionVolumeKindKey as String, "apfs"),
  ])
  func rejectsOtherHardwareOrVolumeType(key: String, value: String) {
    var candidate = volume("/Volumes/External")
    candidate.1[key] = value
    #expect(MicDisk.select([candidate]) == nil)
  }

  @Test func rejectsReadOnlyVolume() {
    var candidate = volume("/Volumes/ReadOnly")
    candidate.1[kDADiskDescriptionMediaWritableKey as String] = false
    #expect(MicDisk.select([candidate]) == nil)
  }

  @Test func rejectsAmbiguousMatchingMounts() {
    #expect(MicDisk.select([volume("/Volumes/TINGDISK"), volume("/Volumes/FX MIC DISK", name: "FX MIC DISK")]) == nil)
  }

  @Test func rejectsMissingVolumeName() {
    var candidate = volume("/Volumes/Unnamed")
    candidate.1[kDADiskDescriptionVolumeNameKey as String] = ""
    #expect(MicDisk.select([candidate]) == nil)
  }
  @Test(arguments: [
    ("EP-2350 1.1.2", "1.1.2"), ("EP-2350 1.0.9", "1.0.9"), ("EP-2350 10.2.30", "10.2.30"),
  ])
  func readsTheFirmwareFromTheUSBProductName(product: String, version: String) {
    #expect(MicFirmware(product: product)?.description == version)
  }

  @Test(arguments: ["EP-2350", "EP-2350 Boot", "EP-2350 1.1", "EP-2350 1.1.x", "", "EP_2350 1_1_2"])
  func rejectsProductNamesWithoutAVersion(product: String) {
    #expect(MicFirmware(product: product) == nil)
  }

  @Test(arguments: [
    ("EP-2350 1.0.8", false), ("EP-2350 1.0.9", false), ("EP-2350 1.1.1", false),
    ("EP-2350 1.1.2", true), ("EP-2350 1.1.10", true), ("EP-2350 1.2.0", true),
    ("EP-2350 2.0.0", true),
  ])
  func onlyFirmwareFrom1_1_2PlaysTheTones(product: String, plays: Bool) throws {
    #expect(try #require(MicFirmware(product: product)).playsTones == plays)
  }
}
