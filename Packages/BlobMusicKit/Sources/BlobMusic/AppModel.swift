import Foundation
import SwiftUI
import Core
import Playback

/// Destinos del rail. El orden es el de la navegación: Inicio, Buscar,
/// Reproductor y Ajustes (este último también por `⌘,`).
enum Destination: String, CaseIterable, Identifiable, Hashable {
  case home, search, player, settings

  var id: String { rawValue }

  var title: String {
    switch self {
    case .home: "Inicio"
    case .search: "Buscar"
    case .player: "Reproductor"
    case .settings: "Ajustes"
    }
  }

  var icon: String {
    switch self {
    case .home: "house"
    case .search: "magnifyingglass"
    case .player: "play.circle"
    case .settings: "gearshape"
    }
  }
}

enum SettingsSection: String, CaseIterable, Identifiable {
  case general, plugins, about

  var id: String { rawValue }

  var title: String {
    switch self {
    case .general: "General"
    case .plugins: "Plugins"
    case .about: "Acerca de"
    }
  }
}

enum Theme: String, CaseIterable, Identifiable {
  case system, light, dark

  var id: String { rawValue }

  var title: String {
    switch self {
    case .system: "Sistema"
    case .light: "Claro"
    case .dark: "Oscuro"
    }
  }

  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

/// Una fila del dashboard: los items de un catálogo de un plugin concreto.
struct CatalogRow: Identifiable, Hashable {
  let id: String          // pluginId + catalogId
  let pluginId: String
  let title: String
  let items: [PluginItems.Item]
}

/// Pista reproducida, para "Continuar escuchando".
struct PlayedTrack: Identifiable, Hashable {
  let item: PluginItems.Item
  let pluginId: String?
  let playedAt: Date

  var id: String { "\(pluginId ?? "-")|\(item.id)|\(playedAt.timeIntervalSince1970)" }
}

@MainActor
final class AppModel: ObservableObject {
  enum PlayerMode: String, CaseIterable {
    case art = "Portada", lyrics = "Letra", queue = "Cola"
  }

  // Navegación
  @Published var nav: Destination = .home
  @Published var settingsSection: SettingsSection = .general
  @Published private(set) var searchFocusTick = 0
  private var pendingSearchFocus = false

  // Plugins
  @Published var pluginURLs: [String] = []
  @Published var plugins: [InstalledPlugin] = []
  @Published var rows: [CatalogRow] = []
  @Published var loadingPlugins = false
  @Published var pluginErrors: [String] = []
  @Published var newPluginURL = ""

  // Búsqueda global
  @Published var query = ""
  @Published var searchGroups: [PluginGroup] = []
  @Published var searchFailures: [String] = []
  @Published var searching = false

  // Selección y fuentes
  @Published var selected: PluginItems.Item?
  @Published var selectedPluginId: String?
  @Published var streams: [StreamCandidate] = []
  @Published var streamsLoading = false

  // Reproductor
  @Published var mode: PlayerMode = .art
  @Published var nowTitle = "Sin reproducción"
  @Published var subtitle = "elige una pista en Inicio"
  @Published var qualityPillLabel = "—"
  @Published var sourceLabel = "sin fuente"
  @Published var currentTint: Color = .teal
  @Published var errorMessage: String?
  @Published var recentlyPlayed: [PlayedTrack] = []
  @Published private(set) var queue: [PluginItems.Item] = []
  @Published private(set) var queueIndex: Int?

