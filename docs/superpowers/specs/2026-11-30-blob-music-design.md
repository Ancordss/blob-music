# blob-music — Diseño V1

**Fecha:** 2026-11-30
**Estado:** aprobado para planificación
**Alcance:** macOS 14+ (Apple Silicon e Intel), un solo usuario, biblioteca personal.

---

## 1. Problema

Escuchar música hoy obliga a saltar entre Spotify, Apple Music y YouTube Music, y la calidad real de cada pista depende de un servicio que no controlas. El material de alta calidad (FLAC 24-bit, releases completas) vive fuera de esos catálogos, en archivos propios o en torrents que Real-Debrid puede desbloquear.

**Objetivo:** una sola app, una sola cola, una sola biblioteca, y por cada pista la mejor fuente disponible — con la calidad *medida* visible y la capacidad de forzar otra fuente cuando el usuario quiera.

**No-objetivo:** sustituir a Spotify como red social, descubrir música nueva, o convertir la app en un cliente de torrents.

### 1.1 Premisa corregida

La idea original era "elegir provider y calidad por canción y escucharla aquí". Es viable para todo el audio sin DRM (archivos propios, URLs de Real-Debrid, streams extraídos) y **no es viable** para Spotify ni para Apple Music fuera de sus SDK. Los hechos:

| Provider | Metadata | Audio en la app | Audio crudo |
|---|---|---|---|
| Apple Music | MusicKit (catálogo + biblioteca, con ISRC) | Sí — `ApplicationMusicPlayer`, in-process | No |
| Spotify | Web API (sin ISRC) | Solo Web Playback SDK (webview, EME, Premium) | No |
| YouTube Music | Sin API oficial (`ytmusicapi` = scraping) | Extracción con `yt-dlp`, viola ToS | Sí |
| Real-Debrid | No tiene catálogo | Sí, URL HTTPS directa | Sí |
| Archivos locales | Índice propio | Sí | Sí |

Por eso V1 construye el núcleo con los dos transports que dan control real (motor propio y MusicKit nativo) y deja los demás providers como plugins con la misma interfaz.

---

## 2. Alcance

### 2.1 Dentro de V1

- Motor de audio propio con dos backends: bit-perfect (HAL directo) y procesado (AVAudioEngine), con hog mode, rate matching y gapless.
- `MusicKitTransport` con `ApplicationMusicPlayer` (lossless según suscripción y ajuste del sistema).
- Biblioteca local: escaneo de carpetas, lectura de tags, deduplicación.
- `Library Sync` de Apple Music (liked, álbumes, playlists) vía MusicKit.
- Identidad de pistas con MusicBrainz como eje y corpus de pruebas de ediciones.
- Resolver puro con Quality Ladder y Overrides.
- Real-Debrid: magnet → URL → reproducción en vivo con cache tee a disco.
- Host de plugins: manifiestos declarativos + scripts out-of-process con permisos.
- UI editorial (Biblioteca + página de álbum) con inspector de fuentes.
- `State Sync` entre Macs vía CloudKit privado.

### 2.2 Fuera de V1

- Cliente iPhone/iPad (el target iOS existe en el proyecto, pero no se construye UI hasta V1.1).
- Reproducción de Spotify dentro de la app (V1.1, vía plugin de transport + webview EME).
- YouTube Music (V2, plugin de adquisición; decisión legal aparte).
- Descarga automática de discografías, auto-grab estilo Sonarr, radio, letras, Last.fm.
- DSD, ecualización paramétrica avanzada, convolución.
- Cualquier forma de elusión de DRM.

---

## 3. Arquitectura

```mermaid
flowchart TB
  subgraph App["blob-music.app (SwiftUI)"]
    UI[Library / Album / Now Playing / Inspector / Plugins]
    PC[PlaybackController]
  end
  subgraph Core["Core (puro, sin I/O)"]
    ID[IdentityResolver]
    RS[Resolver]
    QL[QualityLadder]
    EP[EditionParser]
  end
  subgraph Play["Playback"]
    TP[Transport protocol]
    HAL[HALOutput · bit-perfect]
    ENG[EngineOutput · DSP]
    MK[MusicKitTransport]
    TEE[CacheTeeServer]
    DEC[StreamDecoder]
  end
  subgraph Data["Data"]
    SD[(SwiftData)]
    CK[(CloudKit private)]
    FS[LocalScanner]
  end
  subgraph Prov["Providers"]
    AM[AppleMusicProvider]
    MB[MusicBrainzProvider]
    RD[RealDebridProvider]
    PH[PluginHost]
  end
  UI --> PC
  PC --> RS
  RS --> Core
  PC --> TP
  TP --> HAL
  TP --> ENG
  TP --> MK
  TP --> TEE
  TEE --> DEC
  RS --> SD
  Prov --> SD
  FS --> SD
  SD <--> CK
  PH --> RD
```

