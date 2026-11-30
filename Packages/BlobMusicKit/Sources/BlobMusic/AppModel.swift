import Foundation
import SwiftUI
import Core

struct CatalogRow: Identifiable {
  let id: String          // pluginId + catalogId
  let title: String
  let items: [PluginItems.Item]
}

@MainActor
final class AppModel: ObservableObject {
  enum PlayerMode: String, CaseIterable {
    case art = "Portada", lyrics = "Letra", queue = "Cola"
  }

  // Navegación
  @Published var nav: Int = 1

  // Plugins
  @Published var pluginURLs: [String] = []
  @Published var plugins: [InstalledPlugin] = []
  @Published var rows: [CatalogRow] = []
  @Published var loadingPlugins = false
  @Published var pluginErrors: [String] = []

  // Selección y fuentes
  @Published var selected: PluginItems.Item?
  @Published var selectedPluginId: String?
  @Published var streams: [StreamCandidate] = []
  @Published var streamsLoading = false
  @Published var resolving = false

  // Búsqueda
  @Published var query = ""
  @Published var searchResults: [PluginItems.Item] = []
  @Published var searching = false
  @Published var newPluginURL = ""
  @Published var tokenDraft = ""

  // Reproductor
  @Published var mode: PlayerMode = .art
  @Published var nowTitle = "Sin reproducción"
  @Published var subtitle = "elige una pista en Descubrir"
  @Published var qualityPillLabel = "—"
  @Published var currentTint: Color = .teal
  @Published var errorMessage: String?
  @Published var history: [String] = []
  @Published private(set) var queue: [PluginItems.Item] = []
  @Published private(set) var queueIndex: Int?

  // Debrid
  @Published var torboxToken = ""
  @Published var debridStatus = "sin conectar"

  let player = StreamPlayer()

  private var registry = PluginRegistry()
  private let client = HTTPPluginClient()
  private var pendingSource: PluginItems.Item?

  var isPlaying: Bool { player.isPlaying }
  var positionMs: Int { player.positionMs }
  var durationMs: Int { player.durationMs }

  var nextTitle: String {
    let index = history.count
    let items = filteredItems
    return items.indices.contains(index) ? items[index].name : ""
  }
  var nextTint: Color { .gray.opacity(0.5) }
  var routeLabel: String { torboxToken.isEmpty ? "sin debrid" : "TorBox" }

  var filteredItems: [PluginItems.Item] {
    let all = rows.flatMap(\.items)
    guard !query.isEmpty else { return all }
    return all.filter {
      $0.name.localizedCaseInsensitiveContains(query)
        || ($0.artist ?? "").localizedCaseInsensitiveContains(query)
    }
  }

  // MARK: - ciclo de vida

  init() {
    let seed = ["http://127.0.0.1:8789", "http://127.0.0.1:8787", "http://127.0.0.1:8788"]
    let stored = UserDefaults.standard.stringArray(forKey: "pluginURLs") ?? []
    pluginURLs = seed + stored.filter { !seed.contains($0) }
    torboxToken = Self.loadToken()
    debridStatus = torboxToken.isEmpty ? "sin conectar" : "conectado"
  }

  func bootstrap() async {
    await reloadPlugins()
  }

  func reloadPlugins() async {
    loadingPlugins = true
    pluginErrors = []
    var registry = PluginRegistry()
    for raw in pluginURLs {
      guard let url = URL(string: raw) else { continue }
      do {
        let installed = try await PluginInstaller(client: client).install(from: url)
        registry.install(installed.manifest, base: installed.base)
      } catch {
        pluginErrors.append("\(raw): \(Self.describe(error))")
      }
    }
    self.registry = registry
    plugins = registry.all
    UserDefaults.standard.set(pluginURLs, forKey: "pluginURLs")
    await loadCatalogs()
    loadingPlugins = false
  }

  func addPlugin(_ raw: String) async {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !pluginURLs.contains(trimmed) else { return }
    pluginURLs.append(trimmed)
    await reloadPlugins()
  }

  func removePlugin(_ id: String) async {
    pluginURLs.removeAll { $0.contains(id) }
    await reloadPlugins()
  }

