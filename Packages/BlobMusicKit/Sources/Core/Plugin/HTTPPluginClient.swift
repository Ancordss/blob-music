import Foundation

public struct HTTPPluginClient: PluginClient {
  private let session: URLSession
  private let timeout: TimeInterval

  public init(session: URLSession = .shared, timeout: TimeInterval = 5) {
    self.session = session
    self.timeout = timeout
  }

  public func manifest(from base: URL) async throws -> PluginManifest {
    try await get(PluginManifest.self, PluginRequest.manifest(base))
  }

  public func catalogs(from base: URL, type: String, id: String, skip: Int) async throws -> PluginItems {
    try await get(PluginItems.self, PluginRequest.catalog(base, type: type, id: id, skip: skip))
  }

  public func streams(from base: URL, type: String, id: String) async throws -> StreamResponse {
    try await get(StreamResponse.self, PluginRequest.stream(base, type: type, id: id))
  }

  public func search(from base: URL, type: String, catalogId: String,
                     query: String) async throws -> PluginItems {
    try await get(PluginItems.self,
                  PluginRequest.catalogSearch(base, type: type, id: catalogId, query: query))
  }

  private func get<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      throw PluginError.transport(url.absoluteString)
    }

    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
      throw PluginError.httpStatus(http.statusCode)
    }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw PluginError.decoding }
  }
}
