import Foundation
import MicImage
import Testing

/// One 512-byte UF2 block, laid out as the UF2 specification says.
private struct Block: Equatable {
  var flags: UInt32 = 0x2000
  var address: UInt32
  var number: UInt32 = 0
  var total: UInt32 = 0
  var family: UInt32 = 0xE48B_FF59
  var payload: Data

  var bytes: Data {
    var d = Data()
    for word in [
      0x0A32_4655, 0x9E5D_5157, flags, address, UInt32(payload.count), number, total, family,
    ] {
      withUnsafeBytes(of: word.littleEndian) { d.append(contentsOf: $0) }
    }
    d.append(payload)
    d.append(Data(count: 476 - payload.count))
    withUnsafeBytes(of: UInt32(0x0AB1_6F30).littleEndian) { d.append(contentsOf: $0) }
    return d
  }

  static func read(_ file: Data) -> [Block] {
    let bytes = [UInt8](file)
    func word(_ at: Int) -> UInt32 {
      (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[at + $1]) << (8 * $1) }
    }
    return stride(from: 0, to: bytes.count, by: 512).map { at in
      #expect(word(at) == 0x0A32_4655 && word(at + 4) == 0x9E5D_5157)
      #expect(word(at + 508) == 0x0AB1_6F30)
      let size = Int(word(at + 16))
      return Block(
        flags: word(at + 8), address: word(at + 12), number: word(at + 20),
        total: word(at + 24), family: word(at + 28),
        payload: Data(bytes[(at + 32)..<(at + 32 + size)]))
    }
  }
}

private func circuitPython(_ addresses: [UInt32]) -> Data {
  addresses.enumerated().reduce(into: Data()) { file, item in
    file.append(
      Block(
        address: item.element, number: UInt32(item.offset), total: UInt32(addresses.count),
        payload: Data(repeating: UInt8(item.offset + 1), count: 256)
      ).bytes)
  }
}

@Suite struct MicImageUF2Tests {
  /// 1 MB whose bytes count up, so each 256-byte piece is told apart by where it came from.
  let disk = Data((0..<(1 << 20)).map { UInt8(truncatingIfNeeded: $0 / 256 + $0) })

  @Test func theDiskFollowsCircuitPythonAtOneMegabyteInto2MBOfFlash() throws {
    let firmware = circuitPython([0x1000_0000, 0x1000_0100])
    let blocks = Block.read(try UF2.join(circuitPython: firmware, disk: disk))
    try #require(blocks.count == 4098)
    let renumbered = Block.read(firmware).map { block in
      var block = block
      block.total = 4098
      return block
    }
    #expect(Array(blocks.prefix(2)) == renumbered)
    #expect(blocks.map(\.number).elementsEqual(0..<4098))
    #expect(Set(blocks.map(\.total)) == [4098])
    #expect(Set(blocks.map(\.family)) == [0xE48B_FF59])
    #expect(Set(blocks.map(\.flags)) == [0x2000])
    #expect(blocks[2].address == 0x1010_0000)
    #expect(blocks[4097].address == 0x101F_FF00)
    #expect(blocks.dropFirst(2).reduce(into: Data()) { $0.append($1.payload) } == disk)
  }

  @Test func aCircuitPythonThatReachesTheDiskIsRefused() {
    #expect(throws: UF2.Failure.self) {
      try UF2.join(circuitPython: circuitPython([0x1000_0000, 0x100F_FF01]), disk: disk)
    }
    #expect(throws: Never.self) {
      try UF2.join(circuitPython: circuitPython([0x1000_0000, 0x100F_FF00]), disk: disk)
    }
  }

  @Test func aDiskOfAnotherSizeIsRefused() {
    for size in [0, 512 * 1024, (1 << 20) + 256] {
      #expect(throws: UF2.Failure.self) {
        try UF2.join(circuitPython: circuitPython([0x1000_0000]), disk: Data(count: size))
      }
    }
  }

  @Test func aFileThatIsNotUF2IsRefused() {
    var wrongEnd = circuitPython([0x1000_0000])
    wrongEnd[508] = 0
    var otherFamily = Block(address: 0x1000_0000, payload: Data(count: 256))
    otherFamily.family = 0xE48B_FF56
    for file in [Data("not a uf2".utf8), Data(count: 512), wrongEnd, otherFamily.bytes] {
      #expect(throws: UF2.Failure.self) { try UF2.join(circuitPython: file, disk: disk) }
    }
  }
}

