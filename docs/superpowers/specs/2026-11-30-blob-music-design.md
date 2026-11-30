# blob-music — Diseño V1

**Fecha:** 2026-11-30
**Estado:** aprobado para planificación (revisión 2, tras spec review)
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

- Motor de audio propio con dos backends: bit-perfect (HAL directo) y procesado (AVAudioEngine), con hog mode y rate matching.
- `MusicKitTransport` con `ApplicationMusicPlayer` (lossless según suscripción y ajuste del sistema).
- Biblioteca local: escaneo de carpetas, lectura de tags, deduplicación por contenido.
- `Library Sync` de Apple Music (liked, álbumes, playlists) vía MusicKit.
- Identidad de pistas con MusicBrainz como eje y corpus de pruebas de ediciones.
- Resolver puro con Quality Ladder, Overrides y links de identidad.
- Real-Debrid: magnet → URL → reproducción en vivo con cache tee a disco.
- Host de plugins: manifiestos declarativos + scripts out-of-process con permisos.
- Reproductor inmersivo (portada, letra `.lrc`, cola) con chrome de vidrio y hoja de fuentes.
- Presencia en el sistema: barra de menús, Centro de control y teclas multimedia, Spotlight, Atajos/Siri, widget, Finder/Dock y Handoff.
- `State Sync` entre Macs vía CloudKit privado.

### 2.2 Fuera de V1

- Cliente iPhone/iPad (el target iOS existe en el proyecto, pero no se construye UI hasta V1.1).
- Reproducción de Spotify dentro de la app (V1.1, vía plugin de transport + webview EME).
- YouTube Music (V2, plugin de adquisición; decisión legal aparte).
- Descarga automática de discografías, auto-grab estilo Sonarr, radio, Last.fm, letras sincronizadas descargadas de internet (solo `.lrc` local).
- DSD, ecualización paramétrica avanzada, convolución.
- Gapless y crossfade reales: V1 avanza de pista con el evento `.ended` y un gap mínimo. Se implementan cuando el `Transport` pueda precargar la pista siguiente, y hasta entonces no se anuncian como capacidad.
- Cualquier forma de elusión de DRM.

---

## 3. Arquitectura

```mermaid
flowchart TB
  subgraph App["blob-music.app (SwiftUI)"]
    UI[Library / Album / Now Playing / Inspector / Plugins]
  end
  subgraph Core["Core (puro, sin I/O)"]
    ID[IdentityResolver]
    RS[Resolver]
    QL[QualityLadder]
    EP[EditionParser]
    TC[TransportCapabilities]
  end
  subgraph Play["Playback"]
    PC[PlaybackController]
    TP[Transport protocol]
    HAL[HALOutput · bit-perfect]
    ENG[EngineOutput · DSP]
    MK[MusicKitTransport]
    TEE[CacheTeeServer]
    DEC[StreamDecoder]
  end
  subgraph Data["Store / Sync"]
    SD[(SwiftData)]
    CK[(CloudKit private)]
  end
  subgraph Prov["Providers"]
    AM[AppleMusicProvider]
    MB[MusicBrainzProvider]
    RD[RealDebridProvider]
    FS[LocalScanner]
  end
  subgraph Plug["Plugins"]
    PH[ScriptHost / manifiestos]
  end
  UI --> PC
  PC --> RS
  PC --> TP
  PC --> SD
  TP --> HAL
  TP --> ENG
  TP --> MK
  TP --> TEE
  TEE --> DEC
  Prov --> SD
  SD <--> CK
  PH --> SD
  PH -->|net.get al host| RD
```

El `Resolver` no toca disco ni red: recibe `Source`s, `Override`s, `IdentityLink`s y un `ResolutionEnvironment` ya construidos por quien llama.

### 3.1 Paquetes (SPM local)

| Paquete | Responsabilidad | Depende de |
|---|---|---|
| `Core` | modelos de dominio, `TransportCapabilities`, `EditionParser`, `IdentityResolver`, `QualityLadder`, `Resolver`. Cero I/O | nada |
| `Store` | records `@Model` de SwiftData y mapeo a/desde los tipos de `Core` | Core |
| `Playback` | protocolo `Transport`, `PlaybackController`, `HALOutput`, `EngineOutput`, `MusicKitTransport`, `CacheTeeServer`, `StreamDecoder` | Core, MusicKit |
| `Providers` | `AppleMusicProvider`, `MusicBrainzProvider`, `RealDebridProvider`, `LocalScanner` | Core |
| `Plugins` | manifiestos declarativos, `ScriptHost` (JSON-RPC), permisos | Core |
| `Sync` | mapeo a CloudKit, outbox, resolución de conflictos | Core |
| `CLI` | ejecutable de humo: escanear, resolver, imprimir | Core, Store, Providers |
| `App` | SwiftUI | todos |

