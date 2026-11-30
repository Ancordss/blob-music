import Foundation

/// Cliente falso para tests y para el modo demo sin red.
///
/// Registra la cabecera `X-Blob-Config` que habría enviado, para poder
/// verificar que cada petición viaja con la configuración del Plugin.
public final class StubPluginClient: PluginClient, @unchecked Sendable {
  private let responses: [String: Data]
  private let failingPaths: Set<String>
  private let config: PluginConfigStore?
  private let lock = NSLock()
  private var sentHeaders: [String: String] = [:]

  public init(responses: [String: Data], failingPaths: Set<String> = [],
              config: PluginConfigStore? = nil) {
    self.responses = responses
    self.failingPaths = failingPaths
    self.config = config
  }

  /// Cabecera de configuración que se habría enviado al pedir `path`.
  public func headerSent(for path: String) -> String? {
    lock.lock()
    defer { lock.unlock() }
    return sentHeaders[path]
  }

  public func manifest(from target: PluginTarget) async throws -> PluginManifest {
    try decode(PluginManifest.self, path: "manifest.json", target: target)
  }

  public func catalogs(from target: PluginTarget, type: String, id: String,
                       skip: Int) async throws -> PluginItems {
    try decode(PluginItems.self, path: "catalog/\(type)/\(id).json", target: target)
  }

  public func streams(from target: PluginTarget, type: String,
                      id: String) async throws -> StreamResponse {
    try decode(StreamResponse.self, path: "stream/\(type)/\(id).json", target: target)
  }

  public func search(from target: PluginTarget, type: String, catalogId: String,
                     query: String) async throws -> PluginItems {
    try decode(PluginItems.self, path: "catalog/\(type)/\(catalogId)/search=\(query).json",
               target: target)
  }

  private func decode<T: Decodable>(_ type: T.Type, path: String,
                                    target: PluginTarget) throws -> T {
    recordHeader(for: path, target: target)
    if failingPaths.contains(path) { throw PluginError.transport(path) }
    guard let data = responses[path] else { throw PluginError.transport(path) }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw PluginError.decoding }
  }

  private func recordHeader(for path: String, target: PluginTarget) {
    guard let config else { return }
    let value = config.headerValue(forPluginId: target.id)
    guard !value.isEmpty else { return }
    lock.lock()
    sentHeaders[path] = value
    lock.unlock()
  }
}
