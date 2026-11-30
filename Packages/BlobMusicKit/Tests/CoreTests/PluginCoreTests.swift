import Foundation
import Testing
@testable import Core

@Suite("PluginManifest")
struct PluginManifestTests {
  private let simple = #"""
  {
    "id": "org.blobmusic.debrid",
    "version": "1.0.0",
    "name": "Debrid streams",
    "description": "Fuentes desde tu cuenta debrid",
    "resources": ["catalog", "stream", "subtitles"],
    "types": ["track", "album"],
    "catalogs": [
      { "type": "track", "id": "trending", "name": "Tendencias",
        "extra": [{ "name": "skip", "isRequired": false }] }
    ],
    "idPrefixes": ["tt", "blob:"]
  }
  """#

  @Test func decodesStringResourcesAndCatalogs() throws {
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(simple.utf8))
    #expect(manifest.id == "org.blobmusic.debrid")
    #expect(manifest.resources == [.catalog, .stream])
    #expect(manifest.types == ["track", "album"])
    #expect(manifest.catalogs.first?.id == "trending")
    #expect(manifest.catalogs.first?.extra?.first?.name == "skip")
    #expect(manifest.servesStreams)
  }

  @Test func ignoresUnknownResources() throws {
    let json = #"""
    { "id": "x", "version": "1", "name": "x",
      "resources": ["stream", "subtitles", "addon_catalog"], "types": ["track"] }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    #expect(manifest.resources == [.stream])
  }

  @Test func decodesObjectResources() throws {
    let json = #"""
    { "id": "x", "version": "1", "name": "x", "types": ["track"],
      "resources": [
        { "name": "catalog", "types": ["track"], "idPrefixes": ["blob:"] },
        { "name": "stream", "types": ["track"] }
      ] }
    """#
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    #expect(manifest.resources == [.catalog, .stream])
  }

  @Test func idPrefixesGateRequests() throws {
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(simple.utf8))
    #expect(manifest.accepts(id: "blob:track:42"))
    #expect(!manifest.accepts(id: "spotify:track:42"))
  }

  @Test func emptyPrefixesAcceptEverything() throws {
    let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(simple.utf8))
    let unrestricted = PluginManifest.withoutPrefixesForTesting
    #expect(unrestricted.accepts(id: "cualquier-cosa"))
    #expect(manifest.idPrefixes?.count == 2)
  }
}

@Suite("PluginItems")
struct PluginItemsTests {
  @Test func skipsMalformedItemsInsteadOfEmptyingTheCatalog() throws {
    let json = #"""
    { "metas": [
      { "id": "a", "type": "track", "name": "A" },
      { "id": "b" },
      { "id": "c", "type": "track", "name": "C", "artist": ["x", "y"] }
    ] }
    """#
    let page = try JSONDecoder().decode(PluginItems.self, from: Data(json.utf8))
    #expect(page.items.map(\.id) == ["a", "c"])
  }

  @Test func acceptsItemsKeyToo() throws {
    let json = #"{ "items": [{ "id": "a", "type": "track", "name": "A" }] }"#
    let page = try JSONDecoder().decode(PluginItems.self, from: Data(json.utf8))
    #expect(page.items.count == 1)
  }

  @Test func missingBothKeysIsEmptyNotCrash() throws {
    let page = try JSONDecoder().decode(PluginItems.self, from: Data("{}".utf8))
    #expect(page.items.isEmpty)
  }
}

@Suite("StreamAggregator")
struct StreamAggregatorTests {
  private func entry(_ codec: String, _ bitDepth: Int?, _ rate: Int?, _ kbps: Int?,
                     url: String? = nil, hash: String? = nil, fileIdx: Int? = nil) -> StreamEntry {
    StreamEntry(url: url, infoHash: hash, fileIdx: fileIdx,
                quality: .init(codec: codec, bitDepth: bitDepth,
                               sampleRateHz: rate, bitrateKbps: kbps))
  }

  @Test func decodesStreamResponseWithQualityAndHints() throws {
    let json = #"""
    { "streams": [
      { "url": "https://cdn.example/a.flac", "name": "RD",
        "title": "A Night at the Opera · FLAC 24/96",
        "behaviorHints": { "notWebReady": true, "bingeGroup": "queen" },
        "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000 } },
      { "infoHash": "0123456789ABCDEF0123456789ABCDEF01234567", "fileIdx": 3,
        "quality": { "codec": "flac", "bitDepth": 16, "sampleRateHz": 44100 } }
    ] }
    """#
    let response = try JSONDecoder().decode(StreamResponse.self, from: Data(json.utf8))
    #expect(response.streams.count == 2)
    #expect(response.streams[0].behaviorHints?.notWebReady == true)
    #expect(response.streams[0].quality?.bitDepth == 24)
    #expect(response.streams[1].fileIdx == 3)
  }

  @Test func ranksByLadderThenBitrate() {
    let ranked = StreamAggregator.rank([
      ("mp3", entry("mp3", 0, 44_100, 320, url: "u1")),
      ("flac16", entry("flac", 16, 44_100, 0, url: "u2")),
      ("flac24", entry("flac", 24, 96_000, 0, url: "u3")),
    ])
    #expect(ranked.map(\.pluginId) == ["flac24", "flac16", "mp3"])
    #expect(ranked.first?.tier?.bitDepth == 24)
  }

  @Test func unknownQualityGoesLast() {
    let ranked = StreamAggregator.rank([
      ("nometa", StreamEntry(url: "https://x/y")),
      ("flac", entry("flac", 16, 44_100, 0, url: "u2")),
    ])
    #expect(ranked.map(\.pluginId) == ["flac", "nometa"])
    #expect(ranked.last?.tier == nil)
  }

  @Test func deduplicatesSameURLAcrossPlugins() {
    let ranked = StreamAggregator.rank([
      ("a", entry("flac", 24, 96_000, 0, url: "https://cdn/same.flac")),
      ("b", entry("flac", 24, 96_000, 0, url: "https://cdn/same.flac")),
    ])
    #expect(ranked.count == 1)
    #expect(ranked.first?.pluginId == "a")
  }

  @Test func deduplicatesSameHashAndFileIndex() {
    let hash = "0123456789abcdef0123456789abcdef01234567"
    let ranked = StreamAggregator.rank([
      ("a", entry("flac", 16, 44_100, 0, hash: hash, fileIdx: 2)),
      ("b", entry("flac", 16, 44_100, 0, hash: hash.uppercased(), fileIdx: 2)),
      ("c", entry("flac", 16, 44_100, 0, hash: hash, fileIdx: 9)),
    ])
    #expect(ranked.count == 2)
  }

  @Test func tiesBreakDeterministically() {
    let entries = [
      ("zeta", entry("flac", 16, 44_100, 0, url: "https://b")),
      ("alfa", entry("flac", 16, 44_100, 0, url: "https://a")),
    ]
    #expect(StreamAggregator.rank(entries).map(\.pluginId) == ["alfa", "zeta"])
    #expect(StreamAggregator.rank(entries).map(\.pluginId) == ["alfa", "zeta"])
  }
}

@Suite("Magnet")
struct MagnetTests {
  @Test func parsesHex() throws {
    let magnet = try #require(Magnet.parse(
      "magnet:?xt=urn:btih:0123456789ABCDEF0123456789ABCDEF01234567&dn=Queen%20-%20Opera"))
    #expect(magnet.infoHash == "0123456789abcdef0123456789abcdef01234567")
    #expect(magnet.displayName == "Queen - Opera")
  }

  @Test func parsesBase32() throws {
    let magnet = try #require(Magnet.parse(
      "magnet:?xt=urn:btih:aerukz4jvpg66ajdivtytk6n54asgrlh"))
    #expect(magnet.infoHash == "0123456789abcdef0123456789abcdef01234567")
  }

  @Test func collectsTrackers() throws {
    let magnet = try #require(Magnet.parse(
      "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&tr=udp%3A%2F%2Ftracker.one%3A80&tr=udp%3A%2F%2Ftracker.two%3A80"))
    #expect(magnet.trackers == ["udp://tracker.one:80", "udp://tracker.two:80"])
  }

  @Test func rejectsGarbage() {
    #expect(Magnet.parse("https://example.com/a.flac") == nil)
    #expect(Magnet.parse("magnet:?dn=solo-nombre") == nil)
    #expect(Magnet.parse("magnet:?xt=urn:btih:not-a-hash") == nil)
    // '0' no existe en el alfabeto base32 (a-z + 2-7)
    #expect(Magnet.parse("magnet:?xt=urn:btih:00000000000000000000000000000000") == nil)
    #expect(Magnet.parse("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef0123456") == nil)
  }

  @Test func normalizesEitherCase() {
    #expect(Magnet.normalizeHash("0123456789ABCDEF0123456789ABCDEF01234567")
            == "0123456789abcdef0123456789abcdef01234567")
    #expect(Magnet.normalizeHash("0123456789abcdef0123456789abcdef0123456") == nil)
  }
}

@Suite("DebridLink")
struct DebridLinkTests {
  @Test func prefersDirectURL() throws {
    let link = try #require(DebridLink.from(StreamEntry(url: "https://cdn/x.flac",
                                                       infoHash: "0123456789abcdef0123456789abcdef01234567")))
    guard case .directURL(let url) = link.kind else {
      Issue.record("esperaba directURL"); return
    }
    #expect(url.host == "cdn")
  }

  @Test func fallsBackToTorrent() throws {
    let link = try #require(DebridLink.from(StreamEntry(
      infoHash: "0123456789ABCDEF0123456789ABCDEF01234567", fileIdx: 4)))
    guard case .torrent(let hash, let idx) = link.kind else {
      Issue.record("esperaba torrent"); return
    }
    #expect(hash == "0123456789abcdef0123456789abcdef01234567")
    #expect(idx == 4)
  }

  @Test func rejectsEntriesWithoutTarget() {
    #expect(DebridLink.from(StreamEntry(url: "not a url", infoHash: "xyz")) == nil)
    #expect(DebridLink.from(StreamEntry()) == nil)
  }
}

extension PluginManifest {
  static var withoutPrefixesForTesting: PluginManifest {
    let json = #"""
    { "id": "x", "version": "1", "name": "x", "types": ["track"],
      "resources": ["stream"] }
    """#
    return try! JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
  }
}