`PlaybackController` vive en `Playback` y es el único que instancia transports.

`TransportCapabilities` vive en `Core` porque `Candidate` lo lleva; `Playback` solo define implementaciones.

### 3.2 Invariantes

1. `Resolver` es una función pura: mismos inputs, mismos outputs, sin reloj, sin red, sin disco.
2. Ningún `Transport` recibe audio desde otro **proceso**. El `CacheTeeServer` es in-process: el
   loopback HTTP es transporte de bytes dentro de la app, no IPC entre plugins.
3. La UI nunca enumera capacidades. Cuando algo suena, las lee del `Transport` activo; cuando no, del `Candidate` que el resolver propuso. `isBitPerfect` solo lo reporta el `Transport`, nunca el `Candidate`.
4. Ningún valor de calidad mostrado proviene de la metadata del provider si se puede medir (archivos locales, RD) — en ese caso se mide con `AudioFile`.
5. Los Overrides del usuario nunca se sobrescriben automáticamente.
6. `PlaybackController` es el único que decide backend, fallback y avance de cola.

---

## 4. Modelo de dominio

SwiftData con CloudKit impone: sin `@Attribute(.unique)`, todo opcional o con default, sin relaciones obligatorias. Esquema ilustrativo: los `@Model` viven en `Store` con sufijo `Record` (`TrackIdentityRecord`, `SourceRecord`, `OverrideRecord`, …) y los tipos de valor sin sufijo viven en `Core`; el mapeo es `Mapper`.

```swift
@Model final class TrackIdentityRecord {
  var id: UUID
  var title: String          // título mostrado, tal como llegó
  var baseTitle: String      // normalizado, sin sufijos de edición
  var edition: String        // "remastered-2011" | "live" | "alt-version" | ""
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
  var providerRef: String        // track id, path absoluto, o magnet#índice
  var codec: String              // "flac", "alac", "aac", "mp3"
  var bitDepth: Int
  var sampleRateHz: Int
  var bitrateKbps: Int
  var isMeasured: Bool           // true si vino de AudioFile, no de metadata
  var methodRaw: String          // localFile | directURL | bridgedSession
  var health: String             // ok | stale | missing
  var lastVerifiedAt: Date?
  var modifiedAt: Date
}

@Model final class IdentityLinkRecord {
  var id: UUID
  var fromIdentityId: UUID       // la pista que sobra
  var toIdentityId: UUID         // la canónica
  var origin: String             // user | auto
  var createdAt: Date
  var deletedAt: Date?           // tombstone
}

@Model final class Provider {
  var id: String                 // "local", "apple", "rd", "plugin:deezer"
  var kind: String               // builtin | declarative | script
  var displayName: String
  var enabled: Bool
  var capabilitiesCSV: String    // catalog.search,library.sync,source.resolve,auth
}

@Model final class OverrideRecord {
  var id: UUID
  var identityId: UUID
  var preferredProviderId: String
  var preferredSourceRef: String?
  var createdAt: Date
  var deletedAt: Date?           // tombstone
}

@Model final class LibraryItemRecord {
  var id: UUID
  var providerId: String
  var kind: String               // track | album | playlist
  var providerRef: String
  var title: String
  var artistCredit: String?
  var identityId: UUID?
  var addedAt: Date
  var orphanedAt: Date?
}

@Model final class PlaylistLocal {
  var id: UUID
  var name: String
  var itemIdsCSV: String         // orderKey:identityId, separados por \n
  var createdAt: Date
  var modifiedAt: Date
}

@Model final class QueueEntryRecord {
  var id: UUID
  var orderKey: String           // fractional index
  var identityId: UUID
  var chosenSourceRef: String?
  var state: String              // pending | playing | played | failed
  var modifiedAt: Date
}

@Model final class QualityLadderRecord {
  var id: UUID                   // singleton
  var tiersJSON: Data            // [QualityTier] codificado
  var modifiedAt: Date
}

@Model final class TorrentJobRecord {
  var id: UUID
  var providerRef: String        // magnet#índice
  var status: String             // downloading | ready | failed
  var progressPct: Int
  var identityId: UUID?
  var createdAt: Date
  var modifiedAt: Date
}

@Model final class DownloadRecord {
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

@Model final class PluginGrantRecord {
  var pluginId: String
  var allowedHostsCSV: String
  var fsScope: String            // "plugins/<id>"
  var credentialProviderIdsCSV: String
  var grantedAt: Date
}
```