### 3.1 Paquetes (SPM local)

| Paquete | Responsabilidad | Depende de |
|---|---|---|
| `Core` | modelos de dominio, `EditionParser`, `IdentityResolver`, `QualityLadder`, `Resolver`. Cero Foundation-IO, cero red | nada |
| `Playback` | `Transport`, `HALOutput`, `EngineOutput`, `MusicKitTransport`, `CacheTeeServer`, `StreamDecoder` | Core, MusicKit |
| `Providers` | `AppleMusicProvider`, `MusicBrainzProvider`, `RealDebridProvider`, `LocalScanner` | Core |
| `Plugins` | manifiestos declarativos, `ScriptHost` (JSON-RPC), permisos | Core |
| `Sync` | mapeo a CloudKit, outbox, resolución de conflictos | Core |
| `App` | SwiftUI | todos |

Regla de dependencia: `Core` no importa nada del proyecto. `Playback` no conoce SwiftData. `App` no habla HTTP ni toca CoreAudio directamente.

### 3.2 Invariantes

1. `Resolver` es una función pura: mismos inputs, mismos outputs, sin reloj, sin red, sin disco.
2. Ningún `Transport` recibe audio por IPC. El audio se produce en proceso.
3. La UI nunca enumera capacidades: las lee de `TransportCapabilities`.
4. Ningún valor de calidad mostrado proviene de la metadata del provider si se puede medir (archivos locales, RD) — en ese caso se mide con `AudioFile`.
5. Los Overrides del usuario nunca se sobrescriben automáticamente.

---

## 4. Modelo de dominio

SwiftData con CloudKit impone: sin `@Attribute(.unique)`, todo opcional o con default, sin relaciones obligatorias.

```swift
@Model final class TrackIdentity {
  var id: UUID
  var title: String          // título mostrado, tal como llegó
  var baseTitle: String      // sin sufijos de edición
  var edition: String        // "remastered-2011", "live", "deluxe", ""
  var artistCredit: String
  var artistKey: String      // artista normalizado para matching
  var durationMs: Int
  var isrc: String?
  var mbid: String?          // recording MBID
  var releaseGroupMbid: String?
  var confidence: Double     // 0...1 del último match automático
  var createdAt: Date
  var modifiedAt: Date
}

@Model final class SourceRecord {
  var id: UUID
  var identity: TrackIdentity?
  var providerId: String
  var providerRef: String        // track id, path, magnet+file index
  var codec: String              // "flac", "alac", "aac", "mp3"
  var bitDepth: Int
  var sampleRateHz: Int
  var bitrateKbps: Int
  var lossless: Bool
  var isMeasured: Bool           // true si vino de AudioFile, no de metadata
  var methodRaw: String          // localFile | directURL | bridgedSession
  var health: String             // ok | stale | missing
  var lastVerifiedAt: Date?
  var modifiedAt: Date
}

@Model final class Provider {
  var id: String                 // "local", "apple", "rd", "plugin:deezer"
  var kind: String               // builtin | declarative | script
  var displayName: String
  var enabled: Bool
  var capabilitiesCSV: String    // catalog.search,library.sync,source.resolve,auth
}

@Model final class Override {
  var id: UUID
  var targetKind: String         // identity | source
  var targetRef: String          // identity UUID o "providerId:providerRef"
  var preferredProviderId: String
  var preferredSourceRef: String?
  var origin: String             // user | auto
  var createdAt: Date
  var deletedAt: Date?           // tombstone para State Sync
}

@Model final class LibraryItem {
  var id: UUID
  var providerId: String
  var kind: String               // track | album | playlist
  var providerRef: String
  var title: String
  var artistCredit: String?
  var identityId: UUID?
  var addedAt: Date
}

@Model final class QueueEntry {
  var id: UUID
  var orderKey: String           // fractional index
  var identityId: UUID
  var chosenSourceRef: String?
  var state: String              // pending | playing | played | failed
  var modifiedAt: Date
}

@Model final class Download {
  var id: UUID
  var identityId: UUID?
  var path: String
  var origin: String             // local | rd
  var codec: String
  var bitDepth: Int
  var sampleRateHz: Int
  var bytes: Int64
  var completedAt: Date?
}

@Model final class PluginGrant {
  var pluginId: String
  var allowedHostsCSV: String
  var fsScope: String            // "plugins/<id>"
  var credentialProviderIdsCSV: String
  var grantedAt: Date
}
```

