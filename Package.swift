// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Tinktone",
  platforms: [.macOS("26.0")],
  targets: [
    .executableTarget(name: "Tinktone", dependencies: ["MicImage"]),
    // The .uf2 that sets up a mic in one flash: CircuitPython and a mic disk with the firmware.
    .target(name: "MicImage"),
    .executableTarget(name: "MakeMicImage", dependencies: ["MicImage"]),
    .testTarget(
      name: "TinktoneTests",
      dependencies: ["Tinktone", "MicImage"],
      resources: [.copy("Fixtures")]
    ),
  ],
  swiftLanguageModes: [.v5]
)