  /// Cada fila es un catálogo de UN plugin: agregar aquí mezclaría los
  /// catálogos de todos los plugins bajo el título de uno solo.
  private func loadCatalogs() async {
    var collected: [CatalogRow] = []
    for plugin in registry.enabled {
      for catalog in plugin.manifest.catalogs {
        let needsSearch = (catalog.extra ?? []).contains {
          $0.name == "search" && $0.isRequired == true
        }
        if needsSearch { continue }
        do {
          let page = try await client.catalogs(from: plugin.base, type: catalog.type,
                                               id: catalog.id, skip: 0)
          guard !page.items.isEmpty else { continue }
          collected.append(CatalogRow(
            id: "\(plugin.id)::\(catalog.id)",
            title: "\(catalog.name ?? catalog.id) · \(plugin.manifest.name)",
            items: page.items))
        } catch {
          pluginErrors.append("\(plugin.id)/\(catalog.id): \(Self.describe(error))")
        }
      }
    }
    rows = collected
  }

  // MARK: - fuentes

  func open(_ item: PluginItems.Item, pluginId: String? = nil) async {
    selected = item
    selectedPluginId = pluginId
    streams = []
    streamsLoading = true

    if queue.isEmpty {
      queue = filteredItems
      queueIndex = queue.firstIndex(of: item)
    } else if let index = queue.firstIndex(of: item) {
      queueIndex = index
    }

    let search = PluginSearch(client: client, registry: registry)
    streams = await search.streams(type: item.type, id: item.id)
    streamsLoading = false
  }

  func next() async {
    guard let index = queueIndex, queue.indices.contains(index + 1) else { return }
    await playQueueItem(at: index + 1)
  }

  func previous() async {
    guard let index = queueIndex, index > 0, queue.indices.contains(index - 1) else { return }
    await playQueueItem(at: index - 1)
  }

  func playQueueItem(at index: Int) async {
    guard queue.indices.contains(index) else { return }
    let item = queue[index]
    await open(item)
    if let best = streams.first { await play(best) }
  }

  func runSearch() async {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { searchResults = []; return }
    searching = true
    let result = await PluginSearch(client: client, registry: registry)
      .search(type: "track", query: trimmed)
    searchResults = result.items
    pluginErrors = result.failures.map { "búsqueda falló en \($0)" }
    searching = false
  }

  func closeStreams() {
    selected = nil
    streams = []
  }

  func play(_ candidate: StreamCandidate) async {
    errorMessage = nil
    resolving = true
    defer { resolving = false }

    guard let link = DebridLink.from(candidate.entry) else {
      errorMessage = "esa fuente no tiene URL ni hash"
      return
    }

    do {
      let url: URL
      switch link.kind {
      case .directURL(let direct):
        url = direct
      case .torrent(let hash, let fileIdx):
        guard !torboxToken.isEmpty else {
          errorMessage = "conecta TorBox para reproducir fuentes torrent"
          return
        }
        url = try await TorBoxProvider(token: torboxToken)
          .resolve(DebridLink(kind: .torrent(infoHash: hash, fileIdx: fileIdx)))
      }

      player.load(url)
      nowTitle = selected?.name ?? candidate.label
      subtitle = [selected?.artist, candidate.pluginId].compactMap { $0 }.joined(separator: " · ")
      qualityPillLabel = candidate.label
      currentTint = Self.tint(for: nowTitle)
      history.append(nowTitle)
      nav = 0
      closeStreams()
    } catch {
      errorMessage = Self.describe(error)
    }
  }

  // MARK: - helper

  func togglePlay() { player.toggle() }
  func seek(to ms: Int) { player.seek(to: ms) }

  private static func loadToken() -> String {
    let env = ProcessInfo.processInfo.environment["TORBOX_API_KEY"] ?? ""
    if !env.isEmpty { return env }
    let path = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent(".config/blob-music/torbox.token")
    return (try? String(contentsOf: path, encoding: .utf8))?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  private static func tint(for text: String) -> Color {
    let hash = abs(text.unicodeScalars.reduce(0) { $0 &+ Int($1.value) })
    return Color(hue: Double(hash % 360) / 360, saturation: 0.45, brightness: 0.40)
  }

  static func describe(_ error: Error) -> String {
    if let debrid = error as? DebridError {
      switch debrid {
      case .notCached: return "no está cacheado en TorBox; prueba otra fuente"
      case .unauthorized: return "TorBox rechazó la clave"
      case .rateLimited: return "TorBox: límite de peticiones"
      case .unsupportedLink: return "enlace no soportado"
      case .rejected(let reason): return reason
      }
    }
    if let plugin = error as? PluginError {
      switch plugin {
      case .transport(let path): return "plugin inalcanzable: \(path)"
      case .httpStatus(let code): return "plugin respondió \(code)"
      case .decoding: return "el plugin devolvió JSON inválido"
      case .timeout: return "el plugin no respondió a tiempo"
      }
    }
    return String(describing: error)
  }
}