/// What a FAT12 disk holds, read as the FAT specification lays it out, without the writer's code.
private struct FAT12Contents {
  var bootLabel = ""
  var label: String?
  var files = [String: Data]()
  var folders = Set<String>()

  init(_ disk: Data) throws {
    let d = [UInt8](disk)
    func u16(_ at: Int) -> Int { Int(d[at]) | Int(d[at + 1]) << 8 }
    try #require(d.count >= 512)
    try #require(u16(11) == 512 && d[510] == 0x55 && d[511] == 0xAA)
    try #require(String(decoding: d[54..<62], as: UTF8.self) == "FAT12   ")
    bootLabel = String(decoding: d[43..<54], as: UTF8.self).trimmingCharacters(in: .whitespaces)
    let perCluster = Int(d[13]) * 512
    let fatStart = u16(14) * 512
    let rootStart = fatStart + Int(d[16]) * u16(22) * 512
    let dataStart = rootStart + u16(17) * 32
    func next(_ cluster: Int) -> Int {
      let at = fatStart + cluster * 3 / 2
      let pair = u16(at)
      return cluster % 2 == 0 ? pair & 0xFFF : pair >> 4
    }
    func chain(_ first: Int) -> [UInt8] {
      var bytes = [UInt8](), cluster = first
      while cluster >= 2 && cluster < 0xFF8 {
        let at = dataStart + (cluster - 2) * perCluster
        bytes += d[at..<(at + perCluster)]
        cluster = next(cluster)
      }
      return bytes
    }
    func walk(_ entries: ArraySlice<UInt8>, _ folder: String) throws {
      var long = [Int: String]()
      for at in stride(from: entries.startIndex, to: entries.endIndex, by: 32) {
        let e = Array(entries[at..<(at + 32)])
        if e[0] == 0 { break }
        if e[0] == 0xE5 { continue }
        if e[11] == 0x0F {
          let units = [1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30].map {
            UInt16(e[$0]) | UInt16(e[$0 + 1]) << 8
          }
          long[Int(e[0] & 0x1F)] = String(
            decoding: units.prefix { $0 != 0 && $0 != 0xFFFF }, as: UTF16.self)
          continue
        }
        let short = Array(e[0..<11])
        if e[11] & 0x08 != 0 {
          label = String(decoding: short, as: UTF8.self).trimmingCharacters(in: .whitespaces)
          continue
        }
        let base = String(decoding: short[0..<8], as: UTF8.self)
          .trimmingCharacters(in: .whitespaces)
        let ext = String(decoding: short[8..<11], as: UTF8.self)
          .trimmingCharacters(in: .whitespaces)
        if base == "." || base == ".." { continue }
        let name =
          long.isEmpty
          ? (ext.isEmpty ? base : base + "." + ext)
          : long.keys.sorted().map { long[$0]! }.joined()
        if !long.isEmpty {
          let sum = short.reduce(UInt8(0)) { (($0 & 1) << 7 | $0 >> 1) &+ $1 }
          #expect(entries[at - 32 + 13] == sum, "checksum of \(name)")
        }
        long = [:]
        let path = folder + name
        let cluster = Int(e[26]) | Int(e[27]) << 8
        if e[11] & 0x10 != 0 {
          folders.insert(path)
          try walk(ArraySlice(chain(cluster)), path + "/")
        } else {
          let size = (28..<32).reduce(0) { $0 | Int(e[$1]) << (8 * ($1 - 28)) }
          files[path] = Data(chain(cluster).prefix(size))
        }
      }
    }
    try walk(d[rootStart..<dataStart], "")
  }
}

/// Whether macOS's own checker finds the disk without errors.
private func fsckPasses(_ disk: Data) throws -> Bool {
  let scratch = Scratch()
  let file = scratch.url.appendingPathComponent("disk.img")
  try disk.write(to: file)
  let fsck = Process()
  fsck.executableURL = URL(fileURLWithPath: "/sbin/fsck_msdos")
  fsck.arguments = ["-n", file.path]
  fsck.standardOutput = FileHandle.nullDevice
  fsck.standardError = FileHandle.nullDevice
  try fsck.run()
  fsck.waitUntilExit()
  return fsck.terminationStatus == 0
}

@Suite struct FAT12DiskTests {
  @Test func anEmptyDiskIsANamedFAT12DiskOf1MB() throws {
    let disk = try FAT12Disk.make(files: [:], label: "TINKTONE")
    #expect(disk.count == 1 << 20)
    #expect(try fsckPasses(disk))
    let contents = try FAT12Contents(disk)
    #expect(contents.bootLabel == "TINKTONE")
    #expect(contents.label == "TINKTONE")
    #expect(contents.files.isEmpty && contents.folders.isEmpty)
  }

