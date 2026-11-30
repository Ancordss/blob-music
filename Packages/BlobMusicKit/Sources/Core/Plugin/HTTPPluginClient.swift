import Foundation

public struct HTTPPluginClient: PluginClient {
  private let session: URLSession
  private let timeout: TimeInterval
  private let streamTimeout: TimeInterval
  private let config: PluginConfigStore

  /// `streamTimeout` es mayor que el del resto del protocolo: cuando el plugin
  /// tiene que hablar con un debrid por su cuenta, la respuesta tarda segundos.
  public init(session: URLSession = .shared, timeout: TimeInterval = 5,
              streamTimeout: TimeInterval = 20,
              config: PluginConfigStore = PluginConfigStore()) {
    self.session = session
    self.timeout = timeout
    self.streamTimeout = streamTimeout
    self.config = config
  }

  public func manifest(from target: PluginTarget) async throws -> PluginManifest {
    try await get(PluginManifest.self, PluginRequest.manifest(target.base), target)
  }

  public func catalogs(from target: PluginTarget, type: String, id: String,
                       skip: Int) async throws -> PluginItems {
    try await get(PluginItems.self,
                  PluginRequest.catalog(target.base, type: type, id: id, skip: skip), target)
  }

  public func streams(from target: PluginTarget, type: String,
                      id: String) async throws -> StreamResponse {
    try await get(StreamResponse.self,
                  PluginRequest.stream(target.base, type: type, id: id), target,
                  timeout: streamTimeout)
  }

  public func search(from target: PluginTarget, type: String, catalogId: String,
                     query: String) async throws -> PluginItems {
    try await get(PluginItems.self,
                  PluginRequest.catalogSearch(target.base, type: type, id: catalogId,
                                              query: query), target)
  }

  /// Petición completa de una URL del protocolo, con la configuración del
  /// Plugin adjunta. Expuesta para poder inspeccionarla sin red.
  public func request(for url: URL, target: PluginTarget,
                      timeout: TimeInterval? = nil) -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: timeout ?? self.timeout)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let header = config.headerValue(forPluginId: target.id)
    if !header.isEmpty {
      request.setValue(header, forHTTPHeaderField: PluginConfigStore.headerName)
    }
    return request
  }

  private func get<T: Decodable>(_ type: T.Type, _ url: URL,
                                 _ target: PluginTarget,
                                 timeout: TimeInterval? = nil) async throws -> T {
    let request = request(for: url, target: target, timeout: timeout)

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
