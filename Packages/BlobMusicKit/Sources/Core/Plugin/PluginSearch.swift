import Foundation

public struct CatalogResult: Sendable {
  public let items: [PluginItems.Item]
  public let failures: [String]

  public init(items: [PluginItems.Item], failures: [String]) {
    self.items = items
    self.failures = failures
  }
}

public struct PluginSearch: Sendable {
  private let client: any PluginClient
  private let registry: PluginRegistry
  private let timeout: Duration

  public init(client: any PluginClient, registry: PluginRegistry,
              timeout: Duration = .seconds(5)) {
    self.client = client
    self.registry = registry
    self.timeout = timeout
  }

  public func catalog(type: String, id: String, skip: Int = 0) async -> CatalogResult {
    let plugins = registry.enabled.filter { $0.manifest.servesCatalogs }
    let client = self.client
    let timeout = self.timeout

    return await withTaskGroup(of: (String, Result<PluginItems, PluginError>).self) { group in
      for plugin in plugins {
        group.addTask {
          do {
            let items = try await withTimeout(timeout) {
              try await client.catalogs(from: plugin.base, type: type, id: id, skip: skip)
            }
            return (plugin.id, .success(items))
          } catch {
            return (plugin.id, .failure(error as? PluginError ?? .timeout))
          }
        }
      }
      var items: [PluginItems.Item] = []
      var failures: [String] = []
      for await (id, result) in group {
        switch result {
        case .success(let page): items.append(contentsOf: page.items)
        case .failure: failures.append(id)
        }
      }
      return CatalogResult(items: items, failures: failures.sorted())
    }
  }

  /// Consulta los catálogos que declaran un extra `search`, en paralelo.
  public func search(type: String, query: String) async -> CatalogResult {
    let targets: [(InstalledPlugin, String)] = registry.enabled.flatMap { plugin in
      plugin.manifest.catalogs
        .filter { $0.type == type && ($0.extra ?? []).contains { $0.name == "search" } }
        .map { (plugin, $0.id) }
    }
    let client = self.client
    let timeout = self.timeout

    return await withTaskGroup(of: (String, Result<PluginItems, PluginError>).self) { group in
      for (plugin, catalogId) in targets {
        group.addTask {
          do {
            let items = try await withTimeout(timeout) {
              try await client.search(from: plugin.base, type: type,
                                      catalogId: catalogId, query: query)
            }
            return (plugin.id, .success(items))
          } catch {
            return (plugin.id, .failure(error as? PluginError ?? .timeout))
          }
        }
      }
      var items: [PluginItems.Item] = []
      var failures: [String] = []
      for await (id, result) in group {
        switch result {
        case .success(let page): items.append(contentsOf: page.items)
        case .failure: failures.append(id)
        }
      }
      return CatalogResult(items: items, failures: Array(Set(failures)).sorted())
    }
  }

  public func streams(type: String, id: String) async -> [StreamCandidate] {
    let plugins = registry.plugins(for: id).filter { $0.manifest.servesStreams }
    let client = self.client
    let timeout = self.timeout

    var collected: [(pluginId: String, entry: StreamEntry)] = []
    await withTaskGroup(of: (String, [StreamEntry]).self) { group in
      for plugin in plugins {
        group.addTask {
          let response = try? await withTimeout(timeout) {
            try await client.streams(from: plugin.base, type: type, id: id)
          }
          return (plugin.id, response?.streams ?? [])
        }
      }
      for await (pluginId, entries) in group {
        collected.append(contentsOf: entries.map { (pluginId, $0) })
      }
    }
    return StreamAggregator.rank(collected)
  }
}