`QualityTier` es un `struct` (no persiste): `(codec, bitDepth, sampleRateHz, bitrateKbps, lossless)` con `rank` derivado. `QualityLadder` persiste como el orden de `QualityTier` en `UserDefaults` la primera vez y en SwiftData después.

---

## 5. Identidad

### 5.1 `EditionParser`

Entrada: título crudo. Salida: `(baseTitle, edition)`.

Reglas, en orden, sobre el título normalizado (Unicode NFKD, minúsculas, colapso de espacios):

| Patrón | edition | Nota |
|---|---|---|
| `(remaster(ed)?( \d{4})?)`, `- \d{4} remaster` | `remastered-<año o any>` | distinta identidad |
| `(live ...)`, `- live at ...` | `live` | distinta identidad |
| `(acoustic|unplugged|demo|instrumental|a cappella)` | `alt-version` | distinta identidad |
| `(feat. X)` en el título | se mueve a `artistCredit` | misma identidad |
| `(official (music )?video)`, `(lyric video)`, `(audio)` | se descarta | misma identidad |
| `(deluxe|bonus track|explicit)` | se descarta | se conserva `edition = ""` |

Dos `TrackIdentity` distintas si `baseTitle` o `edition` o `artistKey` difieren, o si `|Δduration| > 5000 ms`.

### 5.2 Algoritmo

```
identity(for candidate, using mb) ->
  1. si candidate.isrc != nil:
        r = mb.recordingByISRC(isrc); si existe -> link(mbid, confidence 1.0)
  2. t = mb.searchRecording(baseTitle, artistKey, durationMs ±3000)
        un solo hit con Δduration ≤ 2000 -> link(mbid, 0.9)
        varios hits -> mejor Δduration, confidence 0.6, requiere confirmación
  3. fuzzy local: misma baseTitle+edition normalizada, artista compatible,
        Δduration ≤ 2000 -> link(0.5)
  4. ninguno -> nueva TrackIdentity, confidence 0
```

`confidence < 0.6` nunca fusiona automáticamente: crea una identidad nueva y registra un candidato de mapeo. El usuario lo confirma desde el inspector ("¿misma pista?") y eso crea un `Override` con `origin = user`.

MusicBrainz: rate limit 1 req/s, `User-Agent: blob-music/0.1 (contacto)`, cache local de respuestas por 30 días.

---

## 6. Resolución

```swift
struct ResolutionEnvironment {
  let availableProviders: Set<String>
  let authorizedProviders: Set<String>   // MusicKit autorizado, RD con token válido
  let localFiles: [String: URL]          // "providerId:providerRef" -> URL
  let nowOffline: Bool
}

enum CandidateMethod { case localFile, directURL, bridgedSession }

struct Candidate {
  let sourceRef: String
  let providerId: String
  let tier: QualityTier
  let method: CandidateMethod
  let capabilities: TransportCapabilities
  let score: Double
}

func resolve(identity: TrackIdentity,
             sources: [SourceRecord],
             ladder: QualityLadder,
             overrides: [Override],
             env: ResolutionEnvironment) -> [Candidate]
```

Orden:

1. `Override` de la identidad o de la fuente con `origin == user` → primero, si su transport está disponible.
2. `ladder.rank(tier)` descendente.
3. `health == ok` antes que `stale`.
4. `lastVerifiedAt` más reciente.
5. `providerId` alfabético (determinismo en tests).

Fuera del resultado: `health == missing`, `!env.availableProviders.contains(provider)`, `nowOffline && method == .directURL`, `bridgedSession` sin autorización.

---

## 7. Transports

```swift
struct TransportCapabilities: OptionSet, Codable {
  let rawValue: Int
  static let seek, gapless, rateMatch, appVolume, equalizer,
             crossfade, qualityControl, hostQueue
}

protocol Transport: AnyObject {
  var capabilities: TransportCapabilities { get }
  var isBitPerfect: Bool { get }
  func load(_ candidate: Candidate, startAt ms: Int) async throws
  func play() async throws
  func pause() async
  func seek(to ms: Int) async throws          // throw si !capabilities.seek
  func setVolume(_ v: Float) async throws     // throw si !capabilities.appVolume
  func stop() async
  var events: AsyncStream<TransportEvent> { get }
}
```

