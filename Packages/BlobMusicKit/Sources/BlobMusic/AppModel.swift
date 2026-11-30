import Foundation
import Combine
import SwiftUI
import Core
import Playback
import Providers

@MainActor
final class AppModel: ObservableObject {
  enum NavSection: String, CaseIterable, Identifiable {
    case player, library, queue, sources

    var id: String { rawValue }

    var title: String {
      switch self {
      case .player: "Reproductor"
      case .library: "Biblioteca"
      case .queue: "Cola"
      case .sources: "Fuentes"
      }
    }

    var symbol: String {
      switch self {
      case .player: "play.circle"
      case .library: "square.grid.2x2"
      case .queue: "list.bullet"
      case .sources: "globe"
      }
    }
  }

  enum PlayerMode: String, CaseIterable, Identifiable {
    case art = "Portada"
    case lyrics = "Letra"
    case queue = "Cola"

    var id: String { rawValue }
  }

  struct SheetSource: Identifiable, Hashable {
    let id: UUID
    let providerId: String
    let providerName: String
    let badge: String
    let tierLabel: String
    let methodLabel: String
    let isBitPerfect: Bool
    let source: Source
  }

  @Published var nav: NavSection = .player
  @Published var mode: PlayerMode = .art
  @Published var sheetOpen = false
  @Published var inspected: Int?
  @Published var selectedProviderId: String?
  @Published var lyrics: [LyricLine] = []
  @Published var positionMs = 0
  @Published var durationMs = 0
  @Published var isPlaying = false
  /// Refleja el backend que de verdad está cargado: si el HAL rechaza el
  /// archivo, el controlador cae a `procesado` y el interruptor lo muestra.
  @Published private(set) var dspEnabled = false

  @Published private(set) var items: [QueueItem] = []
  @Published private(set) var libraryPath: URL?
  @Published private(set) var errorMessage: String?
  let controller: PlaybackController
  private let overrideBox = OverrideBox()
  private var observedItemId: UUID?

  init(controller: PlaybackController) { self.controller = controller }

  // MARK: - derivados

  var currentItem: QueueItem? { controller.currentItem }

  var currentTint: Color {
    guard let title = currentItem?.identity.title else { return .teal }
    return Self.tint(for: title, saturation: 0.45, brightness: 0.42)
  }

  static func tint(for title: String, saturation: Double, brightness: Double) -> Color {
    let hash = title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
    return Color(hue: Double(hash % 360) / 360, saturation: saturation, brightness: brightness)
  }

  var nowTitle: String { currentItem?.identity.title ?? "Sin reproducción" }
  var subtitle: String { currentItem?.identity.artistCredit ?? "blob-music" }
  var qualityPillLabel: String { controller.current?.source.tier.label ?? "sin fuente" }

  /// Lo que de verdad está pasando en la salida, no lo que el backend promete:
  /// `bit-perfect` solo con el veredicto del HAL; un archivo flotante en un
  /// dispositivo float32 da `hog mode` sin la etiqueta.
  var routeLabel: String {
    if controller.isBitPerfect { return "bit-perfect" }
    guard let tier = controller.current?.source.tier else { return "—" }
    guard controller.mode == .bitPerfect else { return "procesado" }
    return tier.sampleRateHz > 0
      ? "hog mode · \(Self.rateLabel(tier.sampleRateHz))"
      : "hog mode"
  }

  private static func rateLabel(_ hz: Int) -> String {
    hz % 1000 == 0 ? "\(hz / 1000)" : String(format: "%.1f", Double(hz) / 1000)
  }

  var nextTitle: String {
    let next = controller.cursorIndex + 1
    return items.indices.contains(next) ? items[next].identity.title : ""
  }

  var nextTint: Color {
    let next = controller.cursorIndex + 1
    guard items.indices.contains(next) else { return .black }
    return Self.tint(for: items[next].identity.title, saturation: 0.4, brightness: 0.35)
  }

  var inspectedTitle: String {
    guard let index = inspected, items.indices.contains(index) else { return nowTitle }
    return items[index].identity.title
  }

  var selectedProviderName: String {
    sheetSources.first { $0.providerId == selectedProviderId }?.providerName ?? "Local"
  }

  var sheetSources: [SheetSource] {
    let processed = controller.mode == .processed
    let index = inspected ?? controller.cursorIndex
    guard items.indices.contains(index) else { return [] }
    let backend: ResolutionEnvironment.NativeBackend = processed ? .processed : .bitPerfect
    let env = ResolutionEnvironment(availableProviders: ["local"], authorizedProviders: [],
                                    nativeBackend: backend, isOffline: false)
    return Resolver.resolve(identityId: items[index].identity.id, sources: items[index].sources,
                            ladder: .standard, overrides: overrideBox.value, env: env)
      .map { candidate in
        SheetSource(id: UUID(),
                    providerId: candidate.source.providerId,
                    providerName: candidate.source.providerId == "local"
                      ? "Local" : candidate.source.providerId.capitalized,
                    badge: String(candidate.source.providerId.prefix(2)).capitalized,
                    tierLabel: candidate.source.tier.label,
                    methodLabel: processed ? "AVAudioEngine · procesado" : "HAL · hog mode",
                    isBitPerfect: candidate.isBitPerfect,
                    source: candidate.source)
      }
  }

