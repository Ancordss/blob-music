# blob-music — Plan 3: superficies del sistema

> **For agentic workers:** REQUIRED: Use subagent-driven-development (if subagents available) or executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** la app deja de vivir solo en su ventana: es el reproductor del sistema (teclas multimedia y Centro de control), se puede buscar en Spotlight, se puede invocar desde Atajos, abre audio desde Finder y continúa en el iPhone.

**Architecture:** `Playback` publica su estado a un único `NowPlayingPublisher`, que es la fuente de verdad para `MPNowPlayingInfoCenter`, la barra de menús y el widget. Cada superficie externa es un adaptador delgado sobre `PlaybackController`; ninguna guarda estado propio.

**Tech Stack:** SwiftUI, MediaPlayer, CoreSpotlight, AppIntents, WidgetKit, AppKit (`NSApplicationDelegate`, `NSServices`).

**Prerrequisito:** Plan 2 en verde. `xcodebuild` funcionando.

## Restricciones que definen el orden

| Superficie | ¿Necesita Apple Developer Program? | Motivo |
|---|---|---|
| Teclas multimedia y Centro de control | No | `MPNowPlayingInfoCenter` no requiere entitlement |
| Barra de menús | No | `MenuBarExtra` |
| Spotlight | No | `CSSearchableIndex` |
| Atajos y Siri | No | `AppIntents` en el bundle de la app |
| Finder y Dock | No | tipos de documento y `NSServices` |
| Handoff | No | `NSUserActivity` |
| **Widget** | **Sí** | el widget lee estado compartido → App Group → provisioning con team |

Por eso el widget es lo último y se puede omitir sin romper el resto: la app debe compilar y funcionar sin él.

---

## Chunk 1: Una sola fuente de verdad

### Task 1: `NowPlayingPublisher`

**Files:**
- Create: `Packages/BlobMusicKit/Sources/Playback/NowPlayingPublisher.swift`
- Create: `Packages/BlobMusicKit/Sources/Playback/NowPlayingInfo.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/NowPlayingPublisherTests.swift`

- [ ] **Step 1: Test**

```swift
import Foundation
import Testing
import Core
@testable import Playback

@Suite("NowPlayingPublisherTests")
struct NowPlayingPublisherTests {
  private final class Sink: NowPlayingSink {
    var published: [NowPlayingInfo] = []
    func publish(_ info: NowPlayingInfo?) { if let info { published.append(info) } }
  }

  private func candidate(bitPerfect: Bool) -> Candidate {
    Candidate(source: Source(providerId: "local", providerRef: "/a.flac",
                             tier: QualityTier(codec: .flac, bitDepth: 24,
                                               sampleRateHz: 96_000, bitrateKbps: 0),
                             method: .localFile),
              capabilities: [.seek, .rateMatch],
              isBitPerfect: bitPerfect)
  }

  @Test func publishesMeasuredTierNotClaimedOne() {
    let sink = Sink()
    let publisher = NowPlayingPublisher(sink: sink)
    publisher.update(candidate: candidate(bitPerfect: false), isPlaying: true,
                     positionMs: 1000, durationMs: 354_000, title: "T", artist: "A")
    #expect(sink.published.last?.qualityLabel == "FLAC 24/96")
    #expect(sink.published.last?.routeLabel == "procesado")
  }

  @Test func routeReflectsBitPerfect() {
    let sink = Sink()
    let publisher = NowPlayingPublisher(sink: sink)
    publisher.update(candidate: candidate(bitPerfect: true), isPlaying: true,
                     positionMs: 0, durationMs: 1000, title: "T", artist: "A")
    #expect(sink.published.last?.routeLabel == "bit-perfect")
  }

  @Test func stopPublishesNil() {
    let sink = Sink()
    let publisher = NowPlayingPublisher(sink: sink)
    publisher.update(candidate: candidate(bitPerfect: true), isPlaying: false,
                     positionMs: 0, durationMs: 1000, title: "T", artist: "A")
    publisher.clear()
    #expect(sink.published.count == 1)
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "NowPlayingPublisherTests/"`
Expected: error `cannot find 'NowPlayingSink' in scope`