**Contrato:** toda operación no declarada en `capabilities` **lanza** `TransportError.unsupported`. Nunca no-op.

### 7.1 `HALOutput` (bit-perfect)

- `AudioUnit` con `kAudioUnitSubType_HALOutput`, formato del archivo abierto sin conversión.
- Hog mode: `kAudioDevicePropertyHogMode` con `pid_t(os.getpid())`.
- Rate matching: `kAudioDevicePropertyNominalSampleRate` = rate del archivo, antes de instanciar el AU.
- Reformateo: se configura el `AudioStreamBasicDescription` de salida igual al del archivo; si el dispositivo rechaza el rate, se elige el más cercano y se emite `event: .resampled(from:to:)`.
- `capabilities`: `seek, gapless, rateMatch, hostQueue`. `isBitPerfect = true`.
- Gapless: dos `AudioFile` precargados, `AudioConverter` por archivo, cola de buffers de 2 tracks; el segundo se encola con precisión de muestra.

### 7.2 `EngineOutput` (procesado)

- `AVAudioEngine` + `AVAudioPlayerNode` + `AVAudioUnitEQ`.
- `capabilities`: `seek, gapless, appVolume, equalizer, crossfade, hostQueue`. `isBitPerfect = false`.
- Se activa cuando el usuario enciende EQ o crossfade, o cuando `HALOutput` no puede tomar el dispositivo.
- El Now Playing muestra `procesado` y el motivo.

### 7.3 `MusicKitTransport`

- `MusicAuthorization.request()` + `ApplicationMusicPlayer`.
- Developer token: JWT ES256 firmado con `.p8` de Media Services (team ID, key ID), generado en el cliente, guardado en Keychain, refrescado cada 6 h.
- `capabilities`: `hostQueue` únicamente. Lo demás lanza.
- Cola: 1 track más el siguiente. La app avanza con `player.state` y `playbackTime`; nunca cede la cola completa.
- Calidad: la decide el ajuste del sistema. La app compara `currentSong` con el tier esperado y muestra `measuredTier` o `systemTier` con el asterisco. `qualityControl` no está en `capabilities`.

### 7.4 `CacheTeeServer` + `StreamDecoder`

- Servidor HTTP local en `127.0.0.1` con puerto efímero, un solo cliente, token por sesión.
- `GET /s/<token>` soporta `Range`.
- Fuente: `URLSession` con `AsyncBytes` contra la URL de RD.
- Escribe a `~/Library/Caches/blob-music/tee/<sha256>.partial`; al completar, verifica tamaño, mide con `AudioFile` y mueve a `~/Music/blob-music/Inbox/`.
- `StreamDecoder` usa `AudioFileStream` + `AudioConverter` para producir PCM mientras llega el archivo. Si el contenedor no es soportado por `AudioFileStream`, se espera la descarga completa y se abre con `AVAudioFile` (el inspector lo informa).

---

## 8. Providers y plugins

### 8.1 Providers builtin

| Provider | Capacidades | Auth |
|---|---|---|
| `local` | `source.resolve` | ninguna |
| `apple` | `catalog.search`, `library.sync`, `source.resolve`, `auth` | MusicKit + `.p8` |
| `musicbrainz` | `catalog.search` (solo identidad) | ninguna |
| `realdebrid` | `source.resolve`, `auth` | token de API en Keychain |

Real-Debrid: `POST /torrents/addMagnet`, `GET /torrents/info/{id}`, `POST /unrestrict/link`. Reintentos con backoff 1s/2s/4s, máximo 3. Timeout 10 s para `info`, 30 s para `unrestrict`.

### 8.2 Manifiesto declarativo

```json
{
  "id": "deezer",
  "name": "Deezer",
  "version": "1.0.0",
  "capabilities": ["catalog.search", "source.resolve"],
  "permissions": { "network": ["api.deezer.com"], "credentials": ["deezer"] },
  "search": {
    "method": "GET",
    "url": "https://api.deezer.com/search",
    "query": { "q": "{query}" },
    "items": "$.data[*]",
    "map": {
      "providerRef": "$.id",
      "title": "$.title",
      "artist": "$.artist.name",
      "durationMs": "$.duration * 1000",
      "album": "$.album.title"
    }
  },
  "resolve": {
    "method": "GET",
    "url": "https://api.deezer.com/track/{providerRef}",
    "map": { "quality": "$.album.tracks.data[0].__unused" }
  }
}
```

