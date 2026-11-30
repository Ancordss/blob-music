import Foundation

public enum PluginError: Error, Equatable, Sendable {
  case transport(String)
  case httpStatus(Int)
  case decoding
  case timeout
}

public protocol PluginClient: Sendable {
  func manifest(from base: URL) async throws -> PluginManifest
  func catalogs(from base: URL, type: String, id: String, skip: Int) async throws -> PluginItems
  func streams(from base: URL, type: String, id: String) async throws -> StreamResponse
  func search(from base: URL, type: String, catalogId: String, query: String) async throws -> PluginItems
}
