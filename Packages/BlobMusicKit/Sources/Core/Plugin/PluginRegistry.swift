import Foundation

public struct InstalledPlugin: Hashable, Sendable, Identifiable {
  public let manifest: PluginManifest
  public let base: URL
  public var enabled: Bool

  public var id: String { manifest.id }
}

public struct PluginRegistry: Sendable {
  private var plugins: [String: InstalledPlugin] = [:]
  private var order: [String] = []

  public init() {}

  public var enabled: [InstalledPlugin] {
    order.compactMap { plugins[$0] }.filter(\.enabled)
  }

  public var all: [InstalledPlugin] { order.compactMap { plugins[$0] } }

  public func plugin(for id: String) -> InstalledPlugin? { plugins[id] }

  public mutating func install(_ manifest: PluginManifest, base: URL,
                               idPrefixes: [String]? = nil) {
    let effective = manifest.withPrefixes(idPrefixes ?? manifest.idPrefixes)
    if plugins[manifest.id] == nil { order.append(manifest.id) }
    plugins[manifest.id] = InstalledPlugin(manifest: effective, base: base, enabled: true)
  }

  public mutating func setEnabled(_ enabled: Bool, for id: String) {
    guard var plugin = plugins[id] else { return }
    plugin.enabled = enabled
    plugins[id] = plugin
  }

  public mutating func remove(_ id: String) {
    plugins[id] = nil
    order.removeAll { $0 == id }
  }

  /// Plugins a consultar para un id: los que aceptan su prefijo o los que no
  /// declaran prefijos. Solo habilitados.
  public func plugins(for identifier: String) -> [InstalledPlugin] {
    enabled.filter { $0.manifest.accepts(id: identifier) }
  }
}
