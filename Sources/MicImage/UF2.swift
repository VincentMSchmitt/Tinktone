import Foundation

/// The UF2 file the mic's boot drive takes: 512-byte blocks, each carrying 256 bytes and the
/// flash address they go to.
public enum UF2 {
  /// Where CircuitPython 11 keeps the mic disk on the EP-2350: after 1020 KB of firmware and
  /// 4 KB of saved settings (ports/raspberrypi/mpconfigport.h), up to the end of the 2 MB flash.
  public static let diskAddress: UInt32 = 0x1000_0000 + 1024 * 1024
  public static let diskSize = 1024 * 1024
  /// The RP2350 family that CircuitPython's blocks carry, and so the disk's blocks too.
  static let family: UInt32 = 0xE48B_FF59
  static let flagFamily: UInt32 = 0x2000
  static let magic: (UInt32, UInt32, UInt32) = (0x0A32_4655, 0x9E5D_5157, 0x0AB1_6F30)
  static let payloadSize = 256

  public struct Failure: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
  }

  /// CircuitPython's blocks, then `disk` where CircuitPython 11 keeps the mic disk, numbered
  /// as one file.
  public static func join(circuitPython: Data, disk: Data) throws -> Data {
    var pieces = try blocks(of: circuitPython, named: "CircuitPython’s file")
    for (block, piece) in pieces.enumerated()
    where UInt64(piece.address) + UInt64(piece.payload.count) > UInt64(diskAddress) {
      throw Failure(
        "CircuitPython reaches the mic disk at 0x\(String(diskAddress, radix: 16)): block "
          + "\(block) writes to 0x\(String(piece.address, radix: 16)).")
    }
    guard disk.count == diskSize else {
      throw Failure("The mic disk has \(disk.count) bytes, not \(diskSize).")
    }
    let image = [UInt8](disk)
    for offset in stride(from: 0, to: image.count, by: payloadSize) {
      pieces.append(
        (diskAddress + UInt32(offset), image[offset..<(offset + payloadSize)]))
    }
    var file = Data(capacity: pieces.count * 512)
    for (number, piece) in pieces.enumerated() {
      var block = [UInt8]()
      block.reserveCapacity(512)
      for value in [
        magic.0, magic.1, flagFamily, piece.address, UInt32(piece.payload.count),
        UInt32(number), UInt32(pieces.count), family,
      ] {
        withUnsafeBytes(of: value.littleEndian) { block.append(contentsOf: $0) }
      }
      block.append(contentsOf: piece.payload)
      block.append(contentsOf: [UInt8](repeating: 0, count: 476 - piece.payload.count))
      withUnsafeBytes(of: magic.2.littleEndian) { block.append(contentsOf: $0) }
      file.append(contentsOf: block)
    }
    return file
  }

  /// The data a UF2 file for the RP2350 carries, joined block by block in the file's order.
  public static func data(of file: Data, named name: String) throws -> Data {
    try blocks(of: file, named: name).reduce(into: Data()) { $0.append(contentsOf: $1.payload) }
  }

  /// The blocks of a UF2 file for the RP2350, in the file's order; `name` says which file a
  /// failure is about.
  static func blocks(of file: Data, named name: String) throws -> [(
    address: UInt32, payload: ArraySlice<UInt8>
  )] {
    let bytes = [UInt8](file)
    guard !bytes.isEmpty, bytes.count % 512 == 0 else {
      throw Failure("\(name) isn’t a UF2 file: its size isn’t a multiple of 512.")
    }
    var blocks = [(address: UInt32, payload: ArraySlice<UInt8>)]()
    for at in stride(from: 0, to: bytes.count, by: 512) {
      let block = at / 512
      guard word(bytes, at) == magic.0, word(bytes, at + 4) == magic.1,
        word(bytes, at + 508) == magic.2
      else { throw Failure("Block \(block) of \(name) isn’t a UF2 block.") }
      guard word(bytes, at + 8) & flagFamily != 0, word(bytes, at + 28) == family else {
        throw Failure("Block \(block) of \(name) isn’t for the RP2350.")
      }
      let size = Int(word(bytes, at + 16))
      guard size <= 476 else { throw Failure("Block \(block) of \(name) is broken.") }
      blocks.append((word(bytes, at + 12), bytes[(at + 32)..<(at + 32 + size)]))
    }
    return blocks
  }

  private static func word(_ bytes: [UInt8], _ at: Int) -> UInt32 {
    (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[at + $1]) << (8 * $1) }
  }
}
