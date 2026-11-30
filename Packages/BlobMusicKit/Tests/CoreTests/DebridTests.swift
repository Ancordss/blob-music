import Foundation
import Testing
@testable import Core

/// Transporte guionizado: cada paso casa por método y sufijo de ruta.
final class ScriptedHTTP: DebridHTTP, @unchecked Sendable {
  struct Step {
    let method: String
    let pathSuffix: String
    let status: Int
    let body: String
  }

  private var steps: [Step]
  private(set) var log: [DebridRequest] = []

  init(_ steps: [Step]) { self.steps = steps }

  func send(_ request: DebridRequest) async throws -> DebridResponse {
    log.append(request)
    guard let index = steps.firstIndex(where: {
      $0.method == request.method && request.url.path.hasSuffix($0.pathSuffix)
    }) else {
      throw DebridError.rejected("paso inesperado: \(request.method) \(request.url.path)")
    }
    let step = steps.remove(at: index)
    return DebridResponse(status: step.status, data: Data(step.body.utf8))
  }
}

@Suite("RealDebrid")
struct RealDebridTests {
  private let hash = "0123456789abcdef0123456789abcdef01234567"
  private let cached = #"{"0123456789abcdef0123456789abcdef01234567":{"rd":[{"file.flac":{"filesize":1000,"filename":"file.flac"}}]}}"#

  private func provider(_ http: ScriptedHTTP) -> RealDebridProvider {
    RealDebridProvider(token: "TOKEN", http: http, maxPolls: 2,
                       pollDelay: .milliseconds(1))
  }

  @Test func resolvesCachedTorrentToURL() async throws {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 200, body: cached),
      .init(method: "POST", pathSuffix: "/torrents/addMagnet", status: 201, body: #"{"id":"ABC","uri":"x"}"#),
      .init(method: "GET", pathSuffix: "/torrents/info/ABC", status: 200,
            body: #"{"id":"ABC","status":"downloaded","links":["https://real-debrid.com/d/1"]}"#),
      .init(method: "POST", pathSuffix: "/unrestrict/link", status: 200,
            body: #"{"download":"https://cdn.rd/1.flac"}"#),
    ])

    let url = try await provider(http).resolve(
      DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    #expect(url.absoluteString == "https://cdn.rd/1.flac")
    #expect(http.log.count == 4)
    #expect(http.log.allSatisfy { $0.headers["Authorization"] == "Bearer TOKEN" })
  }

  @Test func selectsFilesWhenWaiting() async throws {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 200, body: cached),
      .init(method: "POST", pathSuffix: "/torrents/addMagnet", status: 201, body: #"{"id":"ABC","uri":"x"}"#),
      .init(method: "GET", pathSuffix: "/torrents/info/ABC", status: 200,
            body: #"{"id":"ABC","status":"waiting_files_selection"}"#),
      .init(method: "POST", pathSuffix: "/torrents/selectFiles/ABC", status: 204, body: ""),
      .init(method: "GET", pathSuffix: "/torrents/info/ABC", status: 200,
            body: #"{"id":"ABC","status":"downloaded","links":["https://real-debrid.com/d/1"]}"#),
      .init(method: "POST", pathSuffix: "/unrestrict/link", status: 200,
            body: #"{"download":"https://cdn.rd/2.flac"}"#),
    ])

    let url = try await provider(http).resolve(
      DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    #expect(url.absoluteString == "https://cdn.rd/2.flac")
    #expect(http.log.contains { $0.url.path.hasSuffix("/selectFiles/ABC") })
  }

  @Test func picksLinkByFileIndex() async throws {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 200, body: cached),
      .init(method: "POST", pathSuffix: "/torrents/addMagnet", status: 201, body: #"{"id":"ABC","uri":"x"}"#),
      .init(method: "GET", pathSuffix: "/torrents/info/ABC", status: 200,
            body: #"{"id":"ABC","status":"downloaded","links":["https://rd/0","https://rd/1"]}"#),
      .init(method: "POST", pathSuffix: "/unrestrict/link", status: 200,
            body: #"{"download":"https://cdn.rd/1.flac"}"#),
    ])
    _ = try await provider(http).resolve(
      DebridLink(kind: .torrent(infoHash: hash, fileIdx: 1)))
    let unrestrict = try #require(http.log.last)
    let body = String(decoding: unrestrict.body ?? Data(), as: UTF8.self)
    #expect(body.contains("link=https://rd/1"))
  }

  @Test func uncachedTorrentThrowsNotCached() async {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 200, body: "{}"),
    ])
    await #expect(throws: DebridError.notCached) {
      _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    }
  }

  @Test func unauthorizedIsMapped() async {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 401, body: "{}"),
    ])
    await #expect(throws: DebridError.unauthorized) {
      _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    }
  }

  @Test func rateLimitIsMapped() async {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 429, body: ""),
    ])
    await #expect(throws: DebridError.rateLimited) {
      _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    }
  }

  @Test func deadTorrentIsRejected() async {
    let http = ScriptedHTTP([
      .init(method: "GET", pathSuffix: "/torrents/instantAvailability/\(hash)", status: 200, body: cached),
      .init(method: "POST", pathSuffix: "/torrents/addMagnet", status: 201, body: #"{"id":"ABC","uri":"x"}"#),
      .init(method: "GET", pathSuffix: "/torrents/info/ABC", status: 200,
            body: #"{"id":"ABC","status":"dead"}"#),
    ])
    await #expect(throws: DebridError.rejected("torrent muerto")) {
      _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    }
  }

  @Test func directURLNeedsNoNetwork() async throws {
    let http = ScriptedHTTP([])
    let url = try await provider(http).resolve(
      DebridLink(kind: .directURL(URL(string: "https://cdn/x.flac")!)))
    #expect(url.absoluteString == "https://cdn/x.flac")
    #expect(http.log.isEmpty)
  }
}

@Suite("PluginInstaller")
struct PluginInstallerTests {
  private let manifestJSON = #"""
  { "id": "demo", "version": "1", "name": "Demo",
    "resources": ["catalog", "stream"], "types": ["track"] }
  """#

  @Test func installsFromManifestURL() async throws {
    let client = StubPluginClient(responses: ["manifest.json": Data(manifestJSON.utf8)])
    let installer = PluginInstaller(client: client)
    let installed = try await installer.install(from: URL(string: "https://p.example/music/manifest.json")!)
    #expect(installed.manifest.id == "demo")
    #expect(installed.base.absoluteString == "https://p.example/music")
  }

  @Test func acceptsBareBaseURL() async throws {
    let client = StubPluginClient(responses: ["manifest.json": Data(manifestJSON.utf8)])
    let installer = PluginInstaller(client: client)
    let installed = try await installer.install(from: URL(string: "https://p.example/music")!)
    #expect(installed.base.absoluteString == "https://p.example/music")
  }

  @Test func rejectsManifestWithoutStreamsOrCatalogs() async {
    let empty = #"{ "id": "x", "version": "1", "name": "x", "resources": ["meta"], "types": ["track"] }"#
    let client = StubPluginClient(responses: ["manifest.json": Data(empty.utf8)])
    await #expect(throws: PluginInstallError.unusable) {
      _ = try await PluginInstaller(client: client)
        .install(from: URL(string: "https://p.example")!)
    }
  }
}
