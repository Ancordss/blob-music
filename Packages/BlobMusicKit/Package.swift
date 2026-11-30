// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "BlobMusicKit",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "Core", targets: ["Core"]),
    .library(name: "Providers", targets: ["Providers"]),
    .executable(name: "blobmusic-cli", targets: ["CLI"]),
  ],
  targets: [
    .target(name: "Core"),
    .target(name: "Providers", dependencies: ["Core"]),
    .executableTarget(name: "CLI", dependencies: ["Core", "Providers"],
                      path: "Sources/CLI"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
    .testTarget(name: "ProvidersTests", dependencies: ["Providers", "Core"]),
  ]
)
