import Foundation
import Testing

@testable import Tinktone

@Suite struct ToneInstallerTests {
  @Test func installsSamplesThenRootConfigAndBacksUpReplacedFiles() throws {
    let (root, resources, disk, backup) = try makeLayout()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = FileManager.default
    try manager.createDirectory(at: disk, withIntermediateDirectories: true)
    try manager.createDirectory(at: backup, withIntermediateDirectories: true)
    try Data("old sample".utf8).write(to: disk.appendingPathComponent("1.wav"))
    try Data("old config".utf8).write(to: disk.appendingPathComponent("config.json"))
    try Data("factory".utf8).write(to: disk.appendingPathComponent("4_.wav"))
    try manager.createDirectory(at: disk.appendingPathComponent("samples"), withIntermediateDirectories: true)
    try Data("legacy".utf8).write(to: disk.appendingPathComponent("samples/legacy.wav"))

    try ToneInstaller.install(from: resources, to: disk, backup: backup)

    for name in ["1.wav", "2.wav", "3.wav", "4.wav", "config.json"] {
      #expect(try Data(contentsOf: disk.appendingPathComponent(name)) == Data(contentsOf: sourceURL(name, resources)))
    }
    #expect(try String(contentsOf: backup.appendingPathComponent("1.wav"), encoding: .utf8) == "old sample")
    #expect(try String(contentsOf: backup.appendingPathComponent("config.json"), encoding: .utf8) == "old config")
    #expect(try String(contentsOf: disk.appendingPathComponent("4_.wav"), encoding: .utf8) == "factory")
    #expect(try String(contentsOf: disk.appendingPathComponent("samples/legacy.wav"), encoding: .utf8) == "legacy")

    let installed = try JSONSerialization.jsonObject(with: Data(contentsOf: disk.appendingPathComponent("config.json"))) as! [String: Any]
    let configuredFiles = ((installed["samples"] as! [[String: Any]]).compactMap { $0["file"] as? String })
    #expect(Set(configuredFiles) == Set(["1.wav", "2.wav", "3.wav", "4.wav"]))
    #expect(configuredFiles.allSatisfy { !disk.appendingPathComponent($0).path.contains("/samples/") })
  }

  @Test func missingSourceFailsBeforeChangingDiskOrCreatingBackups() throws {
    let (root, resources, disk, backup) = try makeLayout(omit: "3.wav")
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = FileManager.default
    try manager.createDirectory(at: disk, withIntermediateDirectories: true)
    let existing = disk.appendingPathComponent("1.wav")
    try Data("keep me".utf8).write(to: existing)

    #expect(throws: ToneInstaller.InstallError.self) {
      try ToneInstaller.install(from: resources, to: disk, backup: backup)
    }
    #expect(try String(contentsOf: existing, encoding: .utf8) == "keep me")
    #expect(!manager.fileExists(atPath: backup.path))
    #expect(!manager.fileExists(atPath: disk.appendingPathComponent("config.json").path))
  }

  @Test func rejectsConfigWithUnexpectedSamplePathsBeforeWriting() throws {
    let (root, resources, disk, backup) = try makeLayout()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = FileManager.default
    try manager.createDirectory(at: disk, withIntermediateDirectories: true)
    let config = resources.appendingPathComponent("config.json")
    var text = try String(contentsOf: config, encoding: .utf8)
    text = text.replacingOccurrences(of: "1.wav", with: "samples/1.wav")
    try Data(text.utf8).write(to: config)

    #expect(throws: ToneInstaller.InstallError.self) {
      try ToneInstaller.install(from: resources, to: disk, backup: backup)
    }
    #expect(!manager.fileExists(atPath: disk.appendingPathComponent("1.wav").path))
    #expect(!manager.fileExists(atPath: backup.path))
  }

  @Test func repeatInstallKeepsThePreviousSet() throws {
    let (root, resources, disk, backup) = try makeLayout()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
    try ToneInstaller.install(from: resources, to: disk, backup: backup)
    let second = root.appendingPathComponent("second")
    try ToneInstaller.install(from: resources, to: disk, backup: second)
    for name in ["1.wav", "2.wav", "3.wav", "4.wav", "config.json"] {
      let previous = try Data(contentsOf: second.appendingPathComponent(name))
      #expect(try previous == Data(contentsOf: disk.appendingPathComponent(name)))
    }
  }

  /// The presets for mode LEDs 1–4 play the tones at a fixed pitch, alternating mode A and mode B,
  /// so each press of the mode button switches modes. The firmware takes presets only at 0–3.
  @Test func shippedConfigAlternatesModesOnEveryPosition() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("ting-config/config.json")
    let root = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let presets = try #require(root["presets"] as? [[String: Any]])
    #expect(presets.compactMap { $0["pos"] as? Int }.sorted() == [0, 1, 2, 3])
    for preset in presets {
      let position = try #require(preset["pos"] as? Int)
      let list = try #require(preset["list"] as? [[String: Any]])
      #expect(list.count == 1)
      #expect(list.first?["effect"] as? String == "SAMPLE")
      #expect(list.first?["pitch"] as? Double == (position % 2 == 0 ? 3.0 : 13.5))
      #expect(preset["handle"] == nil && preset["shake"] == nil && preset["lfo"] == nil)
    }
  }

  /// The shipped files are the "buttons off" tones, and the presets raise them to exactly the
  /// mode A and mode B tones the detector listens for.
  @Test func shippedTonesBecomeModeAAndModeBThroughThePresets() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("ting-config")
    let root = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("config.json")))
        as? [String: Any])
    let presets = try #require(root["presets"] as? [[String: Any]])
    let pitch = { (position: Int) -> Double? in
      presets.first { $0["pos"] as? Int == position }
        .flatMap { ($0["list"] as? [[String: Any]])?.first?["pitch"] as? Double }
    }
    let modeA = try #require(pitch(0)), modeB = try #require(pitch(1))
    for number in 1...4 {
      let data = try Data(contentsOf: folder.appendingPathComponent("samples/\(number).wav"))
      let start = try #require(data.range(of: Data("data".utf8))).upperBound + 4
      let samples = data[start...].withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
      let block = Array(samples[3000..<3800])
      var detector = Detector([:])
      #expect(detector.process(block).0 == buttonsOff)
      let played = try #require(ToneProbe.measure(block).frequency)
      let a = Double(frequencies[number - 1]), b = Double(frequencies[number + 3])
      #expect(abs(played * pow(2, modeA / 12) - a) < 5)
      #expect(abs(played * pow(2, modeB / 12) - b) < 5)
    }
  }

  private func makeLayout(omit: String? = nil) throws -> (URL, URL, URL, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let resources = root.appendingPathComponent("ting-config")
    let samples = resources.appendingPathComponent("samples")
    let disk = root.appendingPathComponent("mic")
    let backup = root.appendingPathComponent("backup")
    try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
    let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("ting-config")
    try Data(contentsOf: bundle.appendingPathComponent("config.json"))
      .write(to: resources.appendingPathComponent("config.json"))
    for number in 1...4 {
      let name = "\(number).wav"
      if name != omit {
        try Data(contentsOf: bundle.appendingPathComponent("samples/" + name))
          .write(to: samples.appendingPathComponent(name))
      }
    }
    return (root, resources, disk, backup)
  }

  private func sourceURL(_ name: String, _ resources: URL) -> URL {
    name == "config.json" ? resources.appendingPathComponent(name)
      : resources.appendingPathComponent("samples/" + name)
  }
}
