import Foundation
import Core

enum DemoPlugin {
  static func manifest(id: String) -> PluginManifest {
    PluginManifest(id: id, version: "1.0.0", name: "Demo \(id)",
                   resources: [.catalog, .stream], types: ["track"],
                   catalogs: [.init(type: "track", id: "top", name: "Tendencias")])
  }

  static let catalogJSON = #"""
  { "metas": [
    { "id": "1", "type": "track", "name": "Bohemian Rhapsody", "artist": "Queen" },
    { "id": "2", "type": "track", "name": "Nights", "artist": "Frank Ocean" } ] }
  """#

  static let streamsJSON = #"""
  { "streams": [
    { "url": "https://demo.local/1-flac24.flac", "name": "RD",
      "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000, "sizeBytes": 42000000 } },
    { "url": "https://demo.local/1-mp3.mp3", "name": "RD",
      "quality": { "codec": "mp3", "bitrateKbps": 320, "sizeBytes": 9000000 } },
    { "infoHash": "0123456789abcdef0123456789abcdef01234567", "fileIdx": 0,
      "quality": { "codec": "flac", "bitDepth": 16, "sampleRateHz": 44100 } } ] }
  """#

  static let responses: [String: Data] = [
    "catalog/track/top.json": Data(catalogJSON.utf8),
    "stream/track/1.json": Data(streamsJSON.utf8),
  ]
}
