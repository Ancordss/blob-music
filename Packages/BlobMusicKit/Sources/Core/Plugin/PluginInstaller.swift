import Foundation

public enum PluginInstallError: Error, Equatable, Sendable {
  /// El manifiesto es válido pero no aporta nada que la app sepa usar.
  case unusable
}

public struct PluginInstaller: Sendable {
  private let client: any PluginClient

  public init(client: any PluginClient = HTTPPluginClient()) {
    self.client = client
  }

  public func install(from url: URL) async throws -> InstalledPlugin {
    let base = Self.baseURL(from: url)
    let manifest = try await client.manifest(from: PluginTarget(discovering: base))
    guard manifest.servesStreams || manifest.servesCatalogs
            || manifest.resources.contains(.lyrics) else {
      throw PluginInstallError.unusable
    }
    return InstalledPlugin(manifest: manifest, base: base, enabled: true)
  }

  /// Acepta tanto la URL del manifiesto como la base del plugin.
  static func baseURL(from url: URL) -> URL {
    var base = url.lastPathComponent == "manifest.json" ? url.deletingLastPathComponent() : url
    while base.absoluteString.hasSuffix("/") {
      guard let trimmed = URL(string: String(base.absoluteString.dropLast())),
            trimmed.host != nil else { break }
      base = trimmed
    }
    return base
  }
}
