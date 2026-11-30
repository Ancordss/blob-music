// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "BlobMusicKit",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "Core", targets: ["Core"]),
    .library(name: "Providers", targets: ["Providers"]),
    .library(name: "Playback", targets: ["Playback"]),
    .executable(name: "blobmusic-cli", targets: ["CLI"]),
    .executable(name: "BlobMusic", targets: ["BlobMusic"]),
  ],
  targets: [
    .target(name: "Core"),
    .target(name: "Providers", dependencies: ["Core"]),
    .target(name: "Playback", dependencies: ["Core"]),
    .executableTarget(name: "CLI", dependencies: ["Core", "Providers"],
                      path: "Sources/CLI"),
    .executableTarget(name: "BlobMusic", dependencies: ["Core", "Playback", "Providers"],
                      path: "Sources/BlobMusic"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
    .testTarget(name: "ProvidersTests", dependencies: ["Providers", "Core"]),
    .testTarget(name: "PlaybackTests", dependencies: ["Playback", "Core"]),
  ]
)
