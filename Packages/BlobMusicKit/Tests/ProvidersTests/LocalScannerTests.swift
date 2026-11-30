import Testing
import Foundation
@testable import Providers
@testable import Core

@Suite("LocalScanner")
struct LocalScannerTests {
  private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("blobmusic-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func write(_ dir: URL, _ name: String, _ bytes: Data) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try bytes.write(to: url)
    return url
  }

  private struct FakeReader: FileTagReader {
    var tags: [String: FileTags]
    func read(_ url: URL) throws -> FileTags {
      tags[url.lastPathComponent] ?? FileTags(title: url.deletingPathExtension().lastPathComponent,
                                              artist: "Unknown", album: nil, durationMs: 0,
                                              codec: "flac", bitDepth: 24,
                                              sampleRateHz: 96_000, bitrateKbps: 0)
    }
  }

  @Test func scansSupportedExtensionsOnly() throws {
    let dir = try tempDir()
    _ = try write(dir, "a.flac", Data(repeating: 1, count: 64))
    _ = try write(dir, "b.txt", Data(repeating: 2, count: 64))
    let scanner = LocalScanner(reader: FakeReader(tags: [:]))
    let files = try scanner.scan([dir])
    #expect(files.count == 1)
    #expect(files.first?.url.lastPathComponent == "a.flac")
  }

  @Test func identicalContentIsDeduplicatedKeepingBestTier() throws {
    let dir = try tempDir()
    let bytes = Data(repeating: 7, count: 128)
    _ = try write(dir, "a.mp3", bytes)
    _ = try write(dir, "b.flac", bytes)
    let reader = FakeReader(tags: [
      "a.mp3": FileTags(title: "Song", artist: "A", album: nil, durationMs: 1000,
                        codec: "mp3", bitDepth: 0, sampleRateHz: 44_100, bitrateKbps: 320),
      "b.flac": FileTags(title: "Song", artist: "A", album: nil, durationMs: 1000,
                         codec: "flac", bitDepth: 24, sampleRateHz: 96_000, bitrateKbps: 0),
    ])
    let files = try LocalScanner(reader: reader).scan([dir])
    #expect(files.count == 1)
    #expect(files.first?.tags.codec == "flac")
  }

  @Test func differentContentSurvivesDedupe() throws {
    let dir = try tempDir()
    _ = try write(dir, "a.flac", Data(repeating: 1, count: 64))
    _ = try write(dir, "b.flac", Data(repeating: 2, count: 64))
    let files = try LocalScanner(reader: FakeReader(tags: [:])).scan([dir])
    #expect(files.count == 2)
  }

  @Test func hashIsStableAcrossScans() throws {
    let dir = try tempDir()
    _ = try write(dir, "a.flac", Data(repeating: 9, count: 512))
    let scanner = LocalScanner(reader: FakeReader(tags: [:]))
    let first = try scanner.scan([dir]).first?.contentHash
    let second = try scanner.scan([dir]).first?.contentHash
    #expect(first != nil && first == second)
  }
}