Reglas: JSONPath sobre JSON; sin expresiones arbitrarias; `{query}`, `{providerRef}` son las únicas interpolaciones; `network` es la allowlist efectiva.

### 8.3 Plugins de script

- Proceso hijo, JSON-RPC delimitado por líneas sobre stdio.
- Métodos: `initialize`, `catalog.search`, `library.sync`, `source.resolve`, `auth.begin`, `auth.complete`, `shutdown`.
- RPC del host hacia el plugin: `net.get` (allowlist), `credential.get` (solo tras grant), `log`.
- Timeouts: 5 s search/library, 15 s resolve, 30 s auth.
- Sin red propia: **toda** petición pasa por el host. El plugin no necesita entitlement de red y la allowlist es verificable.
- Crash o timeout → `kill(SIGKILL)`, provider a `degraded`, se excluye del `ResolutionEnvironment` por el resto de la sesión.

---

## 9. Library Sync

| Fuente | Cómo | Qué trae |
|---|---|---|
| `local` | `LocalScanner`: recorrido de carpetas configuradas, lectura de tags con `AVAsset`, hash de ruta+tamaño+mtime para no reescanear | pistas, álbumes |
| `apple` | `MusicLibraryRequest` (álbumes, canciones, playlists), paginado | items de biblioteca + ISRC |
| `musicbrainz` | solo bajo demanda durante identidad | recordings, release groups |
| `realdebrid` | sin biblioteca; los magnets que el usuario agrega generan items `rd-queue` | pendientes |
| plugins | `library.sync` si declaran la capacidad | lo que devuelvan |

`Library Sync` es unidireccional (Provider → app) y **nunca borra**: si un item desaparece del provider, se marca `orphanedAt` y se conserva.

---

## 10. State Sync

- `CKRecord` por entidad: `QueueEntry`, `Override`, `PlaylistLocal`, `QualityLadder`, `PluginGrant`.
- `modifiedAt` por registro; conflicto = last-writer-wins por campo (los campos con `modifiedAt` más reciente ganan; los demás se preservan).
- `Override` y `PluginGrant` usan tombstone (`deletedAt`) — nunca se borran del contenedor.
- `QueueEntry.orderKey` usa fractional indexing (strings entre `a` y `z`), así reordenar no reescribe la lista ni genera conflictos.
- `Download` y `SourceRecord` **no** se sincronizan: son estado del disco local.
- Sin red: outbox en SwiftData con `pendingUpload`; se vacía por orden de `modifiedAt`.

---

## 11. UI

Dirección: **editorial**. Navegar es una revista; trabajar es el inspector.

### 11.1 Pantallas

1. **Biblioteca** — rejilla de álbumes (artwork 148 pt, `LazyVGrid` adaptable), encabezados en serif, secciones *Recién agregado*, *Artistas*, *Descargas*. Filtro por provider como chips.
2. **Álbum** — artwork 260 pt, título serif, tracklist con columnas `#  TÍTULO  CALIDAD  DURACIÓN`, calidad como botón-chip.
3. **Inspector** — hoja lateral de 300 pt; tarjetas de fuente con provider, tier, método y capacidades; botón *Fijar esta fuente*.
4. **Now Playing** — barra inferior persistente + vista expandida con artwork grande, medidor de espectro solo en `EngineOutput`.
5. **Plugins** — lista, permisos otorgados, estado (`active`, `degraded`, `disabled`), botón *Instalar desde carpeta*.

### 11.2 Reglas

- El badge de calidad es un botón en toda superficie.
- `*` cuando el tier efectivo ≠ tier pedido.
- Si un transporte está `procesado`, se dice y se explica por qué.
- Nunca se muestra una capacidad apagada sin motivo visible.
- Atajos: `Space` play/pause, `⌘F` buscar, `⌘I` inspector, `⌘→/←` siguiente/anterior, `⌥⌘Q` alternar calidad.

### 11.3 Estados vacíos

Sin Library Sync: "Conecta Apple Music o escanea una carpeta". Sin token de RD: "Real-Debrid no está conectado" con botón. Plugin `degraded`: banner en Plugins, no modal.

---

## 12. Fallos

