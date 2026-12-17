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
    let firmware = [UInt8](circuitPython)
    guard !firmware.isEmpty, firmware.count % 512 == 0 else {
      throw Failure("CircuitPython's file isn't a UF2 file: its size isn't a multiple of 512.")
    }
    var pieces = [(address: UInt32, payload: ArraySlice<UInt8>)]()
    for at in stride(from: 0, to: firmware.count, by: 512) {
      let block = at / 512
      guard word(firmware, at) == magic.0, word(firmware, at + 4) == magic.1,
        word(firmware, at + 508) == magic.2
      else { throw Failure("Block \(block) of CircuitPython's file isn't a UF2 block.") }
      guard word(firmware, at + 8) & flagFamily != 0, word(firmware, at + 28) == family else {
        throw Failure("Block \(block) of CircuitPython's file isn't for the RP2350.")
      }
      let address = word(firmware, at + 12)
      let size = Int(word(firmware, at + 16))
      guard size <= 476 else { throw Failure("Block \(block) of CircuitPython's file is broken.") }
      guard UInt64(address) + UInt64(size) <= UInt64(diskAddress) else {
        throw Failure(
          "CircuitPython reaches the mic disk at 0x\(String(diskAddress, radix: 16)): block "
            + "\(block) writes to 0x\(String(address, radix: 16)).")
      }
      pieces.append((address, firmware[(at + 32)..<(at + 32 + size)]))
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

  private static func word(_ bytes: [UInt8], _ at: Int) -> UInt32 {
    (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[at + $1]) << (8 * $1) }
  }
}