`QualityTier` es un `struct` de `Core` y no persiste por sí solo; el singleton `QualityLadderRecord` guarda la escalera completa. Se siembra con `QualityLadder.standard` en el primer arranque.

**Deduplicación.** `LocalScanner` calcula `contentHash = SHA-256(primer 1 MiB + size)` por archivo. Dos archivos con el mismo hash son el mismo contenido: solo el de mayor `QualityTier` produce un `SourceRecord`; el otro se reporta en el resultado del escaneo (el CLI lo imprime) y en M1 no se persiste. El valor `health = duplicate` queda reservado para M1.5, cuando el escaneo se guarde en SwiftData. Nunca se borra nada del disco.

---

## 5. Identidad

### 5.1 `EditionParser`

Entrada: título crudo. Salida: `(baseTitle, edition, featuredArtist)`.

Reglas sobre el título normalizado (NFKD, sin diacríticos, minúsculas, puntuación → espacio, colapso de espacios):

| Patrón | Efecto | Identidad |
|---|---|---|
| `(remaster(ed)? (\d{4})?)`, `- \d{4} remaster` | `edition = remastered-<año o any>` | distinta |
| `(live …)`, `- live at …` | `edition = live` | distinta |
| `(acoustic\|unplugged\|demo\|instrumental\|a cappella)` | `edition = alt-version` | distinta |
| `(feat. X)` | se mueve a `featuredArtist` | misma |
| `(official (music )?video)`, `(lyric video)`, `(audio)` | se descarta | misma |
| `(deluxe\|bonus track\|explicit)` | se descarta, **no** produce edición | misma |

`deluxe` no es una `Edition`: cambia el tracklist del álbum, no la grabación.

### 5.2 `artistKey`

Normalización fija, testeable: NFKD sin diacríticos, minúsculas, se elimina el prefijo `the `, `&` → `and`, se eliminan `feat.`/`ft.` y sufijos entre paréntesis, puntuación → espacio, colapso de espacios. `"The Beatles"`, `"Beatles"` y `"BEATLES"` colapsan al mismo `artistKey`.

### 5.3 Algoritmo

```
identity(for candidate, using mb) ->
  1. si candidate.isrc != nil:
        r = mb.recordingByISRC(isrc); si existe -> link(mbid, confidence 1.0)
  2. t = mb.searchRecording(baseTitle, artistKey, durationMs ±3000)
        un solo hit con Δduration ≤ 2000 -> link(mbid, 0.9)
        varios hits -> mejor Δ, confidence 0.6, requiere confirmación
  3. fuzzy local: mismo baseTitle+edition+artistKey, Δduration ≤ 2000 -> link(0.5)
  4. ninguno -> nueva TrackIdentity, confidence 0
```

Banda de duración, sin zonas muertas:

| Δduration | Resultado |
|---|---|
| ≤ 2000 ms | fusión automática si `baseTitle`, `edition` y `artistKey` coinciden |
| 2001–5000 ms | identidad nueva + propuesta de link (`confidence 0.4`), requiere confirmación |
| > 5000 ms | identidades distintas, sin propuesta |

Confirmar una propuesta crea un `IdentityLink` con `origin = user`. Un `IdentityLink` no borra la identidad sobrante: la marca como alias para que la próxima resolución la redirija a la canónica. Es reversible (tombstone).

MusicBrainz: rate limit 1 req/s, `User-Agent: blob-music/0.1 (contacto)`, cache local 30 días.

---

## 6. Resolución

```swift
struct ResolutionEnvironment {
  let availableProviders: Set<String>   // provider habilitado y alcanzable
  let authorizedProviders: Set<String>  // MusicKit autorizado, RD con token válido
  let nativeBackend: NativeBackend      // .bitPerfect | .processed
  let isOffline: Bool
}

enum NativeBackend { case bitPerfect, processed }

struct Candidate {
  let source: SourceRecord
  let capabilities: TransportCapabilities
  let isBitPerfect: Bool
}

func resolve(identityId: UUID,
             sources: [Source],
             ladder: QualityLadder,
             overrides: [Override],
             env: ResolutionEnvironment) -> [Candidate]
```

El `Resolver` no recibe `IdentityLink`s: la redirección alias → canónica se aplica al cargar las fuentes de una identidad (`Mapper`), antes de llamar al resolver, para que el núcleo siga siendo una función pura de tres listas.

**Regla método → transport.** No hay ambigüedad:

