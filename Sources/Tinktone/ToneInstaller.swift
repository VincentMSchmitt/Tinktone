import Foundation

struct ToneInstaller {
  enum InstallError: LocalizedError {
    case invalidConfig(String)
    case missingSource(String)
    case symbolicLink(String)
    case invalidDestination(String)
    case backupExists(String)
    case copyMismatch(String)

    var errorDescription: String? {
      switch self {
      case .invalidConfig(let reason): "Invalid tone config: \(reason)"
      case .missingSource(let path): "Missing tone source: \(path)"
      case .symbolicLink(let path): "Refusing symbolic link: \(path)"
      case .invalidDestination(let path): "Invalid tone destination: \(path)"
      case .backupExists(let path): "A backup already exists: \(path)"
      case .copyMismatch(let path): "Installed file did not match its source: \(path)"
      }
    }
  }

  private static let names = ["1.wav", "2.wav", "3.wav", "4.wav", "config.json"]
  private static let fileManager = FileManager.default

  static func install(from resources: URL, to disk: URL, backup: URL) throws {
    let resources = resources.standardizedFileURL
    let disk = disk.standardizedFileURL
    let backup = backup.standardizedFileURL
    let samples = resources.appendingPathComponent("samples", isDirectory: true)
    let config = resources.appendingPathComponent("config.json")

    try rejectSymlink(resources)
    try rejectSymlink(samples)
    try rejectSymlink(config)
    try requireDirectory(resources)
    try requireDirectory(samples)
    try requireRegularFile(config)

    let configData = try Data(contentsOf: config)
    try validateConfig(configData)
    var sources: [(name: String, data: Data)] = []
    for name in names.dropLast() {
      let source = samples.appendingPathComponent(name)
      try rejectSymlink(source)
      try requireRegularFile(source)
      sources.append((name, try Data(contentsOf: source)))
    }
    sources.append(("config.json", configData))

    try rejectSymlink(disk)
    try requireDirectory(disk)
    try rejectSymlink(backup)
    if fileManager.fileExists(atPath: backup.path) {
      try requireDirectory(backup)
    } else {
      try fileManager.createDirectory(at: backup, withIntermediateDirectories: true)
    }

    // Validate every destination and backup before creating backups or installing anything.
    for item in sources {
      let destination = disk.appendingPathComponent(item.name)
      let saved = backup.appendingPathComponent(item.name)
      try rejectSymlink(destination)
      try rejectSymlink(saved)
      if fileManager.fileExists(atPath: destination.path) {
        try requireRegularFile(destination)
      }
      if fileManager.fileExists(atPath: saved.path) {
        throw InstallError.backupExists(saved.path)
      }
    }

    // Preserve every replaced file before the first destination is changed.
    for item in sources {
      let destination = disk.appendingPathComponent(item.name)
      guard fileManager.fileExists(atPath: destination.path) else { continue }
      let saved = backup.appendingPathComponent(item.name)
      try Data(contentsOf: destination).write(to: saved, options: .atomic)
      try verifyEqual(destination, saved)
    }

    // Config is deliberately last, so it never points at a partial set of samples.
    for item in sources {
      let destination = disk.appendingPathComponent(item.name)
      try item.data.write(to: destination, options: .atomic)
      guard try Data(contentsOf: destination) == item.data else {
        throw InstallError.copyMismatch(destination.path)
      }
    }
  }

  private static func validateConfig(_ data: Data) throws {
    let object: Any
    do {
      object = try JSONSerialization.jsonObject(with: data)
    } catch {
      throw InstallError.invalidConfig("could not parse JSON")
    }
    guard let root = object as? [String: Any], let samples = root["samples"] as? [[String: Any]]
    else { throw InstallError.invalidConfig("expected a samples array") }

    let references = samples.compactMap { $0["file"] as? String }
    guard references.count == samples.count,
      references.count == 4,
      Set(references) == Set(names.dropLast())
    else {
      throw InstallError.invalidConfig("samples must reference 1.wav through 4.wav at the disk root")
    }
  }

  private static func verifyEqual(_ source: URL, _ destination: URL) throws {
    guard try Data(contentsOf: source) == Data(contentsOf: destination) else {
      throw InstallError.copyMismatch(destination.path)
    }
  }

  private static func rejectSymlink(_ url: URL) throws {
    if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
      throw InstallError.symbolicLink(url.path)
    }
  }

  private static func requireDirectory(_ url: URL) throws {
    var isDirectory: ObjCBool = false
    guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw InstallError.invalidDestination(url.path) }
  }

  private static func requireRegularFile(_ url: URL) throws {
    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    else { throw InstallError.missingSource(url.path) }
  }
}
