import Foundation
import Testing
@testable import Core

@Suite("PluginRequest")
struct PluginRequestTests {
  private let base = URL(string: "https://plug.example/music")!

  @Test func buildsManifestURL() {
    #expect(PluginRequest.manifest(base).absoluteString == "https://plug.example/music/manifest.json")
  }

  @Test func stripsTrailingSlash() {
    let withSlash = URL(string: "https://plug.example/music/")!
    #expect(PluginRequest.manifest(withSlash).absoluteString == "https://plug.example/music/manifest.json")
  }

  @Test func buildsCatalogWithSkip() {
    let url = PluginRequest.catalog(base, type: "track", id: "trending", skip: 50)
    #expect(url.absoluteString == "https://plug.example/music/catalog/track/trending.json?skip=50")
  }

  @Test func omitsSkipWhenZero() {
    let url = PluginRequest.catalog(base, type: "track", id: "trending", skip: 0)
    #expect(url.absoluteString == "https://plug.example/music/catalog/track/trending.json")
  }

  @Test func encodesIdentifiersWithColons() {
    let url = PluginRequest.stream(base, type: "track", id: "blob:track:42")
    #expect(url.absoluteString == "https://plug.example/music/stream/track/blob%3Atrack%3A42.json")
  }

  @Test func keepsConfigPath() {
    let configured = URL(string: "https://plug.example/music/abc123")!
    #expect(PluginRequest.manifest(configured).absoluteString
            == "https://plug.example/music/abc123/manifest.json")
  }
}

@Suite("PluginClient")
struct PluginClientTests {
  private func target(_ host: String) -> PluginTarget {
    PluginTarget(id: "p1", base: URL(string: host)!)
  }