| `SourceRecord.method` | Transport | Capacidades |
|---|---|---|
| `.localFile` | `HALOutput` si `env.nativeBackend == .bitPerfect`, si no `EngineOutput` | las del backend elegido |
| `.directURL` | igual que `.localFile` (el tee entrega PCM en proceso) | las del backend elegido |
| `.bridgedSession` | `MusicKitTransport` | `[.seek, .hostQueue]` |

Filtros, en orden: `health != .missing`; provider en `availableProviders`; si `isOffline`, fuera `.directURL`; si `.bridgedSession`, provider en `authorizedProviders`.

Orden:

1. `Override` activo (`deletedAt == nil`) para esa identidad → primero; si trae `preferredSourceRef` y esa fuente existe, gana sobre las demás.
2. `ladder.position(of: tier)` ascendente (0 = mejor).
3. `health == ok` antes que `stale`.
4. `lastVerifiedAt` más reciente.
5. `providerId` alfabético (determinismo en tests).

---

## 7. Transports

```swift
struct TransportCapabilities: OptionSet, Codable, Sendable {
  let rawValue: Int
  static let seek, gapless, rateMatch, appVolume, equalizer,
             crossfade, hostQueue  // 1<<0 ... 1<<6
}

// Una capacidad sin operación en el protocolo es una mentira: por eso no existe
// `qualityControl` (MusicKit no lo expone) ni se anuncia `gapless` en V1.

enum TransportEvent { position(ms:), ended, stopped, failed(TransportError),
                      resampled(from:to:), degraded(reason: String) }
enum TransportOperation { seek, setVolume, setQuality, next }

enum TransportError: Error, Equatable {
  case unsupported(TransportOperation)   // seek | setVolume | setQuality | next
  case fileMissing(String)
  case deviceRejected(String)
  case playbackFailed(String)
}

protocol Transport: AnyObject {
  var capabilities: TransportCapabilities { get }
  var isBitPerfect: Bool { get }
  func load(_ candidate: Candidate, startAt ms: Int) async throws
  func play() async throws
  func pause() async
  func seek(to ms: Int) async throws
  func setVolume(_ v: Float) async throws
  func stop() async
  var events: AsyncStream<TransportEvent> { get }   // position, ended, failed, resampled
  var positionMs: Int { get async }
}
```

**Contrato:** toda operación no declarada en `capabilities` **lanza** `TransportError.unsupported`. Nunca no-op.

### 7.1 `HALOutput` (bit-perfect)

- `AudioUnit` con `kAudioUnitSubType_HALOutput`, alimentado por un `PCMRing` que un productor llena desde disco en bloques de 2048 frames.
- Hog mode: `kAudioDevicePropertyHogMode` con `pid_t(getpid())`.
- Rate matching: `kAudioDevicePropertyNominalSampleRate` = rate del archivo, antes de instanciar el AU. **El cambio es asíncrono** (medido: `setNominalSampleRate` devuelve `true` hasta ~500 ms antes de que el dispositivo lo refleje), así que se sondea el rate real antes de decidir el veredicto.
- Si el dispositivo rechaza el rate: se elige el más cercano, se emite `resampled(from:to:)` y `isBitPerfect = false`.
- `capabilities`: `seek, rateMatch, hostQueue`. Sin `gapless`: V1 avanza de pista con `.ended`.

**Medición real (Mac16,8 / macOS 27.2.1, `docs/spikes/hog-mode.md`):** hog mode y 96 kHz son alcanzables, pero el ASBD del dispositivo es **float32**. Un archivo entero 24/96 produce veredicto `.converted` y `isBitPerfect = false`. Consecuencia de producto: `bit-perfect` solo se declara si el veredicto es `.bitPerfect`; en el caso normal la UI dice `hog mode · 96 kHz` y nunca miente. Alcanzar PCM entero exigiría abrir el dispositivo con un ASBD entero (no soportado por estos altavoces) o un DAC externo que lo exponga.

### 7.2 `EngineOutput` (procesado)

- `AVAudioEngine` + `AVAudioPlayerNode` + `AVAudioUnitEQ`.
- `capabilities`: `seek, appVolume, equalizer, crossfade, hostQueue`. Sin `gapless`, por la misma razón.
- Se activa cuando el usuario enciende EQ o crossfade, o cuando `HALOutput` no puede tomar el dispositivo.
- El Now Playing muestra `procesado` y el motivo.

### 7.3 `MusicKitTransport`

