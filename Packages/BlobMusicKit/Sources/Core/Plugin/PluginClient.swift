import Foundation

public enum PluginError: Error, Equatable, Sendable {
  case transport(String)
  case httpStatus(Int)
  case decoding
  case timeout
}

/// A quién se le habla en una petición: la base HTTP y el `id` del Manifest.
///
/// El `id` identifica al Plugin dentro del registro; las credenciales viven en
/// el propio Plugin, así que la app solo necesita su URL base.
public struct PluginTarget: Hashable, Sendable {
  public let id: String
  public let base: URL

  public init(id: String, base: URL) {
    self.id = id
    self.base = base
  }

  public init(discovering base: URL) {
    self.init(id: "", base: base)
  }

  public init(plugin: InstalledPlugin) {
    self.init(id: plugin.id, base: plugin.base)
  }
}

public protocol PluginClient: Sendable {
  func manifest(from target: PluginTarget) async throws -> PluginManifest
  func catalogs(from target: PluginTarget, type: String, id: String, skip: Int) async throws -> PluginItems
  func streams(from target: PluginTarget, type: String, id: String) async throws -> StreamResponse
  func search(from target: PluginTarget, type: String, catalogId: String, query: String) async throws -> PluginItems
  func meta(from target: PluginTarget, type: String, id: String) async throws -> PluginItems.Item?
  func lyrics(from target: PluginTarget, type: String, id: String) async throws -> LyricsPayload?
}

/// Letra tal como la publica un plugin con recurso `lyrics`.
public struct LyricsPayload: Decodable, Sendable {
  public let plain: String?
  public let synced: String?
  public let source: String?
}