- [ ] **Step 3: Implementar**

`Sources/Playback/NowPlayingInfo.swift`:

```swift
import Core

public struct NowPlayingInfo: Equatable, Sendable {
  public let title: String
  public let artist: String
  public let album: String?
  public let durationMs: Int
  public let positionMs: Int
  public let isPlaying: Bool
  public let qualityLabel: String
  public let routeLabel: String

  public init(title: String, artist: String, album: String?, durationMs: Int,
              positionMs: Int, isPlaying: Bool, qualityLabel: String, routeLabel: String) {
    self.title = title
    self.artist = artist
    self.album = album
    self.durationMs = durationMs
    self.positionMs = positionMs
    self.isPlaying = isPlaying
    self.qualityLabel = qualityLabel
    self.routeLabel = routeLabel
  }
}

public protocol NowPlayingSink: AnyObject {
  func publish(_ info: NowPlayingInfo?)
}
```

`Sources/Playback/NowPlayingPublisher.swift`:

```swift
import Core

public final class NowPlayingPublisher {
  private weak var sink: (any NowPlayingSink)?

  public init(sink: any NowPlayingSink) { self.sink = sink }

  public func update(candidate: Candidate, isPlaying: Bool, positionMs: Int,
                     durationMs: Int, title: String, artist: String, album: String? = nil) {
    sink?.publish(NowPlayingInfo(
      title: title,
      artist: artist,
      album: album,
      durationMs: durationMs,
      positionMs: positionMs,
      isPlaying: isPlaying,
      qualityLabel: candidate.source.tier.label,
      routeLabel: candidate.isBitPerfect ? "bit-perfect" : "procesado"))
  }

  public func clear() { sink?.publish(nil) }
}
```

- [ ] **Step 4: Verificar**

Run: `swift test --package-path Packages/BlobMusicKit --filter "NowPlayingPublisherTests/"`
Expected: `✔ Test run with 3 tests passed`

- [ ] **Step 5: Commit**

```bash
git add Packages && git commit -m "feat(playback): single now-playing publisher"
```

### Task 2: Adaptador a MediaPlayer

**Files:**
- Create: `App/Sources/System/SystemNowPlaying.swift`

- [ ] **Step 1: Implementar**

`App/Sources/System/SystemNowPlaying.swift`:

```swift
import Foundation
import MediaPlayer
import Playback

@MainActor
final class SystemNowPlaying: NowPlayingSink {
  private let controller: PlaybackController
  private var commands: [MPRemoteCommand] = []

  init(controller: PlaybackController) {
    self.controller = controller
  }

  func install() {
    let center = MPRemoteCommandCenter.shared()
    commands = [
      center.playCommand.addTarget { [weak self] _ in
        Task { try? await self?.controller.resume() }
        return .success
      },
      center.pauseCommand.addTarget { [weak self] _ in
        Task { await self?.controller.pause() }
        return .success
      },
      center.nextTrackCommand.addTarget { [weak self] _ in
        Task { _ = try? await self?.controller.next() }
        return .success
      },
      center.previousTrackCommand.addTarget { [weak self] _ in
        Task { _ = try? await self?.controller.previous() }
        return .success
      },
      center.changePlaybackPositionCommand.addTarget { [weak self] event in
        guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
        Task { try? await self?.controller.seek(to: Int(event.positionTime * 1000)) }
        return .success
      },
    ]
    commands.forEach { $0.isEnabled = true }
  }

  func publish(_ info: NowPlayingInfo?) {
    guard let info else {
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      MPNowPlayingInfoCenter.default().playbackState = .stopped
      return
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [
      MPMediaItemPropertyTitle: info.title,
      MPMediaItemPropertyArtist: info.artist,
      MPMediaItemPropertyAlbumTitle: info.album ?? "",
      MPMediaItemPropertyPlaybackDuration: Double(info.durationMs) / 1000,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(info.positionMs) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? 1.0 : 0.0,
      MPMediaItemPropertyAlbumArtist: "\(info.qualityLabel) · \(info.routeLabel)",
    ]
    MPNowPlayingInfoCenter.default().playbackState = info.isPlaying ? .playing : .paused
  }
}
```

