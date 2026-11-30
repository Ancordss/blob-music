import Foundation
import Testing
@testable import Core

@Suite("TorBox")
struct TorBoxTests {
  private let hash = "0123456789abcdef0123456789abcdef01234567"
  private let added = #"{"success":true,"error":null,"detail":"Found Cached Torrent.","data":{"hash":"0123456789abcdef0123456789abcdef01234567","torrent_id":7,"auth_id":"a"}}"#
  private let filesJSON = #"{"success":true,"data":[{"id":7,"hash":"0123456789abcdef0123456789abcdef01234567","files":[{"id":3,"name":"Queen - Opera/cover.jpg","short_name":"cover.jpg","mimetype":"image/jpeg"},{"id":4,"name":"Queen - Opera/01.flac","short_name":"01.flac","mimetype":"audio/flac"}]}]}"#
  private let downloadJSON = #"{"success":true,"detail":"ok","data":"https://cdn.torbox/1.flac"}"#

  private func provider(_ http: ScriptedHTTP) -> TorBoxProvider {
    TorBoxProvider(token: "TB-KEY", http: http, allowUncached: false)
  }

  @Test func resolvesCachedTorrent() async throws {
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 200, body: added),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: filesJSON),
      .init(method: "GET", pathSuffix: "/torrents/requestdl", status: 200, body: downloadJSON),
    ])

    let url = try await provider(http).resolve(
      DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    #expect(url.absoluteString == "https://cdn.torbox/1.flac")

    let create = try #require(http.log.first)
    let body = String(decoding: create.body ?? Data(), as: UTF8.self)
    #expect(body.contains("add_only_if_cached"))
    #expect(body.contains("magnet:?xt=urn:btih:\(hash)"))
    #expect(create.headers["Authorization"] == "Bearer TB-KEY")

    let download = try #require(http.log.last)
    #expect(download.url.query?.contains("torrent_id=7") == true)
    #expect(download.url.query?.contains("file_id=4") == true)
    #expect(download.url.query?.contains("token=TB-KEY") == true)
  }

  @Test func picksAudioFileWhenIndexMissing() async throws {
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 200, body: added),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: filesJSON),
      .init(method: "GET", pathSuffix: "/torrents/requestdl", status: 200, body: downloadJSON),
    ])
    _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    let download = try #require(http.log.last)
    #expect(download.url.query?.contains("file_id=4") == true)
  }

  @Test func explicitIndexIsIgnoredWhenItPointsToANonMediaFile() async throws {
    // fileIdx 0 en el torrent es cover.jpg: se ignora y se elige el audio.
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 200, body: added),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: filesJSON),
      .init(method: "GET", pathSuffix: "/torrents/requestdl", status: 200, body: downloadJSON),
    ])
    _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: 0)))
    let download = try #require(http.log.last)
    #expect(download.url.query?.contains("file_id=4") == true)
  }

  @Test func explicitIndexIsRespectedWhenItPointsToMedia() async throws {
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 200, body: added),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: filesJSON),
      .init(method: "GET", pathSuffix: "/torrents/requestdl", status: 200, body: downloadJSON),
    ])
    _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: 1)))
    let download = try #require(http.log.last)
    #expect(download.url.query?.contains("file_id=4") == true)
  }

  @Test func notCachedIsMapped() async {
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 404,
            body: #"{"success":false,"error":"DOWNLOAD_NOT_CACHED","detail":"not cached"}"#),
    ])
    await #expect(throws: DebridError.notCached) {
      _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    }
  }

  @Test func duplicateFallsBackToExistingTorrent() async throws {
    let existing = #"{"success":true,"data":[{"id":9,"hash":"0123456789abcdef0123456789abcdef01234567","files":[{"id":5,"name":"a.flac","short_name":"a.flac","mimetype":"audio/flac"}]}]}"#
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 409,
            body: #"{"success":false,"error":"DUPLICATE_ITEM","detail":"exists"}"#),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: existing),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: existing),
      .init(method: "GET", pathSuffix: "/torrents/requestdl", status: 200, body: downloadJSON),
    ])
    let url = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    #expect(url.absoluteString == "https://cdn.torbox/1.flac")
    let download = try #require(http.log.last)
    #expect(download.url.query?.contains("torrent_id=9") == true)
  }

  @Test func unauthorizedIsMapped() async {
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 401,
            body: #"{"success":false,"error":"BAD_TOKEN"}"#),
    ])
    await #expect(throws: DebridError.unauthorized) {
      _ = try await provider(http).resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    }
  }

  @Test func uncachedTorrentPollsUntilDownloaded() async throws {
    let pending = #"{"success":true,"data":{"id":7,"hash":"0123456789abcdef0123456789abcdef01234567","download_present":false,"download_state":"downloading","progress":12.5,"files":[]}}"#
    let ready = #"{"success":true,"data":{"id":7,"hash":"0123456789abcdef0123456789abcdef01234567","download_present":true,"download_state":"cached","files":[{"id":4,"name":"Queen - Opera/01.flac","short_name":"01.flac","mimetype":"audio/flac","size":1000}]}}"#
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 200,
            body: #"{"success":true,"data":{"hash":"0123456789abcdef0123456789abcdef01234567","torrent_id":7}}"#),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: pending),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: ready),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: ready),
      .init(method: "GET", pathSuffix: "/torrents/requestdl", status: 200, body: downloadJSON),
    ])
    let provider = TorBoxProvider(token: "TB-KEY", http: http, allowUncached: true,
                                  maxPolls: 4, pollDelay: .milliseconds(1))
    let url = try await provider.resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
    #expect(url.absoluteString == "https://cdn.torbox/1.flac")

    let create = try #require(http.log.first)
    let body = String(decoding: create.body ?? Data(), as: UTF8.self)
    #expect(!body.contains("add_only_if_cached"))
  }

  @Test func uncachedTimeoutExplainsProgress() async {
    let pending = #"{"success":true,"data":{"id":7,"hash":"0123456789abcdef0123456789abcdef01234567","download_present":false,"download_state":"downloading","progress":42,"files":[]}}"#
    let http = ScriptedHTTP([
      .init(method: "POST", pathSuffix: "/torrents/createtorrent", status: 200,
            body: #"{"success":true,"data":{"hash":"0123456789abcdef0123456789abcdef01234567","torrent_id":7}}"#),
      .init(method: "GET", pathSuffix: "/torrents/mylist", status: 200, body: pending),
    ])
    let provider = TorBoxProvider(token: "TB-KEY", http: http, allowUncached: true,
                                  maxPolls: 1, pollDelay: .milliseconds(1))
    await #expect(throws: DebridError.self) {
      _ = try await provider.resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: nil)))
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
