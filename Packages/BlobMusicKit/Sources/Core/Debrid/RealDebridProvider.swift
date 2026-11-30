import Foundation

/// Real-Debrid: comprueba caché, añade el magnet, espera la selección de
/// archivos y desbloquea el enlace. Las URLs devueltas expiran: el llamador
/// no debe persistirlas.
public struct RealDebridProvider: DebridProvider {
  public let id = "realdebrid"
  public let displayName = "Real-Debrid"

  private let token: String
  private let http: any DebridHTTP
  private let base = URL(string: "https://api.real-debrid.com/rest/1.0")!
  private let maxPolls: Int
  private let pollDelay: Duration

  public init(token: String,
              http: any DebridHTTP = URLSessionDebridHTTP(),
              maxPolls: Int = 6,
              pollDelay: Duration = .milliseconds(300)) {
    self.token = token
    self.http = http
    self.maxPolls = maxPolls
    self.pollDelay = pollDelay
  }

  public func resolve(_ link: DebridLink) async throws -> URL {
    switch link.kind {
    case .directURL(let url):
      return url
    case .torrent(let hash, let fileIdx):
      return try await resolveTorrent(hash: hash, fileIdx: fileIdx)
    }
  }

  // MARK: - flujo

  private func resolveTorrent(hash: String, fileIdx: Int?) async throws -> URL {
    guard try await isCached(hash) else { throw DebridError.notCached }

    let torrentId = try await addMagnet(hash)
    var info = try await info(torrentId)

    if info.status == .waitingFiles {
      try await selectFiles(torrentId)
      info = try await poll(torrentId)
    }

    guard let fileLink = info.pickLink(fileIdx: fileIdx) else {
      throw DebridError.rejected("el torrent no expone enlaces")
    }
    return try await unrestrict(fileLink)
  }

  // MARK: - endpoints

  private func isCached(_ hash: String) async throws -> Bool {
    let response = try await send(.init(method: "GET",
                                        url: base.appendingPathComponent("torrents/instantAvailability/\(hash)")))
    try ensureSuccess(response, context: "instantAvailability")

    guard let json = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any] else {
      throw DebridError.rejected("respuesta de caché ilegible")
    }
    for value in json.values {
      guard let entry = value as? [String: Any],
            let hosts = entry["rd"] as? [[String: Any]] else { continue }
      if !hosts.isEmpty { return true }
    }
    return false
  }

  private func addMagnet(_ hash: String) async throws -> String {
    let magnet = "magnet:?xt=urn:btih:\(hash)"
    let response = try await send(.init(method: "POST",
                                        url: base.appendingPathComponent("torrents/addMagnet"),
                                        body: DebridRequest.form([("magnet", magnet)])))
    try ensureSuccess(response, context: "addMagnet")
    struct Added: Decodable { let id: String }
    guard let added = try? JSONDecoder().decode(Added.self, from: response.data) else {
      throw DebridError.rejected("addMagnet sin id")
    }
    return added.id
  }

  private func selectFiles(_ torrentId: String) async throws {
    let response = try await send(.init(method: "POST",
                                        url: base.appendingPathComponent("torrents/selectFiles/\(torrentId)"),
                                        body: DebridRequest.form([("files", "all")])))
    if response.status == 404 { throw DebridError.rejected("torrent inexistente") }
    try ensureSuccess(response, context: "selectFiles")
  }

  private func info(_ torrentId: String) async throws -> TorrentInfo {
    let response = try await send(.init(method: "GET",
                                        url: base.appendingPathComponent("torrents/info/\(torrentId)")))
    try ensureSuccess(response, context: "torrents/info")
    guard let info = try? JSONDecoder().decode(TorrentInfo.self, from: response.data) else {
      throw DebridError.rejected("info ilegible")
    }
    switch info.status {
    case .dead: throw DebridError.rejected("torrent muerto")
    case .error: throw DebridError.rejected("torrent con error")
    default: return info
    }
  }

  private func poll(_ torrentId: String) async throws -> TorrentInfo {
    var last = try await info(torrentId)
    for _ in 0..<maxPolls {
      if last.status == .downloaded || last.status == .waitingFiles { return last }
      if last.status == .dead { throw DebridError.rejected("torrent muerto") }
      try await Task.sleep(for: pollDelay)
      last = try await info(torrentId)
    }
    throw DebridError.notCached
  }

  private func unrestrict(_ link: String) async throws -> URL {
    let response = try await send(.init(method: "POST",
                                        url: base.appendingPathComponent("unrestrict/link"),
                                        body: DebridRequest.form([("link", link)])))
    try ensureSuccess(response, context: "unrestrict")
    struct Unrestricted: Decodable { let download: String }
    guard let unrestricted = try? JSONDecoder().decode(Unrestricted.self, from: response.data),
          let url = URL(string: unrestricted.download) else {
      throw DebridError.rejected("unrestrict sin download")
    }
    return url
  }

  // MARK: - plomería

  private func send(_ request: DebridRequest) async throws -> DebridResponse {
    var authorized = request
    authorized = DebridRequest(method: request.method, url: request.url,
                               headers: request.headers.merging(["Authorization": "Bearer \(token)"]) { $1 },
                               body: request.body)
    do {
      return try await http.send(authorized)
    } catch {
      throw DebridError.rejected("fallo de red")
    }
  }

  private func ensureSuccess(_ response: DebridResponse, context: String) throws {
    switch response.status {
    case 200..<300: return
    case 401, 403: throw DebridError.unauthorized
    case 429: throw DebridError.rateLimited
    case 404: throw DebridError.rejected("\(context): no encontrado")
    default: throw DebridError.rejected("\(context): HTTP \(response.status)")
    }
  }
}

struct TorrentInfo: Decodable, Equatable {
  enum Status: String, Decodable {
    case magnetConversion = "magnet_conversion"
    case waitingFiles = "waiting_files_selection"
    case queued
    case downloading
    case downloaded
    case dead
    case error
  }

  let id: String
  let status: Status
  let links: [String]?

  func pickLink(fileIdx: Int?) -> String? {
    guard let links, !links.isEmpty else { return nil }
    if let fileIdx, links.indices.contains(fileIdx) { return links[fileIdx] }
    return links.first
  }
}