- `MusicAuthorization.request()` + `ApplicationMusicPlayer`.
- Developer token: JWT ES256 firmado con el `.p8` de Media Services, generado en el cliente, guardado en Keychain, refrescado cada 6 h.
- `capabilities`: `seek, hostQueue`.
- Cola: 1 track más el siguiente; la app avanza con `player.state` y `playbackTime`.
- Calidad: la decide el ajuste del sistema. **Spike M0(a):** verificar si MusicKit expone control de tier por sesión; si no (lo esperado), la UI muestra el tier del sistema con asterisco y no existe capacidad de control de calidad.

### 7.4 `CacheTeeServer` + `StreamDecoder`

- Servidor HTTP local en `127.0.0.1` (in-process), puerto efímero, token por sesión, `Range` soportado.
- Fuente: `URLSession` con `AsyncBytes` contra la URL de RD.
- Clave del archivo: `SHA-256(providerId + providerRef)` — **no** la URL, que cambia en cada resolución. Así el corte y la reanudación sobreviven a una URL nueva.
- Escritura a `~/Library/Caches/blob-music/tee/<hash>.partial`; al completar: verifica tamaño, mide con `AudioFile`, mueve a `~/Music/blob-music/Inbox/`, crea un `Download`, y **crea un `SourceRecord` nuevo** con `providerId = local`, `providerRef` = path absoluto, `isMeasured = true`. El `SourceRecord` de RD queda `stale` hasta la próxima re-resolución.
- `StreamDecoder`: `AudioFileStream` + `AudioConverter` para PCM progresivo. Si el contenedor no es soportado, espera la descarga completa y abre con `AVAudioFile`; el inspector lo informa.

### 7.5 `PlaybackController`

Único orquestador. Estado: `queue: [QueueItem]` (valor de `Core`/`Playback`, **no** el `@Model`), `current: Candidate?`, `transport: Transport?`, `mode: bitPerfect | processed`. La persistencia de la cola la hace `Store` detrás de un `QueueStore` inyectado; `Playback` no importa SwiftData.

| Responsabilidad | Regla |
|---|---|
| Elegir backend | `dspEnabled == false` → `HALOutput`; si `load` falla por dispositivo ocupado → `EngineOutput` + evento `degraded` |
| Elegir transport | por `method` según §6 |
| Fallback | `TransportError.playbackFailed` o `.fileMissing` → siguiente `Candidate`; si se agotan, estado `failed` visible en la cola |
| Avance de cola | `events.ended` → siguiente `QueueEntry`; en `MusicKitTransport`, cuando `positionMs` alcanza la duración menos 1 s |
| Re-resolver | en cada `load` recalcula `Candidate`s; nunca reutiliza una URL |
| `directURL` | pide la URL a un `URLProvider` inyectado (lo implementa `RealDebridProvider` en M5); si no hay, el Candidate se descarta |
| Publicar a la UI | `AsyncStream<NowPlaying>` con título, provider, `measuredTier`, `isBitPerfect`, `capabilities` |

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

La `map` es un conjunto **cerrado** de claves; el resultado debe poder construir un `SourceRecord` completo.

```json
{
  "manifestVersion": 1,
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
      "album": "$.album.title",
      "durationMs": { "path": "$.duration", "multiply": 1000 },
      "isrc": "$.isrc"
    }
  },
  "resolve": {
    "method": "GET",
    "url": "https://api.deezer.com/track/{providerRef}",
    "map": {
      "providerRef": "$.id",
      "codec": "$.codec",
      "bitDepth": "$.bitDepth",
      "sampleRateHz": "$.sampleRateHz",
      "bitrateKbps": "$.bitrateKbps",
      "url": "$.playbackUrl"
    },
    "methodKind": "directURL"
  }
}
```

Claves permitidas en `search.map`: `providerRef, title, artist, album, durationMs, isrc, mbid`.
Claves permitidas en `resolve.map`: `providerRef, codec, bitDepth, sampleRateHz, bitrateKbps, url, methodKind`.
Claves permitidas en `library.sync.map`: las mismas de `search.map` más `kind` (`track | album | playlist`).

**Gramática de valores.** Un valor del `map` es un JSONPath (`"$.artist.name"`) o un objeto con exactamente `path` y, opcionalmente, `multiply` y `divide` (enteros). No hay expresiones: `"$.duration * 1000"` se rechaza. Cadenas resultantes se recortan; números fuera de rango se rechazan.

**Credenciales.** `permissions.credentials` declara qué identificadores puede pedir el plugin; el manifiesto añade `credentials.in` (`"header"` o `"query"`) y `credentials.name` (p. ej. `"Authorization"`). Sin ese bloque, el plugin no recibe credenciales aunque las tenga declaradas.

Un manifiesto con una clave o una expresión fuera de la lista se rechaza al instalar, indicando el campo. `network` es la allowlist efectiva; `{query}`, `{providerRef}` y `{offset}` son las únicas interpolaciones.