  // Preferencias
  @Published var theme: Theme {
    didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey) }
  }
  @Published var audioOutputDescription = "—"

  let player = StreamPlayer()
  let config = PluginConfigStore()

  private var registry = PluginRegistry()
  private let client: HTTPPluginClient
  private var disabledIds: Set<String> = []

  private static let pluginURLsKey = "pluginURLs"
  private static let disabledKey = "disabledPlugins"
  private static let themeKey = "ui.theme"

  var isPlaying: Bool { player.isPlaying }
  var positionMs: Int { player.positionMs }
  var durationMs: Int { player.durationMs }

  var filteredItems: [PluginItems.Item] {
    let all = rows.flatMap(\.items)
    guard !query.isEmpty else { return all }
    return all.filter {
      $0.name.localizedCaseInsensitiveContains(query)
        || ($0.artist ?? "").localizedCaseInsensitiveContains(query)
    }
  }

  var enabledPluginCount: Int { plugins.filter(\.enabled).count }

  // MARK: - ciclo de vida

  init() {
    let seed = ["http://127.0.0.1:8790", "http://127.0.0.1:8791", "http://127.0.0.1:8792"]
    let stored = UserDefaults.standard.stringArray(forKey: Self.pluginURLsKey) ?? []
    // Los plugins locales de demos anteriores se descartan; lo que el usuario
    // haya añadido fuera de localhost se conserva.
    let custom = stored.filter { !$0.contains("127.0.0.1") }
    pluginURLs = seed + custom.filter { !seed.contains($0) }
    disabledIds = Set(UserDefaults.standard.stringArray(forKey: Self.disabledKey) ?? [])
    theme = Theme(rawValue: UserDefaults.standard.string(forKey: Self.themeKey) ?? "")
      ?? .system
    client = HTTPPluginClient(config: config)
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
        if disabledIds.contains(installed.manifest.id) {
          registry.setEnabled(false, for: installed.manifest.id)
        }
      } catch {
        pluginErrors.append("\(raw): \(Self.describe(error))")
      }
    }
    self.registry = registry
    plugins = registry.all
    UserDefaults.standard.set(pluginURLs, forKey: Self.pluginURLsKey)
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
    if let base = plugins.first(where: { $0.id == id })?.base {
      let baseString = base.absoluteString
      pluginURLs.removeAll { url in
        url == baseString || url == baseString + "/" || url.hasPrefix(baseString + "/")
      }
    }
    disabledIds.remove(id)
    persistDisabled()
    config.removeAll(forPluginId: id)
    registry.remove(id)
    plugins = registry.all
    await reloadPlugins()
  }

  func setPluginEnabled(_ enabled: Bool, for id: String) async {
    if enabled {
      disabledIds.remove(id)
    } else {
      disabledIds.insert(id)
    }
    persistDisabled()
    registry.setEnabled(enabled, for: id)
    plugins = registry.all
    await loadCatalogs()
  }

  private func persistDisabled() {
    UserDefaults.standard.set(Array(disabledIds).sorted(), forKey: Self.disabledKey)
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
          let page = try await client.catalogs(from: PluginTarget(plugin: plugin),
                                               type: catalog.type, id: catalog.id, skip: 0)
          guard !page.items.isEmpty else { continue }
          collected.append(CatalogRow(
            id: "\(plugin.id)::\(catalog.id)",
            pluginId: plugin.id,
            title: "\(catalog.name ?? catalog.id) · \(plugin.manifest.name)",
            items: page.items))
        } catch {
          pluginErrors.append("\(plugin.id)/\(catalog.id): \(Self.describe(error))")
        }
      }
    }
    rows = collected
  }

  // MARK: - configuración de plugins

  func configValues(for pluginId: String) -> [String: String] {
    config.values(forPluginId: pluginId)
  }

  /// Guarda solo lo que el plugin declaró y solo valores no vacíos: dejar un
  /// campo en blanco no borra una clave ya guardada (para eso está "Borrar").
  func saveConfig(_ drafts: [String: String], for plugin: InstalledPlugin) {
    for field in plugin.manifest.config ?? [] {
      let value = drafts[field.key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !value.isEmpty else { continue }
      config.set(value, for: field.key, pluginId: plugin.id)
    }
  }

  func clearConfig(for plugin: InstalledPlugin) {
    config.removeAll(forPluginId: plugin.id)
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
    // Solo lo que el plugin ya entregó como URL directa: los torrents se
    // resuelven dentro del plugin, no aquí.
    if let best = streams.first(where: { $0.entry.url != nil }) {
      await play(best)
    }
  }

  func runSearch() async {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      searchGroups = []
      searchFailures = []
      return
    }
    searching = true
    let result = await PluginSearch(client: client, registry: registry)
      .searchGrouped(type: "track", query: trimmed)
    searchGroups = result.groups
    searchFailures = result.failures
    searching = false
  }

  func clearSearch() {
    query = ""
    searchGroups = []
    searchFailures = []
  }

  func focusSearch() {
    if nav != .home && nav != .search { nav = .home }
    searchFocusTick += 1
    pendingSearchFocus = true
  }

  func consumeSearchFocus() -> Bool {
    guard pendingSearchFocus else { return false }
    pendingSearchFocus = false
    return true
  }

  func closeStreams() {
    selected = nil
    streams = []
  }

  func play(_ candidate: StreamCandidate) async {
    errorMessage = nil

    guard let raw = candidate.entry.url, let url = URL(string: raw), url.scheme != nil else {
      errorMessage = "esa fuente es un torrent: el plugin debe resolverla con su debrid (Ajustes → Plugins)"
      return
    }

    player.load(url)
    nowTitle = selected?.name ?? candidate.label
    subtitle = [selected?.artist, candidate.pluginId].compactMap { $0 }.joined(separator: " · ")
    qualityPillLabel = candidate.label
    sourceLabel = candidate.pluginId
    currentTint = Self.tint(for: nowTitle)
    if let item = selected {
      recordPlayed(item, pluginId: candidate.pluginId)
    }
    nav = .player
    closeStreams()
  }

  func openRecent(_ played: PlayedTrack) async {
    await open(played.item, pluginId: played.pluginId)
  }

  private func recordPlayed(_ item: PluginItems.Item, pluginId: String?) {
    recentlyPlayed.removeAll { $0.item.id == item.id && $0.pluginId == pluginId }
    recentlyPlayed.insert(PlayedTrack(item: item, pluginId: pluginId, playedAt: Date()), at: 0)
    if recentlyPlayed.count > 12 { recentlyPlayed.removeLast(recentlyPlayed.count - 12) }
  }

  // MARK: - preferencias y audio

  func refreshAudioOutput() {
    guard let device = AudioDevice.defaultOutputDevice() else {
      audioOutputDescription = "sin dispositivo de salida"
      return
    }
    let rate = AudioDevice.nominalSampleRate(device).map {
      String(format: "%.1f kHz", $0 / 1000)
    } ?? "frecuencia desconocida"
    if let bits = AudioDevice.deviceStreamFormat(device) {
      let format = bits.isFloat ? "float" : "int"
      audioOutputDescription = "\(rate) · \(bits.bitDepth)-bit \(format) · \(bits.channels) canales"
    } else {
      audioOutputDescription = rate
    }
  }

  // MARK: - helper

  func togglePlay() { player.toggle() }
  func seek(to ms: Int) { player.seek(to: ms) }

  private static func tint(for text: String) -> Color {
    let hash = abs(text.unicodeScalars.reduce(0) { $0 &+ Int($1.value) })
    return Color(hue: Double(hash % 360) / 360, saturation: 0.45, brightness: 0.40)
  }

  static func describe(_ error: Error) -> String {
    if let plugin = error as? PluginError {
      switch plugin {
      case .transport(let path): return "plugin inalcanzable: \(path)"
      case .httpStatus(let code): return "plugin respondió \(code)"
      case .decoding: return "el plugin devolvió JSON inválido"
      case .timeout: return "el plugin no respondió a tiempo"
      }
    }
    if let install = error as? PluginInstallError, install == .unusable {
      return "el plugin no sirve catálogos ni fuentes"
    }
    return String(describing: error)
  }
}
