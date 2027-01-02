// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Tinktone",
  platforms: [.macOS("27.0")],
  dependencies: [
    // Finds and installs Tinktone's own updates (ADR 13).
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2")
  ],
  targets: [
    .executableTarget(
      name: "Tinktone",
      dependencies: ["MicImage", .product(name: "Sparkle", package: "Sparkle")],
      // build-swift.sh puts the framework into the app there.
      linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
    ),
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
