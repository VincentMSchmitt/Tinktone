import Foundation

/// The mic disk as a FAT12 file system, written byte by byte: 2048 blocks of 512 bytes, one block
/// per cluster, two FATs and a root directory of 512 entries, as macOS's newfs_msdos lays out a
/// disk of this size. CircuitPython reads it and keeps it (it formats only a disk without a FAT
/// file system).
public enum FAT12Disk {
  static let blockSize = 512
  static let blocks = 2048
  static let fatCount = 2
  static let fatBlocks = 6
  static let rootEntries = 512
  static let rootStart = (1 + fatCount * fatBlocks) * blockSize
  static let dataStart = rootStart + rootEntries * 32
  /// 2000-01-01 00:00, the date CircuitPython gives files when it has no clock, so every build
  /// of the same files gives the same disk.
  static let date: UInt16 = (2000 - 1980) << 9 | 1 << 5 | 1

  public struct Failure: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
  }

  /// A disk named `label` holding `files`, keyed by their path on the disk, such as "lib/a.py".
  public static func make(files: [String: Data], label: String) throws -> Data {
    let name = [UInt8](label.utf8)
    guard !name.isEmpty, name.count <= 11,
      name.allSatisfy({ (0x41...0x5A).contains($0) || (0x30...0x39).contains($0) })
    else { throw Failure("The disk name \(label) isn't up to 11 capital letters and digits.") }
    let padded = name + [UInt8](repeating: 0x20, count: 11 - name.count)
    var disk = [UInt8](repeating: 0, count: blocks * blockSize)
    func put16(_ value: Int, _ at: Int) {
      disk[at] = UInt8(value & 0xFF)
      disk[at + 1] = UInt8(value >> 8 & 0xFF)
    }

    // Boot sector with the BIOS parameter block; the boot code only loops.
    disk.replaceSubrange(0..<11, with: [0xEB, 0x3C, 0x90] + Array("MSDOS5.0".utf8))
    put16(blockSize, 11)
    disk[13] = 1  // blocks per cluster
    put16(1, 14)  // reserved blocks: the boot sector
    disk[16] = UInt8(fatCount)
    put16(rootEntries, 17)
    put16(blocks, 19)
    disk[21] = 0xF8  // fixed disk
    put16(fatBlocks, 22)
    put16(32, 24)  // blocks per track and heads, unused on flash
    put16(2, 26)
    disk[36] = 0x80  // drive number
    disk[38] = 0x29  // the volume ID, name and type follow
    disk.replaceSubrange(39..<43, with: Array("TINK".utf8))
    disk.replaceSubrange(43..<54, with: padded)
    disk.replaceSubrange(54..<62, with: Array("FAT12   ".utf8))
    disk.replaceSubrange(62..<64, with: [0xEB, 0xFE])
    disk[510] = 0x55
    disk[511] = 0xAA

    // The first two FAT entries: the media byte and an end of chain.
    for copy in 0..<fatCount {
      let at = (1 + copy * fatBlocks) * blockSize
      disk.replaceSubrange(at..<(at + 3), with: [0xF8, 0xFF, 0xFF])
    }

    var nextCluster = 2
    let clusters = (disk.count - dataStart) / blockSize
    func setFAT(_ cluster: Int, _ value: Int) {
      for copy in 0..<fatCount {
        let at = (1 + copy * fatBlocks) * blockSize + cluster * 3 / 2
        if cluster % 2 == 0 {
          disk[at] = UInt8(value & 0xFF)
          disk[at + 1] = disk[at + 1] & 0xF0 | UInt8(value >> 8 & 0x0F)
        } else {
          disk[at] = disk[at] & 0x0F | UInt8(value << 4 & 0xF0)
          disk[at + 1] = UInt8(value >> 4 & 0xFF)
        }
      }
    }
    /// Takes a chain of clusters for `size` bytes and returns its first cluster, or 0 for none.
    func chain(_ size: Int, _ path: String) throws -> Int {
      let count = (size + blockSize - 1) / blockSize
      guard count > 0 else { return 0 }
      guard nextCluster + count - 2 <= clusters else {
        throw Failure("\(path) doesn’t fit on the 1 MB mic disk.")
      }
      let first = nextCluster
      for cluster in first..<(first + count) {
        setFAT(cluster, cluster == first + count - 1 ? 0xFFF : cluster + 1)
      }
      nextCluster += count
      return first
    }
    func put(_ bytes: [UInt8], at cluster: Int) {
      let at = dataStart + (cluster - 2) * blockSize
      disk.replaceSubrange(at..<(at + bytes.count), with: bytes)
    }

    /// Writes the folder at `path` ("" for the root) and what it holds, and returns its cluster.
    func write(_ folder: Folder, _ path: String, parent: Int) throws -> Int {
      let root = path.isEmpty
      // The entries' size doesn't depend on the clusters, so a first pass measures it.
      let size = folder.directory(root: root ? padded : nil, own: 0, parent: 0, clusters: [:])
        .bytes.count
      if root {
        guard size <= rootEntries * 32 else {
          throw Failure("The root folder of the mic disk holds more than \(rootEntries) entries.")
        }
      }
      let own = root ? 0 : try chain(size, path)
      var clusters = [String: Int]()
      for (name, sub) in folder.folders.sorted(by: { $0.key < $1.key }) {
        clusters[name] = try write(sub, path + name + "/", parent: own)
      }
      for (name, bytes) in folder.files.sorted(by: { $0.key < $1.key }) {
        let first = try chain(bytes.count, path + name)
        if first > 0 { put([UInt8](bytes), at: first) }
        clusters[name] = first
      }
      let entries = folder.directory(
        root: root ? padded : nil, own: own, parent: parent, clusters: clusters
      ).bytes
      if root {
        disk.replaceSubrange(rootStart..<(rootStart + entries.count), with: entries)
      } else {
        put(entries, at: own)
      }
      return own
    }

    var tree = Folder()
    for (path, bytes) in files { tree.add(path.split(separator: "/").map(String.init), bytes) }
    _ = try write(tree, "", parent: 0)
    return Data(disk)
  }

  /// A folder of the disk: its files and the folders in it, by name.
  struct Folder {
    var files = [String: Data]()
    var folders = [String: Folder]()

    mutating func add(_ parts: [String], _ bytes: Data) {
      if parts.count == 1 {
        files[parts[0]] = bytes
      } else {
        folders[parts[0], default: Folder()].add(Array(parts.dropFirst()), bytes)
      }
    }

    /// The folder's entries, in name order: the disk name in the root, "." and ".." elsewhere.
    func directory(root label: [UInt8]?, own: Int, parent: Int, clusters: [String: Int])
      -> Directory
    {
      var directory = Directory()
      if let label {
        directory.append(volume: label)
      } else {
        directory.appendDots(own: own, parent: parent)
      }
      let names = (Array(files.keys) + Array(folders.keys)).sorted()
      for name in names {
        directory.append(
          name: name, cluster: clusters[name] ?? 0, size: files[name]?.count ?? 0,
          folder: folders[name] != nil)
      }
      return directory
    }
  }

  /// The 32-byte entries of one folder: a long name where the name isn't a plain short one.
  struct Directory {
    var bytes = [UInt8]()
    var shortNames = Set<[UInt8]>()

    mutating func append(volume name: [UInt8]) {
      entry(short: name, attributes: 0x08, cluster: 0, size: 0)
    }

    mutating func appendDots(own: Int, parent: Int) {
      let blank = [UInt8](repeating: 0x20, count: 10)
      entry(short: [0x2E] + blank, attributes: 0x10, cluster: own, size: 0)
      entry(short: [0x2E, 0x2E] + blank.dropFirst(), attributes: 0x10, cluster: parent, size: 0)
    }

    mutating func append(name: String, cluster: Int, size: Int, folder: Bool) {
      let short = shortName(for: name)
      // A valid short name in capitals stands alone; any other name gets long-name entries.
      if short.plain != short.bytes {
        let sum = short.bytes.reduce(UInt8(0)) { ($0 & 1) << 7 | $0 >> 1 &+ $1 }
        let units = Array(name.utf16)
        let parts = (units.count + 12) / 13
        for part in stride(from: parts, through: 1, by: -1) {
          var piece = Array(units[((part - 1) * 13)..<min(part * 13, units.count)])
          if piece.count < 13 { piece.append(0) }
          while piece.count < 13 { piece.append(0xFFFF) }
          var e = [UInt8](repeating: 0, count: 32)
          e[0] = UInt8(part) | (part == parts ? 0x40 : 0)
          e[11] = 0x0F
          e[13] = sum
          for (i, offset) in [1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30].enumerated() {
            e[offset] = UInt8(piece[i] & 0xFF)
            e[offset + 1] = UInt8(piece[i] >> 8)
          }
          bytes += e
        }
      }
      entry(short: short.bytes, attributes: folder ? 0x10 : 0x20, cluster: cluster, size: size)
    }

    private mutating func entry(short: [UInt8], attributes: UInt8, cluster: Int, size: Int) {
      var e = [UInt8](repeating: 0, count: 32)
      e.replaceSubrange(0..<11, with: short)
      e[11] = attributes
      for at in [16, 18, 24] {  // created, accessed and written on
        e[at] = UInt8(date & 0xFF)
        e[at + 1] = UInt8(date >> 8)
      }
      e[26] = UInt8(cluster & 0xFF)
      e[27] = UInt8(cluster >> 8)
      for i in 0..<4 { e[28 + i] = UInt8(size >> (8 * i) & 0xFF) }
      bytes += e
    }

    /// The 11-byte short name: `plain` is the name in capitals when it is a valid short name,
    /// `bytes` the name the entry gets, with a "~1" tail when it needs a long name.
    private mutating func shortName(for name: String) -> (plain: [UInt8], bytes: [UInt8]) {
      let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'()-@^_`{}~".utf8)
      func clean(_ part: Substring) -> [UInt8] {
        part.uppercased().utf8.filter { $0 != 0x20 && $0 != 0x2E }.map {
          allowed.contains($0) ? $0 : 0x5F
        }
      }
      let dot = name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 }
      let base = clean(dot.map { name[..<$0] } ?? name[...])
      let ext = clean(dot.map { name[name.index(after: $0)...] } ?? "")
      func pad(_ b: [UInt8], _ e: [UInt8]) -> [UInt8] {
        b + [UInt8](repeating: 0x20, count: 8 - b.count) + e
          + [UInt8](repeating: 0x20, count: 3 - e.count)
      }
      var plain = [UInt8]()
      let fits = base.count <= 8 && ext.count <= 3 && !name.hasPrefix(".")
      if fits && !base.isEmpty, Array(name.uppercased().utf8) == Array(name.utf8) {
        plain = pad(base, ext)
        if !shortNames.contains(plain) {
          shortNames.insert(plain)
          return (plain, plain)
        }
      }
      for n in 1... {
        let tail = Array("~\(n)".utf8)
        let alias = pad(Array(base.prefix(8 - tail.count)) + tail, Array(ext.prefix(3)))
        if !shortNames.contains(alias) {
          shortNames.insert(alias)
          return (plain, alias)
        }
      }
      fatalError("unreachable")
    }
  }
}
