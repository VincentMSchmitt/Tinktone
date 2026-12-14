// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Tinktone",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "Tinktone"),
    .testTarget(
      name: "TinktoneTests",
      dependencies: ["Tinktone"],
      resources: [.copy("Fixtures")]
    ),
  ],
  swiftLanguageModes: [.v5]
)