- [ ] **Step 2: Conectar en la app**

En `AppModel`, guardar `nowPlaying = NowPlayingPublisher(sink: systemNowPlaying)` y llamar `update(...)` en cada cambio de `current`/`isPlaying`/posición (un `Timer` de 1 s mientras suena). En `BlobMusicApp.init`, después de crear el modelo, llamar `systemNowPlaying.install()`.

- [ ] **Step 3: Verificar a mano**

Reproducir una pista y:
1. Pulsar la tecla `⏯` del teclado: debe pausar/reanudar la app, no otra app.
2. Abrir el Centro de control: título, artista y `FLAC 24/96 · bit-perfect` en el subtítulo.
3. Arrastrar la barra de progreso del Centro de control: la app hace seek.

- [ ] **Step 4: Commit**

```bash
git add App && git commit -m "feat(system): media keys and control center"
```

---

## Chunk 2: Presencia

### Task 3: Barra de menús

**Files:**
- Create: `App/Sources/System/MenuBarPlayer.swift`
- Modify: `App/Sources/BlobMusicApp.swift`

- [ ] **Step 1: Implementar**

`App/Sources/System/MenuBarPlayer.swift`:

```swift
import SwiftUI

struct MenuBarPlayer: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary)
          .frame(width: 36, height: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(model.nowTitle).font(.system(size: 12)).lineLimit(1)
          Text(model.subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      HStack(spacing: 16) {
        Button { Task { await model.previous() } } label: { Image(systemName: "backward.fill") }
        Button { Task { await model.togglePlay() } } label: {
          Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
        }
        Button { Task { await model.next() } } label: { Image(systemName: "forward.fill") }
        Spacer()
        Text(model.badgeLabel).font(.system(size: 10)).foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
    }
    .padding(12)
    .frame(width: 260)
  }
}
```

- [ ] **Step 2: Añadir el scene**

En `BlobMusicApp`:

```swift
    MenuBarExtra {
      MenuBarPlayer().environment(model)
    } label: {
      Image(systemName: model.isPlaying ? "waveform" : "waveform.slash")
    }
    .menuBarExtraStyle(.window)
```

- [ ] **Step 3: Verificar**

Expected: el icono de onda aparece en la barra; al abrirlo muestra la pista, el tier y los tres controles; `play` desde ahí mueve la ventana y el Centro de control.

- [ ] **Step 4: Commit**

```bash
git add App && git commit -m "feat(system): menu bar player"
```

### Task 4: Spotlight

**Files:**
- Create: `App/Sources/System/SearchIndexer.swift`
- Test: `Packages/BlobMusicKit/Tests/PlaybackTests/SearchAttributesTests.swift`

- [ ] **Step 1: Test del mapeo puro**

```swift
import Foundation
import Testing
import Core
@testable import Playback

@Suite("SearchAttributesTests")
struct SearchAttributesTests {
  @Test func attributesCarryQualityAndArtist() {
    let item = QueueItem(identity: TrackIdentity(id: UUID(), title: "Bohemian Rhapsody",
                                                 baseTitle: "bohemian rhapsody", edition: "",
                                                 artistCredit: "Queen", artistKey: "queen",
                                                 durationMs: 354_000, isrc: nil, mbid: nil,
                                                 confidence: 0),
                         sources: [Source(providerId: "local", providerRef: "/a.flac",
                                          tier: QualityTier(codec: .flac, bitDepth: 24,
                                                            sampleRateHz: 96_000, bitrateKbps: 0),
                                          method: .localFile)])
    let attributes = NowPlayingSearch.attributes(for: item)
    #expect(attributes.title == "Bohemian Rhapsody")
    #expect(attributes.artist == "Queen")
    #expect(attributes.durationMs == 354_000)
    #expect(attributes.qualityLabel == "FLAC 24/96")
  }
}
```

- [ ] **Step 2: Verificar fallo**

