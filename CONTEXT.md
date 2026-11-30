# blob-music

Agregador de música: una sola app y una sola cola de reproducción sobre varios servicios de música y fuentes propias de audio.

## Language

### Providers y audio

**Provider**:
Servicio externo del que sale metadata o audio — Spotify, Apple Music, YT Music, Real-Debrid, biblioteca local. Un Provider aporta Sources, no canciones.
_Avoid_: plataforma, app, servicio, tienda

**Source**:
Una forma concreta y reproducible de obtener el audio de una pista en un Provider, con su formato y calidad declarados.
_Avoid_: stream, link, mirror, versión, archivo

**Track Identity**:
La pista canónica, independiente de Provider, que agrupa las Sources equivalentes de todos los Providers.
_Avoid_: canción, tema, track (úsalos solo para el nombre visible, nunca para la identidad)

**Edition**:
La variante de una pista — `remastered-2011`, `live`, `alt-version`. Forma parte de la Track Identity: un remaster y un live no son la misma pista.
_Avoid_: versión (ambigua), remaster (es solo una Edition)

**IdentityLink**:
La afirmación de que dos Track Identities son la misma pista, confirmada por el usuario. Redirige las resoluciones hacia la canónica sin borrar la otra.
_Avoid_: merge, duplicado, alias

### Reproducción

**Transport**:
La ruta técnica por la que el audio de una Source llega a los parlantes. Tiene tres modos: nativo (audio DRM-free en el motor propio), puente (SDK con DRM en proceso o en un webview embebido) y delegado (se lanza otro reproductor o se controla un dispositivo remoto).
_Avoid_: player, engine, backend, reproductor

**Transport Capabilities**:
El conjunto de operaciones que un Transport soporta de verdad — seek, volumen, EQ, gapless, crossfade, control de sample rate, elección de calidad. Difieren entre Transports y la UI no puede asumirlas.
_Avoid_: features, soporte, opciones

**Resolution**:
Elegir, para una Track Identity y una Quality Ladder, la Source y el Transport con los que se va a reproducir. Es una función pura: sin red, sin reloj, sin disco.
_Avoid_: matching, lookup, búsqueda (la búsqueda es sobre Providers, no sobre resolución)

**Candidate**:
Una Source ya filtrada por disponibilidad y anotada con las Transport Capabilities del Transport que la reproduciría. Es la salida de una Resolution.
_Avoid_: resultado, opción, match

**Quality Tier**:
El nivel de calidad de una Source, en números comparables — codec, bit depth, sample rate, bitrate. No es el marketing del Provider.
_Avoid_: calidad HD, hi-res, premium

**Measured Tier**:
El Quality Tier obtenido midiendo el archivo, no leyendo la metadata del Provider. Es el único tier que se muestra como certeza.
_Avoid_: calidad real, calidad efectiva

**Quality Ladder**:
El orden global de Quality Tiers que decide qué Source gana una Resolution.
_Avoid_: preferencia de calidad, setting

**Override**:
Preferencia persistente sobre una Track Identity que ancla su Resolution a un Provider y, opcionalmente, a una Source concreta.
_Avoid_: pin, favorito

**Bit-perfect**:
Reproducción sin DSP ni resampleo: los samples del archivo llegan al dispositivo sin transformación. Cualquier EQ, crossfade, normalización o conversión de sample rate lo rompe, y el modo es explícito y visible.
_Avoid_: lossless (describe la Source, no la ruta de reproducción)

### Catálogo y biblioteca

**Catalog**:
El universo consultable de un Provider. Se consulta en vivo; nunca se espeja ni se almacena completo.
_Avoid_: biblioteca, base de datos

**Library**:
El conjunto de pistas, álbumes y playlists que el usuario ha marcado como suyos en cualquier Provider, más sus archivos locales. Es lo único que se sincroniza.
_Avoid_: catálogo, colección

**Indexer**:
Fuente de búsqueda de torrents que alimenta a Real-Debrid con magnets. Sin Indexer, Real-Debrid solo puede resolver hashes que ya conoces.
_Avoid_: buscador, tracker

**Library Sync**:
El proceso de traer metadata de la Library desde los Providers hacia la base local. Va en una dirección: Provider → app.
_Avoid_: sincronización (ambigua)

**State Sync**:
El proceso de replicar entre dispositivos el estado propio de la app: playlists locales, cola, historial, Quality Ladder y mapeos de Track Identity confirmados. Nunca incluye audio.
_Avoid_: sincronización (ambigua)

### Plugins

**Plugin**:
Extensión que aporta capacidades a la app — buscar en un catálogo, sincronizar una biblioteca, resolver una Source, autenticarse. Nunca reproduce audio.
_Avoid_: addon, extensión, módulo

**Grant**:
El permiso explícito que el usuario otorga a un Plugin: hosts de red permitidos, carpeta de disco, credenciales a las que puede pedir acceso.
_Avoid_: permiso (genérico), scope

**Declarative Provider**:
Un Plugin sin código: un manifiesto JSON con endpoint, query y mapeo de campos.
_Avoid_: plugin simple, config

**Script Provider**:
Un Plugin que ejecuta lógica en un proceso hijo con JSON-RPC por stdio. No tiene red propia: pide al host.
_Avoid_: plugin nativo, plugin compiled

## Flagged ambiguities

- **"sincronizar catálogos"** se usaba para dos cosas distintas: traer la biblioteca del usuario y espejar el catálogo completo de cada servicio. Resuelto: solo la Library se sincroniza (Library Sync); el Catalog se consulta en vivo; entre dispositivos se replica solo State Sync.

## Example dialogue

> **Dev:** El usuario busca "Bohemian Rhapsody" y hay siete hits. ¿Cuál reproduzco?
> **Experta:** Son siete Sources de la misma Track Identity. Aplica la Quality Ladder y resuelve: FLAC local, luego RD, luego el puente de Apple. La UI muestra una fila con siete Candidates, no siete canciones.
>
> **Dev:** ¿Y si elige Spotify?
> **Experta:** Es un Transport puente. Suena aquí, pero sin EQ ni gapless — Transport Capabilities distintas, y la UI tiene que deshabilitar lo que no existe.
>
> **Dev:** ¿Y si el usuario agrega un servicio que no conocíamos?
> **Experta:** Instala un Plugin, le otorga un Grant con los hosts y credenciales que necesita, y ese Provider entra al mismo Resolver. Si el Plugin crashea, la app no se entera más allá de un banner.
>
> **Dev:** ¿Por qué Apple dice AAC si pedí lossless?
> **Experta:** Porque su Transport no tiene `qualityControl` y el sistema decidió el tier. Se muestra el Measured Tier con asterisco, nunca el prometido.
