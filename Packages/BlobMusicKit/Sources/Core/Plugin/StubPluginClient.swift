import Foundation

/// Cliente falso para tests y para el modo demo sin red.
public struct StubPluginClient: PluginClient {
  private let responses: [String: Data]
  private let failingPaths: Set<String>

  public init(responses: [String: Data], failingPaths: Set<String> = []) {
    self.responses = responses
    self.failingPaths = failingPaths
  }

  public func manifest(from base: URL) async throws -> PluginManifest {
    try decode(PluginManifest.self, path: "manifest.json")
  }

  public func catalogs(from base: URL, type: String, id: String, skip: Int) async throws -> PluginItems {
    try decode(PluginItems.self, path: "catalog/\(type)/\(id).json")
  }

  public func streams(from base: URL, type: String, id: String) async throws -> StreamResponse {
    try decode(StreamResponse.self, path: "stream/\(type)/\(id).json")
  }

  public func search(from base: URL, type: String, catalogId: String,
                     query: String) async throws -> PluginItems {
    try decode(PluginItems.self, path: "catalog/\(type)/\(catalogId)/search=\(query).json")
  }

  private func decode<T: Decodable>(_ type: T.Type, path: String) throws -> T {
    if failingPaths.contains(path) { throw PluginError.transport(path) }
    guard let data = responses[path] else { throw PluginError.transport(path) }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw PluginError.decoding }
  }
}