### 8.3 Plugins de script

- Proceso hijo, JSON-RPC delimitado por líneas sobre stdio.
- Métodos: `initialize`, `catalog.search`, `library.sync`, `source.resolve`, `auth.begin`, `auth.complete`, `shutdown`.
- RPC del host hacia el plugin: `net.get` (allowlist), `credential.get` (solo tras grant), `log`.
- Timeouts: 5 s search/library, 15 s resolve, 30 s auth.
- Sin red propia: **toda** petición pasa por el host vía `net.get`.
- Crash o timeout → `kill(SIGKILL)`, provider a `degraded`, excluido del `ResolutionEnvironment` por el resto de la sesión.

---

## 9. Library Sync

| Fuente | Cómo | Qué trae |
|---|---|---|
| `local` | `LocalScanner`: carpetas configuradas, tags con `AVAsset`, `contentHash` SHA-256, dedupe por hash | pistas, álbumes |
| `apple` | `MusicLibraryRequest` (álbumes, canciones, playlists), paginado | items + ISRC |
| `musicbrainz` | solo bajo demanda durante identidad | recordings, release groups |
| `realdebrid` | sin biblioteca: cada magnet agregado crea un `TorrentJob` y, al completarse, un `LibraryItem` del provider `local` | pendientes y descargas |
| plugins | `library.sync` si declaran la capacidad | lo que devuelvan |

Es unidireccional (Provider → app) y **nunca borra**: si un item desaparece del provider, se marca `orphanedAt`.

---

## 10. State Sync

Todo el sync pasa por el protocolo `StateStore` (ADR 0006), implementado por `CloudKitStateStore` en `Sync`; `Store` no conoce CloudKit.

- `CKRecord` por entidad: `TrackIdentityRecord`, `IdentityLinkRecord`, `OverrideRecord`, `QueueEntryRecord`, `PlaylistItemRecord`, `PlaylistLocalRecord`, `QualityLadderRecord`, `PluginGrantRecord`, `LibraryItemRecord`.
- `SourceRecord`, `TorrentJobRecord`, `DownloadRecord` y `HistoryEvent` **no** se sincronizan: describen el disco y las sesiones de una máquina. La otra Mac re-resuelve sus propias fuentes, y el historial de escucha queda fuera de V1.
- Conflicto: **last-writer-wins por registro** usando `modifiedAt`. No hay timestamps por campo; para las entidades con varios campos independientes (`PlaylistLocalRecord`, `QualityLadderRecord`) el registro entero es la unidad, aceptando que una edición concurrente pierda.
- `QualityLadderRecord` usa un `id` fijo y documentado (`UUID(uuidString: "00000000-0000-0000-0000-000000000001")`), no aleatorio: dos Macs deben pelear por el mismo registro.
- Colecciones: cada elemento de una playlist es su propio `PlaylistItemRecord` con `deletedAt` y `orderKey`; así el borrado viaja y el reordenar no reescribe la lista.
- `OverrideRecord`, `IdentityLinkRecord`, `PluginGrantRecord` y `PlaylistItemRecord` usan tombstone (`deletedAt`); nunca se borran del contenedor. Cualquier borrado actualiza `deletedAt` **y** `modifiedAt` en la misma transacción, o el LWW lo resucita.
- `QueueEntryRecord.orderKey` es un fractional index (strings entre `a` y `z`).
- Sin red o sin cuenta de iCloud: `OutboxEntryRecord` (`entityId`, `entityType`, `modifiedAt`) se vacía por `modifiedAt` ascendente. La app funciona completa sin iCloud; el sync aparece como `deshabilitado` en ajustes.

---

## 11. UI

Dirección: **inmersivo con vidrio**. La app abre en el reproductor, no en una tabla. Maqueta: `docs/mockups/ui-v3.html`.

### 11.1 Principios

1. **El fondo es el artwork.** Toda la ventana es vidrio encima de una versión difuminada (38 px, `saturate(1.6)`) de la portada.
2. **Una superficie a la vez**: Portada, Letra, Cola. El rail de 64 pt es la única navegación permanente.
3. **El control de calidad no compite con la portada**: vive en una hoja que baja desde el chip de calidad.
4. **Waveform scrubbable** de 96 barras en lugar de una barra fina: se pincha cualquier punto y hace seek.
5. **Tipografía centrada, una sola jerarquía**; todo lo demás es silencio visual.
6. **Movimiento de 220–320 ms** en la hoja y el cambio de modo; nada rebota.

### 11.2 Estructura

