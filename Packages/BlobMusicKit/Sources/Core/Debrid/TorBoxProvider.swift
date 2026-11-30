import Foundation

/// TorBox: añade el torrent solo si está cacheado, lista sus archivos y pide
/// un enlace de descarga. Si ya estaba añadido (`DUPLICATE_ITEM`) se busca en
/// la lista por hash en vez de fallar.
public struct TorBoxProvider: DebridProvider {
  public let id = "torbox"
  public let displayName = "TorBox"

  private let token: String
  private let http: any DebridHTTP
  private let base = URL(string: "https://api.torbox.app/v1/api")!

  public init(token: String, http: any DebridHTTP = URLSessionDebridHTTP()) {
    self.token = token
    self.http = http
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
    let torrentId = try await cachedTorrentId(hash: hash)
    let files = try await files(torrentId: torrentId)
    guard let file = pickFile(files, index: fileIdx) else {
      throw DebridError.rejected("el torrent no tiene archivos reproducibles")
    }
    return try await downloadURL(torrentId: torrentId, fileId: file.id)
  }

  private func cachedTorrentId(hash: String) async throws -> Int {
    let response = try await send(.init(
      method: "POST",
      url: base.appendingPathComponent("torrents/createtorrent"),
      headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"],
      body: multipart([
        ("magnet", "magnet:?xt=urn:btih:\(hash)"),
        ("add_only_if_cached", "true"),
        ("seed", "3"),
      ])))

    switch response.status {
    case 200..<300:
      guard let added: TBTorrentAdded = decode(response) else {
        throw DebridError.rejected("createtorrent sin torrent_id")
      }
      return added.torrentId
    case 409:
      // Ya existe: se busca por hash en la lista.
      let existing = try await listTorrents(bypassCache: true)
      guard let match = existing.first(where: { $0.hash.lowercased() == hash.lowercased() }) else {
        throw DebridError.rejected("torrent duplicado pero no aparece en la lista")
      }
      return match.id
    case 404:
      throw DebridError.notCached
    case 401, 403:
      throw DebridError.unauthorized
    case 429:
      throw DebridError.rateLimited
    default:
      throw DebridError.rejected(envelopeError(response) ?? "createtorrent HTTP \(response.status)")
    }
  }

  private func listTorrents(bypassCache: Bool) async throws -> [TBTorrent] {
    var query: [URLQueryItem] = []
    if bypassCache {
      query.append(URLQueryItem(name: "bypass_cache", value: "true"))
    }
    return try await torrents(query: query)
  }

  private func files(torrentId: Int) async throws -> [TBFile] {
    // Con `id` la API devuelve un objeto; sin `id`, un array.
    let torrents = try await torrents(query: [
      URLQueryItem(name: "id", value: String(torrentId)),
      URLQueryItem(name: "bypass_cache", value: "true"),
    ])
    return torrents.first?.files ?? []
  }

  private func torrents(query: [URLQueryItem]) async throws -> [TBTorrent] {
    var components = URLComponents(url: base.appendingPathComponent("torrents/mylist"),
                                   resolvingAgainstBaseURL: false)
    components?.queryItems = query.isEmpty ? nil : query
    guard let url = components?.url else { throw DebridError.rejected("mylist sin URL") }
    let response = try await send(.init(method: "GET", url: url))
    try ensureSuccess(response, context: "mylist")
    if let list: [TBTorrent] = decode(response) { return list }
    if let one: TBTorrent = decode(response) { return [one] }
    return []
  }

  private func downloadURL(torrentId: Int, fileId: Int) async throws -> URL {
    var components = URLComponents(url: base.appendingPathComponent("torrents/requestdl"),
                                   resolvingAgainstBaseURL: false)
    components?.queryItems = [
      URLQueryItem(name: "token", value: token),
      URLQueryItem(name: "torrent_id", value: String(torrentId)),
      URLQueryItem(name: "file_id", value: String(fileId)),
      // redirect=false: con true la API responde 302 y perdemos el JSON.
      URLQueryItem(name: "redirect", value: "false"),
    ]
    guard let url = components?.url else { throw DebridError.rejected("requestdl sin URL") }
    let response = try await send(.init(method: "GET", url: url))
    try ensureSuccess(response, context: "requestdl")
    guard let link: String = decode(response), let final = URL(string: link) else {
      throw DebridError.rejected("requestdl sin enlace")
    }
    return final
  }