Run: `swift test --package-path Packages/BlobMusicKit --filter "SearchAttributesTests/"`
Expected: error `cannot find 'NowPlayingSearch' in scope`

- [ ] **Step 3: Implementar el mapeo y el indexador**

`Sources/Playback/NowPlayingSearch.swift`:

```swift
import Core

public struct SearchAttributes: Equatable, Sendable {
  public let title: String
  public let artist: String
  public let album: String?
  public let durationMs: Int
  public let qualityLabel: String
  public let identifier: String
}

public enum NowPlayingSearch {
  public static let domain = "com.blobmusic.tracks"

  public static func attributes(for item: QueueItem) -> SearchAttributes {
    SearchAttributes(title: item.identity.title,
                     artist: item.identity.artistCredit,
                     album: nil,
                     durationMs: item.identity.durationMs,
                     qualityLabel: item.sources.first?.tier.label ?? "—",
                     identifier: item.identity.id.uuidString)
  }
}
```

`App/Sources/System/SearchIndexer.swift`:

```swift
import Foundation
import CoreSpotlight
import Playback

@MainActor
final class SearchIndexer {
  private let index = CSSearchableIndex(name: NowPlayingSearch.domain)

  func reindex(_ items: [QueueItem]) async {
    try? await index.deleteAllSearchableItems()
    let searchable = items.map { item -> CSSearchableItem in
      let mapped = NowPlayingSearch.attributes(for: item)
      let attributes = CSSearchableItemAttributeSet(contentType: .audio)
      attributes.title = mapped.title
      attributes.artist = mapped.artist
      attributes.contentDescription = "\(mapped.qualityLabel) · blob-music"
      attributes.duration = NSNumber(value: mapped.durationMs / 1000)
      attributes.keywords = ["música", "blob-music", mapped.qualityLabel]
      return CSSearchableItem(uniqueIdentifier: mapped.identifier,
                              domainIdentifier: NowPlayingSearch.domain,
                              attributeSet: attributes)
    }
    try? await index.indexSearchableItems(searchable)
  }
}
```

- [ ] **Step 4: Conectar**

Llamar `await SearchIndexer().reindex(model.items)` al final de `bootstrap()`. Registrar en `BlobMusicApp`:

```swift
    .onContinueUserActivity(CSSearchableItemActionType) { activity in
      guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
      Task { await model.play(identityId: id) }
    }
```

`AppModel.play(identityId:)` busca la entrada y llama `controller.start`.

- [ ] **Step 5: Verificar**

Expected: `⌘Space`, escribir el título de una pista de la carpeta, y en el resultado de Spotlight aparece con la acción de blob-music; al ejecutarla, la app reproduce esa pista.

- [ ] **Step 6: Commit**

```bash
git add Packages App && git commit -m "feat(system): spotlight indexing and continuation"
```

---

## Chunk 3: Automatización

### Task 5: App Intents y atajos

**Files:**
- Create: `App/Sources/System/Intents.swift`

- [ ] **Step 1: Implementar**

`App/Sources/System/Intents.swift`:

```swift
import AppIntents
import Foundation

struct PlayTrackIntent: AppIntent {
  static var title: LocalizedStringResource = "Reproducir pista en blob-music"
  static var description = IntentDescription("Reproduce una pista de tu biblioteca con la mejor fuente disponible.")

  @Parameter(title: "Pista")
  var track: String

  @MainActor
  func perform() async throws -> some IntentResult {
    guard let model = SharedServices.model else { return .result() }
    guard let index = model.items.firstIndex(where: {
      $0.identity.title.localizedCaseInsensitiveContains(track)
    }) else {
      throw IntentError.notFound
    }
    await model.play(index)
    return .result()
  }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
  case notFound
  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .notFound: "No encontré esa pista en la biblioteca."
    }
  }
}

struct BlobMusicShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: PlayTrackIntent(),
                phrases: ["Reproduce \(\.$track) en \(.applicationName)",
                          "Pon \(\.$track) con \(.applicationName)"],
                shortTitle: "Reproducir pista",
                systemImageName: "play.fill")
  }
}
```