- **Rail** (64 pt): reproductor, biblioteca, cola, fuentes, plugins, ajustes.
- **Escenario** centrado: portada `min(46vh, 430)` con sombra teñida por el artwork; título 22 pt; artista 13 pt.
- **Waveform** 560 × 96 barras; tiempo transcurrido y restante en números tabulares.
- **Transporte** con tres controles de 24–32 pt y 44 pt de separación.
- **Dock de vidrio** (760 pt): píldora de volumen, chip de calidad (`FLAC 24/96 · Local` con punto verde), chip de ruta (`bit-perfect` / `procesado`), y tarjeta *Siguiente* con miniatura.
- **Hoja de fuentes** (720 pt, detents medio/completo): una fila por provider con `tier`, método y check; botón *Fijar*.

### 11.3 Reglas

- El chip de calidad muestra el tier **medido**; `*` cuando el tier efectivo no es el pedido.
- La ruta se declara: `bit-perfect` solo con hog mode + rate exacto + ASBD idéntico; si hay hog mode pero el dispositivo es float, dice `hog mode · <rate>`; si no hay hog mode, `procesado` y el motivo en la hoja.
- La letra se lee de un `.lrc` junto al audio; si no existe, se dice. Sin servicios externos.
- Abrir la hoja no cambia la reproducción; *Fijar* escribe un `Override` y actualiza el chip.

### 11.4 Materiales y compatibilidad

- macOS 26+: `glassEffect` para dock y hoja.
- macOS 14–15: `ultraThinMaterial` + `NSVisualEffectView`; bordes de 1 px con highlight interno. La app no puede requerir 26.
- Un solo theme por sesión derivado de `colorScheme`; el tinte del artwork se aclara en modo claro para mantener contraste AA.

### 11.5 Integración con el sistema

| Superficie | API | Qué aporta |
|---|---|---|
| Barra de menús | `MenuBarExtra` | pista actual, calidad real, play/pause, abrir la hoja |
| Centro de control y teclas multimedia | `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` | la app es el reproductor del sistema, no un reproductor dentro de una app |
| Spotlight | `CSSearchableIndex` + `NSUserActivity` | encontrar una pista y reproducirla sin abrir la ventana |
| Atajos y Siri | `AppIntents` + `AppShortcutsProvider` | "Reproducir X desde la mejor fuente" como acción automatizable |
| Widgets | `WidgetKit` + `AppIntent` | now playing y cola en el escritorio |
| Finder y Dock | `CFBundleDocumentTypes` (`UTType.audio`), `NSServices`, `applicationDockMenu` | doble clic para reproducir; "Añadir a la cola" desde el menú contextual |
| Handoff | `NSUserActivity` (`isEligibleForHandoff`) | pasar la pista en curso al iPhone |

Regla de honestidad: `MPNowPlayingInfoCenter` publica el `QualityTier` medido, no el prometido; si la ruta deja de ser bit-perfect (AirPlay, agregado del sistema), el Now Playing del sistema lo dice igual que la ventana.

### 11.6 Portabilidad

El mismo layout es el del iPhone: en móvil el rail desaparece, el escenario ocupa la pantalla y el dock se parte en dos píldoras (volumen y *Siguiente*). Una sola especificación de vista para los dos shells.

## 12. Fallos

| Fallo | Detección | Respuesta |
|---|---|---|
| URL de RD expirada | 403/410 | re-resolver; si falla, siguiente Candidate; Source a `stale` |
| Torrent no cacheado | `info.status == downloading` | no bloquea; siguiente Candidate; `TorrentJob` avisa al completar |
| MusicKit sin autorizar | `MusicAuthorization.status` | transport fuera del resolver; banner |
| Tier real ≠ pedido | `currentSong` + settings | se muestra el medido |
| Archivo movido | `fileExists == false` | Source a `missing`; re-escanear |
| Plugin crashea/cuelga | exit code / timeout | kill; `degraded` por sesión |
| Host no permitido | allowlist | deny; registro en Plugins |
| Dispositivo ocupado | hog mode falla | `EngineOutput`; badge "procesado" |
| Rate no soportado | HAL rechaza | rate más cercano + evento `resampled` |
| Dispositivo desaparece o cambia de rate con hog mode tomado | `kAudioDevicePropertyDeviceIsAlive` / listener de rate | `stop`, reabrir en el dispositivo por defecto, aviso |
| Disco lleno durante el tee | `ENOSPC` al escribir | aborta la descarga, borra el `.partial`, `TorrentJob` a `failed` |
| Conflicto CloudKit | `modifiedAt` | LWW por registro |
| Sin red | `NWPathMonitor` | solo locales y descargas |
| Sin cuenta de iCloud | `CKContainer.accountStatus` | State Sync `disabled`, resto funciona |