| Fallo | Detección | Respuesta |
|---|---|---|
| URL de RD expirada | 403/410 | re-resolver; si falla, siguiente Candidate; Source a `stale` |
| Torrent no cacheado | `info.status == downloading` | no bloquea; siguiente Candidate; aviso al completar |
| MusicKit sin autorizar | `MusicAuthorization.status` | transport fuera del resolver; banner |
| Tier real ≠ pedido | `currentSong` + settings | se muestra el medido |
| Archivo movido | `fileExists == false` | Source a `missing`; re-escanear |
| Plugin crashea/cuelga | exit code / timeout | kill; `degraded` por sesión |
| Host no permitido | allowlist | deny; registro en Plugins |
| Dispositivo ocupado | `hogMode` falla | `EngineOutput`; badge "procesado" |
| Rate no soportado | HAL rechaza | rate más cercano + evento `resampled` |
| Conflicto CloudKit | `modifiedAt` | LWW por campo |
| Sin red | `NWPathMonitor` | solo locales y descargas |

---

## 13. Verificación

1. **`Resolver`** — tabla exhaustiva identidad × ladder × environment; sin audio ni red.
2. **Corpus de identidad** — 60 títulos reales con ediciones; grupos esperados escritos a mano.
3. **Suite de conformidad de Transports** — misma suite para `HALOutput`, `EngineOutput`, `MusicKitTransport`; toda operación fuera de `capabilities` debe lanzar.
4. **Cache tee** — byte-exactitud, `Range`, corte y reanudación, archivo final medido.
5. **Host de plugins** — plugin falso: contrato, permiso denegado, crash, timeout.
6. **Smoke manual** — local → Apple → local sin cortes; matar la red a mitad de play; álbum con 1 pista solo en Apple.

---

## 14. Hitos

| Hito | Contenido | Gate |
|---|---|---|
| **M0 Spikes** (3 días) | (a) MusicKit: ¿se puede fijar el tier por sesión? (b) HAL bit-perfect con hog mode en macOS 26. (c) RD `unrestrict` + tee. | Cada spike produce un `.md` con resultado y una decisión |
| **M1 Core** | modelos, `EditionParser`, `IdentityResolver`, `Resolver`, ladder, overrides | 100 % de los tests de resolución e identidad en verde |
| **M2 Local + Playback** | scanner, `HALOutput`, `EngineOutput`, gapless, rate matching | reproducir un FLAC 24/96 con hog mode verificado en `Audio MIDI Setup` |
| **M3 UI** | Biblioteca, Álbum, Inspector, Now Playing, atajos | maqueta HTML implementada; QA de estados vacíos |
| **M4 Apple** | `MusicKitTransport`, Library Sync de Apple | cola mixta Apple/local sin desincronización en 30 min de uso |
| **M5 RD** | provider, tee, medición de calidad | pista de RD suena, se cachea y sobrevive a un reinicio offline |
| **M6 Plugins** | manifiestos, `ScriptHost`, permisos, plugin de ejemplo (metadata de Spotify) | plugin roto no tumba la app ni filtra credenciales |
| **M7 Sync** | CloudKit, outbox, conflictos | dos Macs con la misma cola; editar en ambas sin perder datos |

---

## 15. Riesgos

| Riesgo | Impacto | Mitigación |
|---|---|---|
| MusicKit no permite elegir tier | el ladder solo elige entre fuentes, no dentro de Apple | se declara `qualityControl` ausente; el badge muestra el tier del sistema |
| HAL bit-perfect varía por dispositivo | el claim del producto se debilita | `isBitPerfect` es por sesión y se verifica contra el rate real del dispositivo |
| RD: URLs cortas, torrents muertos | reproducción errática | live-first con tee; degradación a siguiente Candidate |
| SwiftData + CloudKit | limitaciones de esquema y conflictos silenciosos | esquema plano, sin uniques, tombstones, LWW por campo |
| ABI de plugins pública | contrato de mantenimiento permanente | versionado semántico + `initialize` con negociación; sin garantía hasta V2 |
| Apple Developer Program | bloquea MusicKit | prerrequisito explícito; sin él, M4 no arranca |

---

## 16. Legal

La app no elude DRM ni distribuye contenido. Real-Debrid se usa con credenciales del usuario y acciones iniciadas por el usuario. El material descargado por torrent es responsabilidad del usuario y puede ser ilegal según la jurisdicción. El token de RD, el `.p8` de Apple y las cookies de plugins viven en Keychain; no hay telemetría ni salida de datos salvo las llamadas a los providers.