`App/Sources/System/SharedServices.swift`:

```swift
import Foundation

@MainActor
enum SharedServices {
  static weak var model: AppModel?
}
```

Asignar `SharedServices.model = model` en `BlobMusicApp.init`.

- [ ] **Step 2: Verificar**

Expected: abrir Atajos, crear uno nuevo, buscar "blob-music": aparece "Reproducir pista"; al ejecutarlo con `Bohemian` la app reproduce esa pista. En Siri: "Reproduce Bohemian en blob-music".

- [ ] **Step 3: Commit**

```bash
git add App && git commit -m "feat(system): app intents and shortcuts"
```

### Task 6: Finder, Dock y Handoff

**Files:**
- Modify: `App/project.yml`
- Create: `App/Sources/System/AppDelegate.swift`
- Create: `App/Sources/System/HandoffActivity.swift`

- [ ] **Step 1: Tipos de documento y servicios**

En `project.yml`, dentro de `INFO.properties`:

```yaml
        CFBundleDocumentTypes:
          - CFBundleTypeName: Audio
            CFBundleTypeRole: Viewer
            LSHandlerRank: Alternate
            LSItemContentTypes: [public.audio, public.mp3, org.xiph.flac, com.apple.m4a-audio]
        NSServices:
          - NSMenuItem:
              default: Añadir a la cola
            NSMessage: addToQueue
            NSPortName: BlobMusic
            NSSendFileTypes: [public.audio]
```

- [ ] **Step 2: Delegate con Dock menu y servicios**

`App/Sources/System/AppDelegate.swift`:

```swift
import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
  @MainActor static weak var model: AppModel?

  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    menu.addItem(withTitle: "Reproducir / pausar", action: #selector(toggle), keyEquivalent: "")
    menu.addItem(withTitle: "Siguiente", action: #selector(next), keyEquivalent: "")
    menu.items.forEach { $0.target = self }
    return menu
  }

  @objc private func toggle() { Task { await Self.model?.togglePlay() } }
  @objc private func next() { Task { await Self.model?.next() } }

  func application(_ sender: NSApplication, openFiles filenames: [String]) {
    let urls = filenames.map { URL(fileURLWithPath: $0) }
    Task { await Self.model?.importFiles(urls) }
  }

  @objc func addToQueue(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
    let urls = (pboard.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
    Task { await Self.model?.importFiles(urls) }
  }
}
```

Registrar en `BlobMusicApp`:

```swift
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
```

- [ ] **Step 3: Handoff**

`App/Sources/System/HandoffActivity.swift`:

```swift
import Foundation

@MainActor
enum HandoffActivity {
  static let type = "com.blobmusic.nowplaying"

  static func publish(identityId: String, title: String) {
    let activity = NSUserActivity(activityType: type)
    activity.title = title
    activity.isEligibleForHandoff = true
    activity.userInfo = ["identityId": identityId]
    activity.becomeCurrent()
  }
}
```

Llamarlo cuando cambia la pista. En `BlobMusicApp`, `.onContinueUserActivity(HandoffActivity.type)` con el mismo handler que Spotlight.

- [ ] **Step 4: Verificar**

1. Arrastrar un FLAC sobre el icono del Dock: se importa y aparece en la cola.
2. Clic derecho en el Dock: menú con play/pause y siguiente.
3. Clic derecho en un archivo en Finder → Servicios → "Añadir a la cola".
4. Handoff: aparece el icono en el iPhone con la pista en curso.

- [ ] **Step 5: Commit**

```bash
git add App && git commit -m "feat(system): finder document types, services, dock menu and handoff"
```

---

## Chunk 4: Widget (solo con team)

### Task 7: WidgetKit + App Group

**Files:**
- Create: `App/Widget/BlobMusicWidget.swift`
- Create: `App/Widget/NowPlayingSnapshot.swift`
- Modify: `App/project.yml`

- [ ] **Step 1: Snapshot compartido**

`App/Widget/NowPlayingSnapshot.swift`:

