import DiskArbitration
import Foundation

struct MicDisk: Equatable {
  let url: URL
  let name: String

  /// Finds the mounted EP-2350 data volume by its device identity, not its mount name.
  static func connected() -> MicDisk? {
    guard let session = DASessionCreate(kCFAllocatorDefault) else { return nil }
    let volumes = FileManager.default.mountedVolumeURLs(
      includingResourceValuesForKeys: [.volumeIsReadOnlyKey], options: [.skipHiddenVolumes]) ?? []
    let candidates = volumes.compactMap { url -> (URL, [String: Any])? in
      guard (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == false,
        let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
        let description = DADiskCopyDescription(disk) as? [String: Any]
      else { return nil }
      return (url, description)
    }
    return select(candidates)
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
}
