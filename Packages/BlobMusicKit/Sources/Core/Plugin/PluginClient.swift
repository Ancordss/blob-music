import Foundation

public enum PluginError: Error, Equatable, Sendable {
  case transport(String)
  case httpStatus(Int)
  case decoding
  case timeout
}

/// A quién se le habla en una petición: la base HTTP y el `id` del Manifest.
///
/// El `id` hace falta porque cada Plugin puede tener su propia configuración
/// (`X-Blob-Config`) y el cliente solo recibe URLs. Al instalar, el id todavía
/// no se conoce, así que la petición del Manifest viaja con `init(discovering:)`
/// y sin configuración que adjuntar.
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
}