  // MARK: - plomería

  private var boundary: String { "blobmusic-boundary" }

  private func multipart(_ fields: [(String, String)]) -> Data {
    var data = Data()
    for (name, value) in fields {
      data.append("--\(boundary)\r\n".data(using: .utf8)!)
      data.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
      data.append("\(value)\r\n".data(using: .utf8)!)
    }
    data.append("--\(boundary)--\r\n".data(using: .utf8)!)
    return data
  }

  private func send(_ request: DebridRequest) async throws -> DebridResponse {
    let authorized = DebridRequest(
      method: request.method, url: request.url,
      headers: request.headers.merging(["Authorization": "Bearer \(token)"]) { $1 },
      body: request.body)
    do {
      return try await http.send(authorized)
    } catch {
      throw DebridError.rejected("fallo de red")
    }
  }

  private func decode<T: Decodable>(_ response: DebridResponse) -> T? {
    (try? JSONDecoder().decode(TBEnvelope<T>.self, from: response.data))?.data
  }

  private func envelopeError(_ response: DebridResponse) -> String? {
    (try? JSONDecoder().decode(TBDetail.self, from: response.data))?.detail
  }

  private func ensureSuccess(_ response: DebridResponse, context: String) throws {
    switch response.status {
    case 200..<300: return
    case 401, 403: throw DebridError.unauthorized
    case 429: throw DebridError.rateLimited
    case 404: throw DebridError.notCached
    default: throw DebridError.rejected("\(context): HTTP \(response.status)")
    }
  }

  /// Elige el archivo por índice; si no, audio; si no, vídeo; si no, el más
  /// grande (evita quedarse con el poster o los subtítulos).
  private func pickFile(_ files: [TBFile], index: Int?) -> TBFile? {
    let audioExtensions = ["flac", "alac", "m4a", "mp3", "wav", "aiff", "opus", "ogg"]
    func isAudio(_ file: TBFile) -> Bool {
      let ext = (file.shortName ?? file.name).split(separator: ".").last.map(String.init)?.lowercased()
      return (ext.map { audioExtensions.contains($0) } ?? false)
        || (file.mimetype ?? "").hasPrefix("audio/")
    }
    func isVideo(_ file: TBFile) -> Bool {
      (file.mimetype ?? "").hasPrefix("video/")
        || ["mp4", "mkv", "webm", "mov", "m4v"].contains(
          (file.shortName ?? file.name).split(separator: ".").last.map { $0.lowercased() } ?? "")
    }

    // El índice del plugin refiere a una posición del torrent, que puede caer
    // en un poster o un subtítulo: solo se respeta si ese archivo es media.
    if let index, files.indices.contains(index) {
      let candidate = files[index]
      if isAudio(candidate) || isVideo(candidate) { return candidate }
    }
    if let audio = files.first(where: isAudio) { return audio }
    if let video = files.first(where: isVideo) { return video }
    return files.max(by: { ($0.size ?? 0) < ($1.size ?? 0) })
  }
}

struct TBTorrentAdded: Decodable {
  let hash: String?
  let torrentId: Int

  enum CodingKeys: String, CodingKey {
    case hash
    case torrentId = "torrent_id"
  }
}

struct TBTorrent: Decodable {
  let id: Int
  let hash: String
  let files: [TBFile]?
}

struct TBFile: Decodable {
  let id: Int
  let name: String
  let shortName: String?
  let mimetype: String?
  let size: Int64?

  enum CodingKeys: String, CodingKey {
    case id, name, mimetype, size
    case shortName = "short_name"
  }
}

private struct TBEnvelope<T: Decodable>: Decodable {
  let success: Bool?
  let error: String?
  let detail: String?
  let data: T?
}

private struct TBDetail: Decodable {
  let detail: String?
}
