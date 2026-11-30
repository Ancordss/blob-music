# blob-music — Diseño iOS: Stremio para música

**Fecha:** 2026-12-01
**Estado:** aprobado, reemplaza el diseño macOS (archivado en `docs/archive/2026-11-30-macos-design.md`)
**Plataforma:** iOS 17+, distribuida por sideload.

---

## 1. Producto

Un cliente tipo Stremio, pero de música: el usuario instala **plugins** que exponen catálogos y fuentes, y la app agrega todo en una sola lista. Las fuentes se reproducen a través de una cuenta **debrid** del usuario, que convierte un magnet en una URL HTTPS. Apple Music, YouTube Music y Spotify se añaden después como plugins del mismo protocolo.

Lo que la app aporta, y que ningún cliente debrid hace bien:

1. **Un solo buscador y una sola cola** sobre todos los plugins instalados.
2. **Ranking explícito de fuentes**: cada stream declara su calidad; la app ordena por una escalera editable y dice qué se va a reproducir antes de reproducirlo.
3. **Reproducción sin descargar**: la URL del debrid se pide en el momento y nunca se guarda.

## 2. Por qué iOS cambia el diseño

| Antes (macOS) | Ahora (iOS) |
|---|---|
| Motor propio, hog mode, rate matching | `AVAudioSession` manda; no hay hog mode ni se elige el rate |
| "bit-perfect" como eje del producto | **se elimina la promesa**: la calidad es la de la fuente, no la de la ruta |
| Archivos locales y Real-Debrid | **debrid es la única fuente**; no hay escaneo de disco |
| Ventana con tres columnas | pestañas tipo Stremio: Descubrir · Biblioteca · Plugins · Reproductor |
| App Store posible | **sideload obligatorio** (ver §10) |

## 3. Modelo: plugin

Un plugin es un servidor HTTP que habla cuatro endpoints con la forma de los addons de Stremio. Se instala pegando una URL de manifiesto.

```
GET {base}/manifest.json
GET {base}/catalog/{type}/{id}.json[?skip=N]
GET {base}/meta/{type}/{id}.json
GET {base}/stream/{type}/{id}.json
```

- `type ∈ {track, album, artist}`.
- `id` es el identificador del plugin; la app lo trata como opaco y lo prefija con el id del plugin para que sea único globalmente (`{pluginId}::{id}`).
- Un plugin puede requerir configuración: `{base}/{config}/manifest.json`, igual que Stremio.

Manifiesto (`PluginManifest` en `Core`):

```json
{
  "id": "org.example.debrid",
  "version": "1.0.0",
  "name": "Debrid streams",
  "resources": ["catalog", "meta", "stream"],
  "types": ["track", "album"],
  "catalogs": [{ "type": "track", "id": "trending", "name": "Tendencias" }],
  "idPrefixes": ["blob:"]
}
```

`resources` acepta strings u objetos con `name`/`types`/`idPrefixes`; recursos desconocidos se ignoran.

### 3.1 Stream

```json
{ "streams": [
  { "url": "https://cdn.example/a.flac",
    "name": "RD", "title": "Queen · FLAC 24/96",
    "quality": { "codec": "flac", "bitDepth": 24, "sampleRateHz": 96000, "sizeBytes": 51200000 } },
  { "infoHash": "0123456789abcdef0123456789abcdef01234567", "fileIdx": 3,
    "quality": { "codec": "flac", "bitDepth": 16, "sampleRateHz": 44100 } }
] }
```

`quality` es una extensión nuestra: sin ella la app no puede ordenar y el usuario ve una lista arbitraria. Si falta, la fuente va al final y se etiqueta como "sin metadatos", nunca se inventa un formato.

Un stream con `url` se reproduce directo; con `infoHash` pasa por el debrid del usuario.

### 3.2 Ranking

`StreamAggregator.rank` (`Core`, ya implementado y testeado): deduplica por URL o por `infoHash#fileIdx`, ordena por `QualityLadder.position(of:)`, luego bitrate, luego tamaño, luego `pluginId` y URL para que el orden sea determinista. Entradas sin `quality` al final.

## 4. Modelo: debrid

Un `DebridProvider` traduce lo que da un plugin a una URL reproducible:

```swift
protocol DebridProvider {
  var id: String { get }          // "realdebrid", "alldebrid", "premiumize", "torbox"
  func resolve(_ link: DebridLink) async throws -> URL
}
```

- `.directURL(url)` → passthrough (útil para plugins que ya entregan HTTPS).
- `.torrent(infoHash, fileIdx)` → añadir magnet, seleccionar archivo, desbloquear.

Reglas: la URL **nunca** se persiste (expira en horas); se pide en cada reproducción. Errores tipados: `notCached`, `unauthorized`, `rateLimited`, `rejected`.

V1 implementa **Real-Debrid**; los otros tres entran detrás de la misma interfaz.

## 5. Reproducción en iOS

