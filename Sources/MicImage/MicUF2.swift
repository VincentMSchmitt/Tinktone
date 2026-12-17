import Foundation

/// The .uf2 that sets up a mic in one flash: CircuitPython, then a mic disk named TINKTONE that
/// already holds the Tinktone firmware.
public enum MicUF2 {
  /// What CircuitPython 11 puts on a new disk (supervisor/shared/filesystem.c), besides its
  /// Hello World code.py and lib/, so macOS neither indexes the disk nor keeps a trash on it.
  static let newDisk = [
    ".fseventsd/no_log", ".metadata_never_index", ".Trashes", ".Trash-1000", "settings.toml",
  ]

  public static func make(circuitPython: Data, firmware: [String: Data]) throws -> Data {
    var files = firmware
    for path in newDisk where files[path] == nil { files[path] = Data() }
    let disk = try FAT12Disk.make(files: files, label: "TINKTONE")
    return try UF2.join(circuitPython: circuitPython, disk: disk)
  }
}