```swift
import Foundation

struct NowPlayingSnapshot: Codable, Equatable {
  var title: String
  var artist: String
  var qualityLabel: String
  var isPlaying: Bool
  var progress: Double

  static let empty = NowPlayingSnapshot(title: "Sin reproducción", artist: "blob-music",
                                        qualityLabel: "—", isPlaying: false, progress: 0)

  static var fileURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.blobmusic")?
      .appendingPathComponent("nowplaying.json")
  }

  static func read() -> NowPlayingSnapshot {
    guard let url = fileURL, let data = try? Data(contentsOf: url),
          let snapshot = try? JSONDecoder().decode(NowPlayingSnapshot.self, from: data)
    else { return .empty }
    return snapshot
  }

  func write() {
    guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
    try? data.write(to: url, options: .atomic)
  }
}
```

La app escribe el snapshot en cada cambio de estado; el widget solo lee. Sin App Group no hay archivo compartido.

- [ ] **Step 2: Widget**

`App/Widget/BlobMusicWidget.swift`:

```swift
import WidgetKit
import SwiftUI

struct NowPlayingEntry: TimelineEntry {
  let date: Date
  let snapshot: NowPlayingSnapshot
}

struct NowPlayingProvider: TimelineProvider {
  func placeholder(in context: Context) -> NowPlayingEntry {
    NowPlayingEntry(date: .now, snapshot: .empty)
  }
  func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
    completion(NowPlayingEntry(date: .now, snapshot: .read()))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
    completion(Timeline(entries: [NowPlayingEntry(date: .now, snapshot: .read())],
                        policy: .after(.now.addingTimeInterval(60))))
  }
}

struct BlobMusicWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "NowPlaying", provider: NowPlayingProvider()) { entry in
      VStack(alignment: .leading, spacing: 8) {
        RoundedRectangle(cornerRadius: 6).fill(.quaternary).frame(width: 44, height: 44)
        Spacer()
        Text(entry.snapshot.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        Text("\(entry.snapshot.artist) · \(entry.snapshot.qualityLabel)")
          .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
      }
      .containerBackground(.fill.tertiary, for: .widget)
    }
  }
}
```

- [ ] **Step 3: Target y entitlments**

En `project.yml`:

```yaml
  BlobMusicWidget:
    type: app-extension
    platform: macOS
    sources: [Widget]
    info:
      path: Widget/Info.plist
      properties:
        NSExtension:
          NSExtensionPointIdentifier: com.apple.widgetkit-extension
    entitlements:
      path: Widget/BlobMusicWidget.entitlements
      properties:
        com.apple.security.application-groups: [group.com.blobmusic]
    dependencies:
      - target: BlobMusic
```

Y en el target `BlobMusic`, el mismo App Group y `com.apple.security.app-sandbox: true`.

- [ ] **Step 4: Verificar**

Expected: el widget aparece en la galería, muestra la pista en curso y el tier; al pausar en la app, el widget se actualiza en ≤60 s.

Si `xcodebuild` falla con "requires a development team", el App Group no está disponible: **el widget no entra en V1** y se documenta como pendiente hasta tener Apple Developer Program. El resto de las superficies no se ve afectado.

- [ ] **Step 5: Commit**

```bash
git add App && git commit -m "feat(system): now playing widget behind app group"
```

---

## Gate

- [ ] **Step 1: Suites**

Run: `swift test --package-path Packages/BlobMusicKit`
Expected: todas las anteriores más `NowPlayingPublisherTests` (3) y `SearchAttributesTests` (1).

- [ ] **Step 2: Las cinco superficies**

1. Tecla `⏯` pausa la app.
2. Centro de control muestra título, artista y tier medido.
3. `⌘Space` encuentra una pista y la reproduce.
4. Atajos ejecuta "Reproducir pista" con un título.
5. Arrastrar un FLAC al Dock lo encola; el Dock menu controla la reproducción.
6. Handoff muestra la pista en el iPhone.

Expected: seis de seis. Si el widget no entra por falta de team, se anota en el README y no bloquea.

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "chore: system surfaces verification gate"
```