- `AVAudioSession` `.playback`, categoría correcta para audio en segundo plano (`UIBackgroundModes: audio`).
- `AVPlayer` sobre la URL resuelta; `AVPlayerItem` con `preferredForwardBufferDuration` corto (streaming, no descarga).
- Flujo por pista: `stream` del plugin → `DebridLink` → `resolve` → `AVPlayerItem`.
- Formatos soportados por `AVPlayer` **a verificar en el spike M0**: FLAC, ALAC, AAC, MP3 sí; Opus/Ogg probablemente no. Si una fuente no es reproducible, se muestra el motivo y se salta a la siguiente del ranking — no se finge que suena.
- Sin promesa de bit-perfect: la app dice `FLAC 24/96 · RD` y, si AirPlay está activo, `AirPlay (transcodifica)`.
- Cola con fallback: si una URL falla (403/410), se re-resuelve una vez y luego se pasa al siguiente `StreamCandidate`.

## 6. Estado local

- `PluginRecord` (id, nombre, base URL, config, habilitado, estado).
- `DebridAccount` (provider, token en Keychain, expiración).
- `Favorite`, `PlaylistLocal`, `HistoryEntry`.
- Persistencia: SwiftData (requiere Xcode); el modelo de clases ya está pensado para CloudKit (sin `@Attribute(.unique)`, todo con default).

## 7. UI

Pestañas:

1. **Descubrir** — filas horizontales por catálogo (`trending`, `nuevos`, por plugin), con artwork.
2. **Buscar** — campo global: consulta todos los plugins en paralelo, agrupa por tipo y deduplica por identidad.
3. **Pista** — hoja con los `StreamCandidate` ordenados: plugin, tier, tamaño, y botón *Reproducir*. Es el equivalente al "select stream" de Stremio.
4. **Reproductor** — el diseño aprobado (`docs/mockups/ui-v3.html`): portada, letra (`.lrc` si el plugin la sirve), cola, dock de vidrio.
5. **Plugins** — instalar por URL, ver manifiesto, habilitar/deshabilitar, estado y errores.
6. **Debrid** — conectar cuenta, ver expiración, probar resolución.

## 8. Fallos

| Fallo | Detección | Respuesta |
|---|---|---|
| Plugin caído o lento | timeout 5 s por endpoint | se excluye de la consulta, se marca `degraded`, no bloquea a los demás |
| Manifiesto inválido | decodificación | se rechaza al instalar con el campo culpable |
| Debrid sin caché | error del proveedor | se ofrece "pedir al debrid" y se avisa; el resto de fuentes sigue disponible |
| URL expirada | 403/410 | re-resolver una vez; luego siguiente candidato |
| Formato no reproducible | `AVPlayerItem.status == .failed` | mensaje con el codec y salto al siguiente |
| Sin cuenta debrid | token ausente | los streams con `infoHash` se muestran deshabilitados con el motivo |
| AirPlay activo | `AVAudioSession.currentRoute` | se avisa que la ruta transcodifica |

## 9. Roadmap

| Hito | Contenido | Gate |
|---|---|---|
| **M0** | spike: `AVPlayer` con FLAC/ALAC desde URL debrid en dispositivo real | matriz de formatos reproducibles |
| **M1** | `Core` de plugins (hecho: manifiesto, streams, ranking, magnet, `DebridLink`) + cliente HTTP + registro de plugins | 47 tests verdes + instalar un manifiesto real |
| **M2** | Real-Debrid (auth, torrents, unrestrict) + reproducción de un magnet cacheado | una pista suena desde RD en el iPhone |
| **M3** | UI Stremio (Descubrir, Buscar, Pista, Plugins, Debrid) + reproductor aprobado | navegar, buscar y reproducir sin tocar código |
| **M4** | plugins de Apple Music, YT Music y Spotify como fuentes | misma cola, otro plugin |

## 10. Distribución y legal

- **Sideload obligatorio**: un cliente de torrents/debrid no pasa App Review (5.2). Se distribuye con Xcode, AltStore o SideStore; eso implica firma de 7 días salvo cuenta de desarrollador.
- La app no aloja contenido ni ejecuta el torrent: pide al debrid del usuario un enlace a contenido que el usuario eligió.
- Sin telemetría. Tokens en Keychain.

## 11. Qué se reutiliza del trabajo anterior

| Pieza | Estado |
|---|---|
| `Core`: `QualityTier`, `QualityLadder`, `TrackIdentity`, `EditionParser`, `ArtistKey`, `IdentityResolver`, `Resolver`, `Override` | **se reutiliza** (identidad para el M4 multi-proveedor) |
| `Core`: `PluginManifest`, `StreamEntry`, `StreamAggregator`, `Magnet`, `DebridLink` | **nuevo, ya implementado y testeado** |
| `Playback` (HAL, hog mode, `EngineOutput`) | **se retira** de la ruta del producto; queda como referencia hasta que haya Xcode |
| App macOS (`Sources/BlobMusic`) | se congela; no es el producto |
| `docs/spikes/hog-mode.md` | histórico; la conclusión (dispositivo float32) ya no aplica a iOS |
