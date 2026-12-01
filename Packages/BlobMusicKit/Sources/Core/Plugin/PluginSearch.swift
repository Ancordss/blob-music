import Foundation

public struct CatalogResult: Sendable {
  public let items: [PluginItems.Item]
  public let failures: [String]

  public init(items: [PluginItems.Item], failures: [String]) {
    self.items = items
    self.failures = failures
  }
}

/// Resultados de un plugin concreto, en el orden del registro.
public struct PluginGroup: Hashable, Sendable, Identifiable {
  public let pluginId: String
  public let pluginName: String
  public let items: [PluginItems.Item]

  public var id: String { pluginId }

  public init(pluginId: String, pluginName: String, items: [PluginItems.Item]) {
    self.pluginId = pluginId
    self.pluginName = pluginName
    self.items = items
  }
}

/// Búsqueda global: una lista por plugin, más los plugins que fallaron.
public struct GroupedResult: Sendable {
  public let groups: [PluginGroup]
  public let failures: [String]

  public init(groups: [PluginGroup], failures: [String]) {
    self.groups = groups
    self.failures = failures
  }

  public var items: [PluginItems.Item] { groups.flatMap(\.items) }
}

public struct PluginSearch: Sendable {
  private let client: any PluginClient
  private let registry: PluginRegistry
  private let timeout: Duration
  private let streamTimeout: Duration

  /// `timeout` cubre catálogos y búsquedas; `streamTimeout` es más largo
  /// porque un plugin puede resolver el debrid durante la petición.
  public init(client: any PluginClient, registry: PluginRegistry,
              timeout: Duration = .seconds(5),
              streamTimeout: Duration = .seconds(20)) {
    self.client = client
    self.registry = registry
    self.timeout = timeout
    self.streamTimeout = streamTimeout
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
              try await client.catalogs(from: PluginTarget(plugin: plugin), type: type,
                                        id: id, skip: skip)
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

  /// Consulta los catálogos que declaran un extra `search`, en paralelo, y
  /// agrupa por plugin para que la UI pueda decir de dónde viene cada fila.
  public func searchGrouped(type: String, query: String) async -> GroupedResult {
    let targets: [(plugin: InstalledPlugin, catalogId: String)] = registry.enabled.flatMap { plugin in
      plugin.manifest.catalogs
        .filter { $0.type == type && ($0.extra ?? []).contains { $0.name == "search" } }
        .map { (plugin, $0.id) }
    }
    let client = self.client
    let timeout = self.timeout

    var collected: [String: [PluginItems.Item]] = [:]
    var failures: [String] = []

    await withTaskGroup(of: (String, Result<[PluginItems.Item], PluginError>).self) { group in
      for target in targets {
        group.addTask {
          do {
            let items = try await withTimeout(timeout) {
              try await client.search(from: PluginTarget(plugin: target.plugin), type: type,
                                      catalogId: target.catalogId, query: query)
            }
            return (target.plugin.id, .success(items.items))
          } catch {
            return (target.plugin.id, .failure(error as? PluginError ?? .timeout))
          }
        }
      }
      for await (pluginId, result) in group {
        switch result {
        case .success(let items): collected[pluginId, default: []].append(contentsOf: items)
        case .failure: failures.append(pluginId)
        }
      }
    }

    // Un plugin puede tener varios catálogos de búsqueda: se conserva el orden
    // del registro, no el de llegada de las respuestas.
    var groups: [PluginGroup] = []
    var seen = Set<String>()
    for target in targets where !seen.contains(target.plugin.id) {
      seen.insert(target.plugin.id)
      let items = collected[target.plugin.id] ?? []
      guard !items.isEmpty else { continue }
      groups.append(PluginGroup(pluginId: target.plugin.id,
                                pluginName: target.plugin.manifest.name,
                                items: items))
    }

    return GroupedResult(groups: groups, failures: Array(Set(failures)).sorted())
  }

  /// Búsqueda en todos los tipos (pistas, álbumes, artistas): cada catálogo
  /// que declara `search`. El orden por plugin se conserva.
  public func searchAll(query: String) async -> GroupedResult {
    let present = Set(registry.enabled.flatMap { plugin in
      plugin.manifest.catalogs.compactMap { catalog -> String? in
        guard (catalog.extra ?? []).contains(where: { $0.name == "search" }) else { return nil }
        return catalog.type
      }
    })
    let order = ["track", "album", "artist"]
    let types = order.filter { present.contains($0) } + present.subtracting(order).sorted()

    var collected: [String: [PluginItems.Item]] = [:]
    var failures: [String] = []
    let search = self

    await withTaskGroup(of: GroupedResult.self) { group in
      for type in types {
        group.addTask { await search.searchGrouped(type: type, query: query) }
      }
      for await result in group {
        failures.append(contentsOf: result.failures)
        for pluginGroup in result.groups {
          collected[pluginGroup.pluginId, default: []].append(contentsOf: pluginGroup.items)
        }
      }
    }

    let groups = registry.enabled.compactMap { plugin -> PluginGroup? in
      guard let items = collected[plugin.id], !items.isEmpty else { return nil }
      // Last.fm devuelve "Radiohead", "radiohead" o con caracteres raros:
      // se comparan solo letras y números.
      var seen = Set<String>()
      let unique = items.filter {
        let key = $0.type + "|" + $0.name.lowercased().filter { $0.isLetter || $0.isNumber }
        return seen.insert(key).inserted
      }
      return PluginGroup(pluginId: plugin.id, pluginName: plugin.manifest.name, items: unique)
    }
    return GroupedResult(groups: groups, failures: Array(Set(failures)).sorted())
  }

  /// Lista plana de todos los resultados; para quien no necesita el origen.
  public func search(type: String, query: String) async -> CatalogResult {
    let grouped = await searchGrouped(type: type, query: query)
    return CatalogResult(items: grouped.items, failures: grouped.failures)
  }

  /// `onPartial` se llama cada vez que responde un plugin, con lo que hay
  /// hasta ese momento ordenado: así se puede empezar a sonar sin esperar al
  /// indexer lento.
  public func streams(type: String, id: String,
                      onPartial: (@Sendable ([StreamCandidate]) -> Void)? = nil) async -> [StreamCandidate] {
    let plugins = registry.plugins(for: id).filter { $0.manifest.servesStreams }
    let client = self.client
    let timeout = self.streamTimeout

    var collected: [(pluginId: String, entry: StreamEntry)] = []
    await withTaskGroup(of: (String, [StreamEntry]).self) { group in
      for plugin in plugins {
        group.addTask {
          let response = try? await withTimeout(timeout) {
            try await client.streams(from: PluginTarget(plugin: plugin), type: type, id: id)
          }
          return (plugin.id, response?.streams ?? [])
        }
      }
      for await (pluginId, entries) in group {
        collected.append(contentsOf: entries.map { (pluginId, $0) })
        onPartial?(StreamAggregator.rank(collected))
      }
    }
    return StreamAggregator.rank(collected)
  }
}
