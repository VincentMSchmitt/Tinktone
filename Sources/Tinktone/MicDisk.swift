import DiskArbitration
import Foundation
import IOKit

struct MicDisk: Equatable {
  let url: URL
  let name: String
  /// The mic's firmware, read from its USB product name. Nil when it can't be read.
  var firmware: MicFirmware?

  init(url: URL, name: String, firmware: MicFirmware? = nil) {
    self.url = url
    self.name = name
    self.firmware = firmware
  }

  /// Finds the mounted EP-2350 data volume by its device identity, not its mount name.
  static func connected() -> MicDisk? {
    guard let session = DASessionCreate(kCFAllocatorDefault) else { return nil }
    let volumes = FileManager.default.mountedVolumeURLs(
      includingResourceValuesForKeys: [.volumeIsReadOnlyKey], options: [.skipHiddenVolumes]) ?? []
    var disks = [URL: DADisk]()
    let candidates = volumes.compactMap { url -> (URL, [String: Any])? in
      guard (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == false,
        let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
        let description = DADiskCopyDescription(disk) as? [String: Any]
      else { return nil }
      disks[url] = disk
      return (url, description)
    }
    guard var mic = select(candidates) else { return nil }
    mic.firmware = disks[mic.url].flatMap(usbProductName).flatMap(MicFirmware.init(product:))
    return mic
  }

  /// Selects one eligible mount. Kept independent of Disk Arbitration for unit tests.
  static func select(_ candidates: [(URL, [String: Any])]) -> MicDisk? {
    let eligible = candidates.compactMap { url, description -> MicDisk? in
      let path = url.standardizedFileURL.path
      guard path != "/",
        value(description, kDADiskDescriptionDeviceProtocolKey) == "USB",
        value(description, kDADiskDescriptionDeviceModelKey) == "EP-2350 DRIVE",
        value(description, kDADiskDescriptionDeviceVendorKey) == "TEENAGE",
        description[kDADiskDescriptionMediaWritableKey as String] as? Bool == true,
        value(description, kDADiskDescriptionVolumeKindKey)?.lowercased() == "msdos",
        let name = value(description, kDADiskDescriptionVolumeNameKey), !name.isEmpty,
        !["FX MIC BOOT", "TING BOOT"].contains(name.uppercased())
      else { return nil }
      return MicDisk(url: url, name: name)
    }
    return eligible.count == 1 ? eligible[0] : nil
  }

  private static func value(_ description: [String: Any], _ key: CFString) -> String? {
    description[key as String] as? String
  }

  /// The product name of the USB device that holds the disk, such as "EP-2350 1.1.2".
  private static func usbProductName(_ disk: DADisk) -> String? {
    let media = DADiskCopyIOMedia(disk)
    guard media != IO_OBJECT_NULL else { return nil }
    defer { IOObjectRelease(media) }
    return IORegistryEntrySearchCFProperty(
      media, kIOServicePlane, "kUSBProductString" as CFString, kCFAllocatorDefault,
      IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? String
  }
}

/// The version of the mic's firmware.
struct MicFirmware: Comparable, CustomStringConvertible {
  let major: Int, minor: Int, patch: Int

  /// The oldest firmware that plays the Tinktone tones. Firmware 1.0.9 to 1.1.1 ignore the
  /// tone files a config.json lists and play the factory sounds instead.
  static let minimum = MicFirmware(major: 1, minor: 1, patch: 2)

  init(major: Int, minor: Int, patch: Int) {
    self.major = major
    self.minor = minor
    self.patch = patch
  }

  /// Reads the version at the end of a USB product name, such as "EP-2350 1.1.2".
  init?(product: String) {
    guard let last = product.split(separator: " ").last else { return nil }
    let parts = last.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
    guard parts.count == 3, let major = parts[0], let minor = parts[1], let patch = parts[2]
    else { return nil }
    self.init(major: major, minor: minor, patch: patch)
  }

  var playsTones: Bool { self >= Self.minimum }
  var description: String { "\(major).\(minor).\(patch)" }

  static func < (lhs: MicFirmware, rhs: MicFirmware) -> Bool {
    (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
  }
}
