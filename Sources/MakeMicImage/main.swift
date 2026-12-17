// Writes the .uf2 that sets up a mic in one flash (ADR 8), for packaging/build-swift.sh:
//
//   MakeMicImage CIRCUITPYTHON.uf2 FIRMWARE-FOLDER OUT.uf2
//
// FIRMWARE-FOLDER holds the files that go onto the mic disk, at the paths they get there.
import Foundation
import MicImage

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
  FileHandle.standardError.write(
    Data("usage: MakeMicImage CIRCUITPYTHON.uf2 FIRMWARE-FOLDER OUT.uf2\n".utf8))
  exit(2)
}
do {
  let circuitPython = try Data(contentsOf: URL(fileURLWithPath: arguments[1]))
  let folder = URL(fileURLWithPath: arguments[2])
  var firmware = [String: Data]()
  for case let path as String in FileManager.default.enumerator(atPath: folder.path) ?? .init() {
    let url = folder.appendingPathComponent(path)
    guard !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }),
      (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true
    else { continue }
    firmware[path] = try Data(contentsOf: url)
  }
  guard !firmware.isEmpty else { throw MakeFailure("No firmware in \(folder.path).") }
  let uf2 = try MicUF2.make(circuitPython: circuitPython, firmware: firmware)
  try uf2.write(to: URL(fileURLWithPath: arguments[3]))
  print("\(arguments[3]): CircuitPython and \(firmware.count) firmware files, \(uf2.count) bytes")
} catch {
  FileHandle.standardError.write(Data("MakeMicImage: \(error)\n".utf8))
  exit(1)
}

struct MakeFailure: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