  private let manifestJSON = #"""
  { "id": "p1", "version": "1", "name": "P1",
    "resources": ["catalog", "stream"], "types": ["track"],
    "catalogs": [{ "type": "track", "id": "trending" }] }
  """#

  @Test func fetchesManifest() async throws {
    let client = StubPluginClient(responses: ["manifest.json": Data(manifestJSON.utf8)])
    let fetched = try await client.manifest(from: target("https://p1.example"))
    #expect(fetched.id == "p1")
    #expect(fetched.servesStreams)
  }

  @Test func fetchesStreamsAndRank() async throws {
    let json = #"""
    { "streams": [
      { "url": "https://cdn/a.flac", "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000 } },
      { "url": "https://cdn/b.mp3", "quality": { "codec": "mp3", "bitrateKbps": 320 } } ] }
    """#
    let client = StubPluginClient(responses: ["stream/track/x.json": Data(json.utf8)])
    let response = try await client.streams(from: target("https://p1.example"),
                                            type: "track", id: "x")
    let ranked = StreamAggregator.rank(response.streams.map { ("p1", $0) })
    #expect(ranked.first?.entry.quality?.bitDepth == 24)
  }

  @Test func surfacesTransportError() async {
    let client = StubPluginClient(responses: [:], failingPaths: ["manifest.json"])
    await #expect(throws: PluginError.transport("manifest.json")) {
      _ = try await client.manifest(from: target("https://p1.example"))
    }
  }

  @Test func rejectsUndecodableManifest() async {
    let client = StubPluginClient(responses: ["manifest.json": Data(#"{"id": 1}"#.utf8)])
    await #expect(throws: PluginError.decoding) {
      _ = try await client.manifest(from: target("https://p1.example"))
    }
  }
}

@Suite("PluginRegistry")
struct PluginRegistryTests {
  @Test func installsAndLooksUp() {
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    #expect(registry.enabled.count == 1)
    #expect(registry.plugin(for: "a")?.base.absoluteString == "https://a.example")
  }

  @Test func reinstallReplacesByID() {
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://old.example")!)
    registry.install(.fixture("a"), base: URL(string: "https://new.example")!)
    #expect(registry.enabled.count == 1)
    #expect(registry.plugin(for: "a")?.base.absoluteString == "https://new.example")
  }

  @Test func disablingHidesFromQueries() {
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    registry.setEnabled(false, for: "a")
    #expect(registry.enabled.isEmpty)
    #expect(registry.plugin(for: "a")?.enabled == false)
  }

  @Test func routesByIdPrefix() {
    var registry = PluginRegistry()
    registry.install(.fixture("music"), base: URL(string: "https://m.example")!, idPrefixes: ["blob:"])
    registry.install(.fixture("any"), base: URL(string: "https://x.example")!)
    #expect(registry.plugins(for: "blob:track:1").map(\.manifest.id) == ["music", "any"])
    #expect(registry.plugins(for: "other:1").map(\.manifest.id) == ["any"])
  }

  @Test func removeDropsIt() {
    var registry = PluginRegistry()
    registry.install(.fixture("a"), base: URL(string: "https://a.example")!)
    registry.remove("a")
    #expect(registry.all.isEmpty)
    #expect(registry.plugin(for: "a") == nil)
  }
}

@Suite("PluginSearch")
struct PluginSearchTests {
  private let catalogJSON = #"{ "metas": [{ "id": "1", "type": "track", "name": "Bohemian Rhapsody" }] }"#
  private let streamJSON = #"""
  { "streams": [{ "url": "https://cdn/a.flac", "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000 } }] }
  """#

  private func registry(_ ids: [String]) -> PluginRegistry {
    var registry = PluginRegistry()
    for id in ids {
      registry.install(.fixture(id), base: URL(string: "https://\(id).example")!)
    }
    return registry
  }

  @Test func mergesResultsFromAllPlugins() async {
    let client = StubPluginClient(responses: ["catalog/track/top.json": Data(catalogJSON.utf8)])
    let result = await PluginSearch(client: client, registry: registry(["a", "b"]))
      .catalog(type: "track", id: "top")
    #expect(result.items.count == 2)
    #expect(result.failures.isEmpty)
  }

  @Test func partialResultsWhenOnePluginFails() async {
    let client = StubPluginClient(responses: [:], failingPaths: ["catalog/track/top.json"])
    let result = await PluginSearch(client: client, registry: registry(["a", "b"]))
      .catalog(type: "track", id: "top")
    #expect(result.items.isEmpty)
    #expect(result.failures == ["a", "b"])
  }

  @Test func disabledPluginsAreNotQueried() async {
    var pluginRegistry = registry(["a"])
    pluginRegistry.setEnabled(false, for: "a")
    let client = StubPluginClient(responses: ["catalog/track/top.json": Data(catalogJSON.utf8)])
    let result = await PluginSearch(client: client, registry: pluginRegistry)
      .catalog(type: "track", id: "top")
    #expect(result.items.isEmpty)
    #expect(result.failures.isEmpty)
  }

  @Test func ranksStreamsAcrossPlugins() async {
    let client = StubPluginClient(responses: ["stream/track/1.json": Data(streamJSON.utf8)])
    let candidates = await PluginSearch(client: client, registry: registry(["a", "b"]))
      .streams(type: "track", id: "1")
    #expect(candidates.count == 1)
    #expect(candidates.first?.tier?.bitDepth == 24)
  }

  @Test func streamsRespectIDPrefixes() async {
    var pluginRegistry = PluginRegistry()
    pluginRegistry.install(.fixture("music"), base: URL(string: "https://m.example")!, idPrefixes: ["blob:"])
    let client = StubPluginClient(responses: ["stream/track/x.json": Data(streamJSON.utf8)])
    let candidates = await PluginSearch(client: client, registry: pluginRegistry)
      .streams(type: "track", id: "otro:x")
    #expect(candidates.isEmpty)
  }
}

extension PluginManifest {
  static func fixture(_ id: String) -> PluginManifest {
    PluginManifest(id: id, version: "1", name: id,
                   resources: [.catalog, .stream], types: ["track"])
  }
}