---

## 13. Verificación

1. **`Resolver`** — tabla exhaustiva fuente × ladder × environment × overrides.
2. **Corpus de identidad** — 60 títulos reales con ediciones; grupos esperados escritos a mano.
3. **Suite de conformidad de Transports** — misma suite para `HALOutput`, `EngineOutput`, `MusicKitTransport`; toda operación fuera de `capabilities` lanza, y toda capacidad anunciada tiene una operación que la ejerce.
4. **Cache tee** — byte-exactitud, `Range`, corte y reanudación con URL distinta, archivo final medido.
5. **Host de plugins** — plugin falso: contrato, permiso denegado, crash, timeout.
6. **Library Sync** — item que desaparece del provider queda `orphaned`, no borrado; re-scan no duplica por `contentHash`.
7. **State Sync** — dos contextos en memoria: LWW por registro, outbox sin red, tombstone no resucita.
8. **Smoke manual** — local → Apple → local sin cortes; matar la red a mitad de play; álbum con una pista solo en Apple.

---

## 14. Hitos

| Hito | Contenido | Gate |
|---|---|---|
| **M0 Spikes** (3 días) | (a) ¿MusicKit expone control de tier? (b) HAL bit-perfect con hog mode en macOS 26. (c) RD `unrestrict` + tee. | Cada spike produce un `.md` con resultado y la decisión que habilita o bloquea |
| **M1 Core** | modelos, `EditionParser`, `artistKey`, identidad, `Resolver`, ladder, overrides, `LocalScanner`, CLI de humo | 32 funciones de test en verde; el CLI resuelve candidatos de una carpeta real |
| **M1.5 MusicBrainz** | `MusicBrainzProvider`, cache 30 días, rate limit 1 req/s, enriquecimiento ISRC/MBID | corpus de 60 títulos con ediciones |
| **M2 Playback** | `Transport`, `EngineOutput`, `HALOutput`, `PlaybackController` | FLAC 24/96 con hog mode verificado en `Audio MIDI Setup` |
| **M3 UI** | Reproductor inmersivo, modos Portada/Letra/Cola, waveform, dock de vidrio, hoja de fuentes (mismo plan que M2) | maqueta `ui-v3.html` implementada; QA de estados vacíos |
| **M3.5 Sistema** | `MenuBarExtra`, `MPNowPlayingInfoCenter`, Spotlight, `AppIntents`, widget, Finder/Dock, Handoff | la pista suena desde Spotlight y las teclas multimedia controlan la app |
| **M4 Apple** | `MusicKitTransport`, Library Sync de Apple | cola mixta Apple/local sin desincronización en 30 min |
| **M5 RD** | provider, tee, medición, `TorrentJob` | pista de RD suena, se cachea y sobrevive a un reinicio offline |
| **M6 Plugins** | manifiestos, `ScriptHost`, permisos, plugin de ejemplo | plugin roto no tumba la app ni filtra credenciales |
| **M7 Sync** | CloudKit, outbox, conflictos | dos Macs con la misma cola; editar en ambas sin perder datos |

---

## 15. Riesgos

| Riesgo | Impacto | Mitigación |
|---|---|---|
| MusicKit no permite elegir tier | el ladder solo elige entre fuentes, no dentro de Apple | no se anuncia capacidad de control de calidad; el badge muestra el tier del sistema |
| HAL bit-perfect varía por dispositivo | el claim del producto se debilita | `isBitPerfect` es por sesión y se verifica contra el rate real |
| RD: URLs cortas, torrents muertos | reproducción errática | live-first con tee; degradación a siguiente Candidate |
| SwiftData + CloudKit | conflictos y limitaciones de esquema | esquema plano, sin uniques, tombstones, LWW por registro |
| ABI de plugins pública | contrato de mantenimiento permanente | versionado (`manifestVersion`) + `initialize` con negociación |
| Apple Developer Program | bloquea MusicKit | prerrequisito explícito; sin él, M4 no arranca |
| APIs del sistema cambian por versión | superficies rotas | paths de disponibilidad y degradación: sin widget, sin glass, sin Handoff, el resto sigue |

---

## 16. Legal

La app no elude DRM ni distribuye contenido. Real-Debrid se usa con credenciales del usuario y acciones iniciadas por el usuario. El material descargado por torrent es responsabilidad del usuario y puede ser ilegal según la jurisdicción. El token de RD, el `.p8` de Apple y las credenciales de plugins viven en Keychain; no hay telemetría.