  @Test func filesInTheRootKeepTheirNamesAndBytes() throws {
    let files = [
      "boot.py": Data((0..<1377).map { UInt8(truncatingIfNeeded: $0) }),
      "code.py": Data(repeating: 7, count: 512),
      "mic.py": Data(repeating: 9, count: 513),
      "settings.toml": Data(),
      ".metadata_never_index": Data(),
      ".Trash-1000": Data(),
      "x": Data("x".utf8),
    ]
    let disk = try FAT12Disk.make(files: files, label: "TINKTONE")
    #expect(try fsckPasses(disk))
    let contents = try FAT12Contents(disk)
    #expect(contents.files == files)
    #expect(contents.label == "TINKTONE")
  }

  @Test func filesInFoldersKeepTheirPaths() throws {
    var files = [
      ".fseventsd/no_log": Data(),
      "lib/adafruit_nau88l21.py": Data(repeating: 1, count: 2000),
      "code.py": Data("print(1)".utf8),
    ]
    // 30 long names take 60 entries: four clusters of folder.
    for i in 0..<30 { files["lib/adafruit_register/register_\(i).py"] = Data("\(i)".utf8) }
    let disk = try FAT12Disk.make(files: files, label: "TINKTONE")
    #expect(try fsckPasses(disk))
    let contents = try FAT12Contents(disk)
    #expect(contents.files == files)
    #expect(contents.folders == [".fseventsd", "lib", "lib/adafruit_register"])
  }

  @Test func firmwareThatDoesNotFitIsRefused() throws {
    // 2003 clusters of 512 bytes hold the files; more is refused.
    let full = ["a.py": Data(count: 2003 * 512)]
    #expect(try fsckPasses(try FAT12Disk.make(files: full, label: "TINKTONE")))
    #expect(throws: FAT12Disk.Failure.self) {
      try FAT12Disk.make(files: ["a.py": Data(count: 2003 * 512 + 1)], label: "TINKTONE")
    }
    #expect(throws: FAT12Disk.Failure.self) {
      try FAT12Disk.make(
        files: ["a.py": Data(count: 1003 * 512), "lib/b.py": Data(count: 1000 * 512)],
        label: "TINKTONE")
    }
  }

  @Test func aRootFolderOfMoreThan512EntriesIsRefused() {
    // The disk name takes one entry, so 511 short names fill the root folder.
    let files = Dictionary(uniqueKeysWithValues: (0..<512).map { ("F\($0)", Data()) })
    #expect(throws: Never.self) {
      try FAT12Disk.make(files: files.filter { $0.key != "F0" }, label: "TINKTONE")
    }
    #expect(throws: FAT12Disk.Failure.self) { try FAT12Disk.make(files: files, label: "TINKTONE") }
  }

  @Test func aDiskNameOtherThanCapitalsAndDigitsIsRefused() {
    for label in ["", "tinktone", "TINK TONE", "TINKTONETINK"] {
      #expect(throws: FAT12Disk.Failure.self) { try FAT12Disk.make(files: [:], label: label) }
    }
  }
}

@Suite struct MicUF2Tests {
  @Test func theUF2CarriesCircuitPythonAndADiskNamedTinktoneWithTheFirmware() throws {
    let firmware = [
      "boot.py": Data("boot".utf8), "code.py": Data("code".utf8),
      "lib/adafruit_register/i2c_bit.py": Data("bit".utf8),
    ]
    let python = circuitPython([0x1000_0000])
    let blocks = Block.read(try MicUF2.make(circuitPython: python, firmware: firmware))
    try #require(blocks.count == 4097)
    #expect(blocks[0].payload == Block.read(python)[0].payload)
    let disk = blocks.dropFirst().reduce(into: Data()) { $0.append($1.payload) }
    #expect(try fsckPasses(disk))
    let contents = try FAT12Contents(disk)
    #expect(contents.label == "TINKTONE" && contents.bootLabel == "TINKTONE")
    // What CircuitPython 11 puts on a new disk (supervisor/shared/filesystem.c), besides its
    // Hello World code.py and lib/, so macOS neither indexes the disk nor keeps a trash on it.
    let empty = Data()
    #expect(
      contents.files
        == firmware.merging(
          [
            ".fseventsd/no_log": empty, ".metadata_never_index": empty, ".Trashes": empty,
            ".Trash-1000": empty, "settings.toml": empty,
          ], uniquingKeysWith: { a, _ in a }))
  }
}