  // MARK: - acciones

  func bootstrap() async {
    let root = Self.defaultLibrary
    libraryPath = root
    do {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let files = try await Task.detached(priority: .userInitiated) {
        try LocalScanner(reader: AVFileTagReader()).scan([root])
      }.value
      let built: [QueueItem] = files.map { file in
        let parsed = EditionParser.parse(file.tags.title)
        let identity = TrackIdentity(id: UUID(), title: file.tags.title,
                                     baseTitle: parsed.baseTitle, edition: parsed.edition,
                                     artistCredit: file.tags.artist,
                                     artistKey: ArtistKey.normalize(file.tags.artist),
                                     durationMs: file.tags.durationMs, isrc: nil, mbid: nil,
                                     confidence: 0.5)
        let source = Source(providerId: "local", providerRef: file.url.path, tier: file.tier,
                            method: .localFile, health: .ok, isMeasured: file.isMeasured,
                            lastVerifiedAt: file.modifiedAt)
        return QueueItem(identity: identity, sources: [source])
      }
      items = built
      controller.replaceQueue(built, startAt: 0)
      errorMessage = built.isEmpty ? "Copia audio en ~/Music/blob-music" : nil
      inspected = built.isEmpty ? nil : 0
    } catch {
      errorMessage = "No se pudo escanear: \(error)"
    }
  }

  func play(_ index: Int) async {
    guard items.indices.contains(index) else { return }
    do {
      _ = try await controller.start(items[index])
      isPlaying = true
      errorMessage = nil
      loadLyrics()
      await refreshDuration()
      observedItemId = items[index].id
    } catch {
      errorMessage = "\(error)"
      isPlaying = false
    }
  }

  func togglePlay() async {
    if isPlaying {
      await controller.pause()
      isPlaying = false
    } else if controller.currentItem == nil {
      await play(controller.cursorIndex)
    } else {
      do {
        try await controller.resume()
        isPlaying = true
        errorMessage = nil
      } catch {
        errorMessage = "\(error)"
        isPlaying = false
      }
    }
  }

  func setDSPEnabled(_ enabled: Bool) async {
    guard enabled != dspEnabled else { return }
    do {
      try await controller.setDSPEnabled(enabled)
      errorMessage = nil
    } catch {
      errorMessage = "\(error)"
    }
    dspEnabled = controller.mode == .processed
    loadLyrics()
    await refreshDuration()
  }

  func next() async {
    _ = try? await controller.next()
    isPlaying = controller.current != nil
    loadLyrics()
    await refreshDuration()
    observedItemId = currentItem?.id
  }

  func previous() async {
    _ = try? await controller.previous()
    isPlaying = controller.current != nil
    loadLyrics()
    await refreshDuration()
    observedItemId = currentItem?.id
  }

  /// Se llama cuatro veces por segundo desde la app; también recoge los
  /// cambios de pista que dispara el controlador al terminar una canción.
  func tick() async {
    positionMs = await controller.positionMs()
    if controller.current != nil {
      let processed = controller.mode == .processed
      if processed != dspEnabled { dspEnabled = processed }
    }
    let itemId = currentItem?.id
    if itemId != observedItemId {
      observedItemId = itemId
      if itemId == nil { isPlaying = false }
      loadLyrics()
      await refreshDuration()
    } else if durationMs == 0 {
      await refreshDuration()
    }
  }

  func refreshDuration() async {
    durationMs = currentItem?.identity.durationMs ?? 0
  }

  func loadLyrics() {
    guard let path = currentItem?.sources.first(where: { $0.method == .localFile })?.providerRef,
          let url = LyricsParser.lrcURL(beside: URL(fileURLWithPath: path)),
          let raw = try? String(contentsOf: url, encoding: .utf8) else {
      lyrics = []
      return
    }
    lyrics = LyricsParser.parse(raw)
  }

  func openSheet(_ index: Int? = nil) {
    inspected = index ?? controller.cursorIndex
    selectedProviderId = sheetSources.first?.providerId
    sheetOpen = true
  }

  func pin() {
    guard let index = inspected, items.indices.contains(index),
          let source = sheetSources.first(where: { $0.providerId == selectedProviderId }) else {
      return
    }
    let override = Override(id: UUID(), identityId: items[index].identity.id,
                            preferredProviderId: source.providerId,
                            preferredSourceRef: source.source.providerRef,
                            createdAt: Date(), deletedAt: nil)
    overrideBox.value.removeAll { $0.identityId == override.identityId }
    overrideBox.value.append(override)
    controller.overrides = overrideBox.value
  }
}

final class OverrideBox {
  var value: [Override] = []
}
