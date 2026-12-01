import Foundation
import AppKit
import Combine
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
    case .home: t("Home")
    case .search: t("Search")
    case .player: t("Player")
    case .settings: t("Settings")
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
    case .plugins: t("Plugins")
    case .about: t("About")
    }
  }
}

enum Theme: String, CaseIterable, Identifiable {
  case system, light, dark

  var id: String { rawValue }

  var title: String {
    switch self {
    case .system: t("System")
    case .light: t("Light")
    case .dark: t("Dark")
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

/// Pista reproducida, para t("Continue listening").
struct PlayedTrack: Identifiable, Hashable {
  let item: PluginItems.Item
  let pluginId: String?
  let playedAt: Date

  var id: String { "\(pluginId ?? "-")|\(item.id)|\(playedAt.timeIntervalSince1970)" }
}

@MainActor
final class AppModel: ObservableObject {
  enum PlayerMode: String, CaseIterable {
    case art, lyrics, queue

    var title: String {
      switch self {
      case .art: t("Cover")
      case .lyrics: t("Lyrics")
      case .queue: t("Queue")
      }
    }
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
  /// La hoja de fuentes solo aparece si se pide (o si no hay nada reproducible).
  @Published var showStreams = false
  /// Modo enfocado: solo la música (sin rail ni barras).
  @Published var focusMode = false
  private var autoStarted = false
  private var attemptedSources = Set<String>()

  // Playlists
  @Published var playlists: [Playlist] = []
  @Published var playlistDetail: Playlist.ID?
  @Published var newPlaylistName = ""
  @Published var showNewPlaylist = false
  @Published var showAddToPlaylist = false
  private var pendingPlaylistItem: PluginItems.Item?
  private var pendingPlaylistPluginId: String?

  // Álbumes
  @Published var albumDetail: PluginItems.Item?
  @Published var albumPluginId: String?
  @Published var albumTracks: [PluginItems.Item] = []
  @Published var albumLoading = false

  // Artistas
  @Published var artistDetail: PluginItems.Item?
  @Published var artistPluginId: String?
  @Published var artistTracks: [PluginItems.Item] = []
  @Published var artistAlbums: [PluginItems.Item] = []
  @Published var artistLoading = false

  // Perfil y géneros
  @Published var profile = UserProfile()
  @Published var onboardingVisible = false
  @Published var onboardingGenres: Set<String> = []
  @Published var onboardingArtists: Set<String> = []
  @Published var suggestedArtists: [PluginItems.Item] = []
  @Published var forYou: [PluginItems.Item] = []
  @Published var genres: [String] = ["rock", "pop", "hip-hop", "electronic",
                                     "jazz", "r&b", "metal", "indie",
                                     "reggaeton", "classical"]
  @Published var activeGenre = "rock"
  @Published var genreTracks: [PluginItems.Item] = []
  @Published var genreLoading = false
  @Published var genrePluginId: String?

  func toggleOnboardingGenre(_ genre: String) {
    if onboardingGenres.contains(genre) {
      onboardingGenres.remove(genre)
    } else {
      onboardingGenres.insert(genre)
    }
  }

  func toggleOnboardingArtist(_ id: String) {
    if onboardingArtists.contains(id) { onboardingArtists.remove(id) }
    else { onboardingArtists.insert(id) }
  }

  func loadSuggestedArtists() async {
    guard suggestedArtists.isEmpty,
          let plugin = registry.enabled.first(where: { plugin in
            plugin.manifest.catalogs.contains { $0.type == "artist" && $0.id == "top" }
          }) else { return }
    let response = try? await client.catalogs(from: PluginTarget(plugin: plugin),
                                              type: "artist", id: "top", skip: 0,
                                              timeout: 20)
    suggestedArtists = response?.items ?? []
  }

  func finishOnboarding() async {
    let chosen = Array(onboardingGenres)
    let picked = suggestedArtists.filter { onboardingArtists.contains($0.id) }
    profile = UserProfile(genres: chosen.isEmpty ? ["rock"] : chosen,
                          artists: picked.map(\.id),
                          artistNames: picked.map(\.name),
                          onboardingDone: true)
    UserProfileStore.save(profile)
    genres = profile.genres + genres.filter { !profile.genres.contains($0) }
    activeGenre = profile.genres.first ?? "rock"
    withAnimation(.easeInOut(duration: 0.35)) { onboardingVisible = false }
    await loadGenre(activeGenre)
    await loadForYou()
  }

  /// t("For you"): cruza las primeras aficiones del perfil.
  func loadForYou() async {
    guard let plugin = registry.enabled.first(where: { plugin in
      plugin.manifest.catalogs.contains { $0.id == "genre" }
    }) else { return }
    let target = PluginTarget(plugin: plugin)
    var picked: [PluginItems.Item] = []
    var seen = Set<String>()

    let preferredGenres = profile.genres.isEmpty ? [activeGenre] : profile.genres
    for genre in preferredGenres.prefix(2) {
      let response = try? await client.catalog(from: target, type: "track", id: "genre",
                                               extra: "genre", value: genre, timeout: 20)
      for item in (response?.items ?? []).shuffled().prefix(7) {
        if seen.insert(item.id).inserted { picked.append(item) }
      }
    }
    for artist in profile.artists.prefix(3) {
      let response = try? await client.catalog(from: target, type: "track", id: "artisttracks",
                                               extra: "artist", value: artist, timeout: 20)
      for item in (response?.items ?? []).shuffled().prefix(4) {
        if seen.insert(item.id).inserted { picked.append(item) }
      }
    }

    forYou = Array(picked.shuffled().prefix(18))
  }

  func loadGenre(_ genre: String) async {
    activeGenre = genre
    genreLoading = true
    defer { genreLoading = false }
    guard let plugin = registry.enabled.first(where: { plugin in
      plugin.manifest.catalogs.contains { $0.id == "genre" }
    }) else { return }
    genrePluginId = plugin.id
    let response = try? await client.catalog(from: PluginTarget(plugin: plugin),
                                             type: "track", id: "genre",
                                             extra: "genre", value: genre, timeout: 20)
    genreTracks = response?.items ?? []
  }

  // Letra
  @Published var lyrics: LyricsModel?
  @Published var lyricsLoading = false
  private var lyricsToken = 0

  // Información de la pista en el reproductor
  @Published var trackAlbum: [PluginItems.Item] = []
  @Published var trackSimilar: [PluginItems.Item] = []
  private var infoToken = 0

  // Reproductor
  @Published var mode: PlayerMode = .art
  @Published var nowTitle = t("Nothing playing")
  @Published var subtitle = t("pick a track on Home")
  @Published var qualityPillLabel = "—"
  @Published var sourceLabel = t("no source")
  @Published var currentTint: Color = .teal
  /// Color de fondo derivado de la portada (se anima al cambiar de pista).
  @Published var backdropBase: Color = Color(red: 0.05, green: 0.12, blue: 0.12)
  private var paletteToken = 0
  @Published var errorMessage: String?
  @Published var recentlyPlayed: [PlayedTrack] = []
  @Published private(set) var queue: [PluginItems.Item] = []
  @Published private(set) var queueIndex: Int?

  // Preferencias
  @Published var theme: Theme {
    didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey) }
  }
  @Published var language: AppLanguage {
    didSet {
      UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
      L10n.language = language
    }
  }
  /// Primera apertura: aún no hay idioma elegido.
  @Published var showLanguagePicker = false
  @Published var audioOutputDescription = "—"

  let player = StreamPlayer()

  private var registry = PluginRegistry()
  private let client: HTTPPluginClient
  private var disabledIds: Set<String> = []

  private static let pluginURLsKey = "pluginURLs"
  private static let disabledKey = "disabledPlugins"
  private static let themeKey = "ui.theme"
  private static let languageKey = "app.language"

  /// El reproductor es un `ObservableObject` aparte: sin esto,SwiftUI no
  /// redibuja la onda ni el tiempo cuando cambia la posición.
  private var playerCancellable: AnyCancellable?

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
    let seed = ["http://127.0.0.1:8794", "http://127.0.0.1:8790", "http://127.0.0.1:8791", "http://127.0.0.1:8792", "http://127.0.0.1:8793"]
    let stored = UserDefaults.standard.stringArray(forKey: Self.pluginURLsKey) ?? []
    // Los plugins locales de demos anteriores se descartan; lo que el usuario
    // haya añadido fuera de localhost se conserva.
    let custom = stored.filter { !$0.contains("127.0.0.1") }
    pluginURLs = seed + custom.filter { !seed.contains($0) }
    disabledIds = Set(UserDefaults.standard.stringArray(forKey: Self.disabledKey) ?? [])
    theme = Theme(rawValue: UserDefaults.standard.string(forKey: Self.themeKey) ?? "")
      ?? .system
    let storedLanguage = UserDefaults.standard.string(forKey: Self.languageKey)
      .flatMap(AppLanguage.init(rawValue:))
    let resolvedLanguage = storedLanguage ?? .en
    language = resolvedLanguage
    L10n.language = resolvedLanguage
    showLanguagePicker = storedLanguage == nil
    playlists = PlaylistStore.load()
    let storedProfile = UserProfileStore.load()
    profile = storedProfile
    onboardingVisible = !storedProfile.onboardingDone
    client = HTTPPluginClient()
    player.onFailure = { [weak self] url in
      Task { @MainActor in await self?.handlePlaybackFailure(url) }
    }
    playerCancellable = player.objectWillChange.sink { [weak self] _ in
      self?.objectWillChange.send()
    }
    if !storedProfile.genres.isEmpty {
      let preferred = storedProfile.genres
      genres = preferred + genres.filter { !preferred.contains($0) }
      activeGenre = preferred.first ?? "rock"
    }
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
    if onboardingVisible { await loadSuggestedArtists() }
    if profile.onboardingDone && forYou.isEmpty { await loadForYou() }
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
            id: "\(plugin.id)::\(catalog.type)::\(catalog.id)",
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

  /// Abre la página de configuración del propio plugin. La app no guarda
  /// credenciales ni preferencias: cada plugin las administra y las persiste.
  func openConfig(for plugin: InstalledPlugin) {
    let raw = plugin.manifest.configUrl ?? "/"
    let url = URL(string: raw, relativeTo: plugin.base) ?? plugin.base
    NSWorkspace.shared.open(url)
  }

  // MARK: - álbumes

  func openAlbum(_ item: PluginItems.Item, pluginId: String?) async {
    albumDetail = item
    albumPluginId = pluginId
    albumTracks = []
    albumLoading = true
    defer { albumLoading = false }
    guard let pluginId, let plugin = registry.all.first(where: { $0.id == pluginId }) else { return }
    let response = try? await client.search(from: PluginTarget(plugin: plugin),
                                            type: "track", catalogId: "albumtracks",
                                            query: item.id)
    albumTracks = response?.items ?? []
  }

  func playAlbum() async {
    guard let first = albumTracks.first else { return }
    albumDetail = nil
    await open(first, pluginId: albumPluginId)
  }

  func openArtist(_ item: PluginItems.Item, pluginId: String?) async {
    artistDetail = item
    artistPluginId = pluginId
    artistTracks = []
    artistAlbums = []
    artistLoading = true
    defer { artistLoading = false }
    guard let pluginId, let plugin = registry.all.first(where: { $0.id == pluginId }) else { return }
    let target = PluginTarget(plugin: plugin)

    async let tracks = try? client.search(from: target, type: "track",
                                          catalogId: "artisttracks", query: item.id)
    async let albums = try? client.search(from: target, type: "album",
                                          catalogId: "artistalbums", query: item.id)
    artistTracks = (await tracks)?.items ?? []
    artistAlbums = (await albums)?.items ?? []
  }

  // MARK: - playlists

  func playlist(_ id: Playlist.ID) -> Playlist? {
    playlists.first { $0.id == id }
  }

  func createPlaylist() {
    let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    let playlist = Playlist(name: name)
    playlists.append(playlist)
    // Si venía del menú contextual, la pista entra en la playlist nueva.
    if let item = pendingPlaylistItem {
      addToPlaylist(playlist.id, item: item, pluginId: pendingPlaylistPluginId ?? "")
      pendingPlaylistItem = nil
      pendingPlaylistPluginId = nil
    }
    persistPlaylists()
    newPlaylistName = ""
    showNewPlaylist = false
  }

  /// Preparar la creación de una playlist a la que luego se añadirá `item`.
  func beginPlaylist(with item: PluginItems.Item, pluginId: String?) {
    pendingPlaylistItem = item
    pendingPlaylistPluginId = pluginId
    newPlaylistName = ""
    showNewPlaylist = true
  }

  func removeQueueItem(at index: Int) {
    guard queue.indices.contains(index) else { return }
    queue.remove(at: index)
    if let current = queueIndex {
      if index < current {
        queueIndex = current - 1
      } else if index == current {
        queueIndex = queue.isEmpty ? nil : min(current, queue.count - 1)
      }
    }
  }

  func moveQueueItem(from source: Int, to destination: Int) {
    guard queue.indices.contains(source), queue.indices.contains(destination),
          source != destination else { return }
    let item = queue.remove(at: source)
    queue.insert(item, at: destination)
    if let current = queueIndex {
      if source == current {
        queueIndex = destination
      } else if source < current && destination >= current {
        queueIndex = current - 1
      } else if source > current && destination <= current {
        queueIndex = current + 1
      }
    }
  }

  func clearQueue() {
    queue = []
    queueIndex = nil
  }

  func enqueue(_ item: PluginItems.Item) {
    if queue.isEmpty {
      queue = [item]
      queueIndex = 0
    } else if !queue.contains(where: { $0.id == item.id }) {
      queue.append(item)
    }
  }

  /// Crear y añadir en un paso desde la hoja t("Add").
  func createPlaylistAndAdd(item: PluginItems.Item, pluginId: String) {
    let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    var playlist = Playlist(name: name)
    playlist.entries = [PlaylistEntry(item: item, pluginId: pluginId)]
    playlists.append(playlist)
    persistPlaylists()
    newPlaylistName = ""
  }

  func deletePlaylist(_ id: Playlist.ID) {
    playlists.removeAll { $0.id == id }
    if playlistDetail == id { playlistDetail = nil }
    persistPlaylists()
  }

  /// Añade sin duplicados (misma pista, mismo plugin).
  func addToPlaylist(_ id: Playlist.ID, item: PluginItems.Item, pluginId: String) {
    guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
    let entry = PlaylistEntry(item: item, pluginId: pluginId)
    guard !playlists[index].entries.contains(where: { $0.id == entry.id }) else { return }
    playlists[index].entries.append(entry)
    persistPlaylists()
  }

  func removeFromPlaylist(_ id: Playlist.ID, entryId: String) {
    guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
    playlists[index].entries.removeAll { $0.id == entryId }
    persistPlaylists()
  }

  func playPlaylist(_ id: Playlist.ID) async {
    guard let playlist = playlist(id), let first = playlist.entries.first else { return }
    await open(first.item, pluginId: first.pluginId)
  }

  private func persistPlaylists() {
    PlaylistStore.save(playlists)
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
    autoStarted = false
    attemptedSources = []

    // Cada plugin que contesta se aprovecha ya: en cuanto hay algo
    // reproducible suena, sin esperar al indexer (que tarda segundos).
    let found = await search.streams(type: item.type, id: item.id) { partial in
      Task { @MainActor in
        self.streams = partial
        guard !self.autoStarted, let best = Self.bestSource(partial) else { return }
        self.autoStarted = true
        await self.play(best)
      }
    }

    streams = found
    streamsLoading = false
    if !autoStarted {
      if let best = Self.bestSource(found) {
        autoStarted = true
        await play(best)
      } else {
        showStreams = true
      }
    }
  }

  /// Colores de la portada: fondo apagado y acento vivo, animados al cambiar.
  private func applyPaletteFromCover() {
    guard let raw = selected?.poster, let url = URL(string: raw) else { return }
    if let cached = CoverPalette.cached(raw) {
      backdropBase = cached.0
      currentTint = cached.1
      return
    }
    paletteToken += 1
    let token = paletteToken
    Task {
      guard let colors = await CoverPalette.resolve(url: url) else { return }
      CoverPalette.store(raw, colors)
      guard token == paletteToken else { return }
      withAnimation(.easeInOut(duration: 0.8)) {
        backdropBase = colors.0
        currentTint = colors.1
      }
    }
  }

  /// Pide al plugin el detalle de la pista cuando el catálogo no trajo portada.
  private func enrichArt(_ item: PluginItems.Item, pluginId: String?) async {
    guard let pluginId, let plugin = registry.all.first(where: { $0.id == pluginId }) else { return }
    guard let enriched = try? await client.meta(from: PluginTarget(plugin: plugin),
                                                type: item.type, id: item.id),
          enriched.poster != nil else { return }
    if selected?.id == item.id, selected?.poster == nil {
      selected = enriched
      applyPaletteFromCover()
    }
  }

  /// La mejor fuente reproducible: primero lo que ya está en disco, luego
  /// calidad, y al final lo que no requiere esperar a un peer.
  static func bestSource(_ candidates: [StreamCandidate]) -> StreamCandidate? {
    candidates.filter { $0.entry.url != nil }.max { score($0) < score($1) }
  }

  private static func score(_ candidate: StreamCandidate) -> Int {
    var total = 0
    let title = candidate.entry.title ?? ""
    // Los titles son datos del plugin y van en inglés.
    if title.hasPrefix("downloaded") { total += 560 }
    else if title.hasPrefix("cached") { total += 500 }
    else if candidate.entry.name == "Local Library" { total += 450 }
    else if title.hasPrefix("live") { total += 300 }
    if let quality = candidate.entry.quality {
      if quality.codec == "flac" { total += 80 }
      if let depth = quality.bitDepth { total += depth >= 24 ? 60 : 40 }
      if let kbps = quality.bitrateKbps { total += min(kbps, 320) / 8 }
    }
    return total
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
      .searchAll(query: trimmed)
    searchGroups = result.groups
    searchFailures = result.failures
    searching = false
  }

  func clearSearch() {
    query = ""
    searchGroups = []
    searchFailures = []
  }

  func toggleFocus() {
    withAnimation(.easeInOut(duration: 0.28)) {
      focusMode.toggle()
      if focusMode { nav = .player }
    }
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
    showStreams = false
    selected = nil
    streams = []
  }

  func dismissStreams() {
    showStreams = false
  }

  func showSources() {
    if !streams.isEmpty { showStreams = true }
  }

  /// `keepPosition` se usa al cambiar de calidad a mitad de la pista: recarga
  /// la fuente nueva y retoma donde iba.
  func play(_ candidate: StreamCandidate, keepPosition: Bool = false) async {
    errorMessage = nil

    guard let raw = candidate.entry.url, let url = URL(string: raw), url.scheme != nil else {
      errorMessage = t("that source is not delivering audio yet: wait or choose another quality")
      showStreams = true
      return
    }

    attemptedSources.insert(raw)
    let resume = keepPosition ? player.positionMs : 0
    player.load(url)
    if resume > 0 { player.seek(to: resume) }

    nowTitle = selected?.name ?? candidate.label
    let pluginName = registry.plugin(for: candidate.pluginId)?.manifest.name ?? candidate.pluginId
    subtitle = [selected?.artist, pluginName].compactMap { $0 }.joined(separator: " · ")
    qualityPillLabel = candidate.label
    sourceLabel = registry.plugin(for: candidate.pluginId)?.manifest.name ?? candidate.pluginId
    currentTint = Self.tint(for: nowTitle)
    applyPaletteFromCover()
    if let item = selected {
      recordPlayed(item, pluginId: candidate.pluginId)
    }
    nav = .player
    showStreams = false
    loadTrackInfo()
    loadLyrics()
  }

  /// Una fuente que no arranca (peer caído, enlace caducado) no debe dejar al
  /// usuario sin música: se prueba la siguiente y se recuerda lo intentado.
  private func handlePlaybackFailure(_ url: URL) async {
    guard let next = streams.first(where: { candidate in
      guard let raw = candidate.entry.url else { return false }
      return !attemptedSources.contains(raw)
    }) else {
      errorMessage = t("no source answered: try another quality")
      return
    }
    await play(next, keepPosition: true)
  }

  /// La letra la sirve el primer plugin que publica el recurso `lyrics`.
  func loadLyrics() {
    guard let item = selected else {
      lyrics = nil
      return
    }
    let candidates = registry.enabled.filter {
      $0.manifest.resources.contains(.lyrics) && $0.manifest.accepts(id: item.id)
    }
    guard let plugin = candidates.first else {
      lyrics = nil
      lyricsLoading = false
      return
    }
    lyricsToken += 1
    let token = lyricsToken
    lyricsLoading = true
    Task {
      let payload = try? await client.lyrics(from: PluginTarget(plugin: plugin),
                                             type: item.type, id: item.id)
      guard token == lyricsToken else { return }
      lyrics = Self.buildLyrics(from: payload)
      lyricsLoading = false
    }
  }

  private static func buildLyrics(from payload: LyricsPayload?) -> LyricsModel? {
    guard let payload else { return nil }
    var lines: [LyricLine] = []
    if let synced = payload.synced { lines = parseLRC(synced) }
    if lines.isEmpty, let plain = payload.plain {
      lines = plain.split(separator: "\n", omittingEmptySubsequences: false)
        .enumerated()
        .map { LyricLine(id: $0.offset, timeMs: nil, text: String($0.element)) }
    }
    guard !lines.isEmpty else { return nil }
    return LyricsModel(plain: payload.plain, lines: lines)
  }

  private static func parseLRC(_ text: String) -> [LyricLine] {
    let pattern = #"\[(\d+):(\d+)(?:[.:](\d+))?\]"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    var lines: [LyricLine] = []
    var index = 0
    for raw in text.split(separator: "\n") {
      let string = String(raw)
      let range = NSRange(string.startIndex..., in: string)
      guard let match = regex.firstMatch(in: string, range: range),
            let minutes = Range(match.range(at: 1), in: string),
            let seconds = Range(match.range(at: 2), in: string) else { continue }
      var fraction = 0
      if match.range(at: 3).location != NSNotFound,
         let part = Range(match.range(at: 3), in: string),
         let value = Int(string[part]) {
        fraction = value < 100 ? value * 10 : value
      }
      let timeMs = (Int(string[minutes]) ?? 0) * 60_000
        + (Int(string[seconds]) ?? 0) * 1000 + fraction
      let content = string[Range(match.range(at: 0), in: string)!.upperBound...]
        .trimmingCharacters(in: .whitespaces)
      if content.isEmpty { continue }
      lines.append(LyricLine(id: index, timeMs: timeMs, text: content))
      index += 1
    }
    return lines
  }

  /// t("From album") y "Recomendado" para el reproductor; los sirve el catálogo
  /// del plugin que publicó la pista.
  private func loadTrackInfo() {
    trackAlbum = []
    trackSimilar = []
    guard let item = selected,
          let pluginId = selectedPluginId,
          let plugin = registry.all.first(where: { $0.id == pluginId }) else { return }
    infoToken += 1
    let token = infoToken
    let target = PluginTarget(plugin: plugin)
    Task {
      async let album = try? await client.catalog(from: target, type: "track",
                                                  id: "albumfortrack", extra: "track",
                                                  value: item.id, timeout: 20)
      async let similar = try? await client.catalog(from: target, type: "track",
                                                    id: "similar", extra: "track",
                                                    value: item.id, timeout: 20)
      let albumItems = (await album)?.items ?? []
      let similarItems = (await similar)?.items ?? []
      guard token == infoToken else { return }
      trackAlbum = albumItems.filter { $0.id != item.id }
      trackSimilar = similarItems
    }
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
      audioOutputDescription = t("no output device")
      return
    }
    let rate = AudioDevice.nominalSampleRate(device).map {
      String(format: "%.1f kHz", $0 / 1000)
    } ?? t("unknown sample rate")
    if let bits = AudioDevice.deviceStreamFormat(device) {
      let format = bits.isFloat ? "float" : "int"
      audioOutputDescription = L10n.f("%@ · %d-bit %@ · %d channels",
                                      rate, bits.bitDepth, format, bits.channels)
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
      case .transport(let path): return L10n.f("unreachable plugin: %@", path)
      case .httpStatus(let code): return L10n.f("plugin responded %@", String(code))
      case .decoding: return t("plugin returned invalid JSON")
      case .timeout: return t("plugin did not answer in time")
      }
    }
    if let install = error as? PluginInstallError, install == .unusable {
      return t("plugin offers no compatible resources")
    }
    return String(describing: error)
  }
}
