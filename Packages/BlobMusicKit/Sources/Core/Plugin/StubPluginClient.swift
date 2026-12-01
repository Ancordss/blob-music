import Foundation

/// Cliente falso para tests y para el modo demo sin red.
public final class StubPluginClient: PluginClient, @unchecked Sendable {
  private let responses: [String: Data]
  private let failingPaths: Set<String>

  public init(responses: [String: Data], failingPaths: Set<String> = []) {
    self.responses = responses
    self.failingPaths = failingPaths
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

  public func lyrics(from target: PluginTarget, type: String, id: String) async throws -> LyricsPayload? {
    nil
  }

  public func meta(from target: PluginTarget, type: String, id: String) async throws -> PluginItems.Item? {
    nil
  }

  public func search(from target: PluginTarget, type: String, catalogId: String,
                     query: String) async throws -> PluginItems {
    try decode(PluginItems.self, path: "catalog/\(type)/\(catalogId)/search=\(query).json",
               target: target)
  }

  private func decode<T: Decodable>(_ type: T.Type, path: String,
                                    target: PluginTarget) throws -> T {
    if failingPaths.contains(path) { throw PluginError.transport(path) }
    guard let data = responses[path] else { throw PluginError.transport(path) }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw PluginError.decoding }
  }
}
