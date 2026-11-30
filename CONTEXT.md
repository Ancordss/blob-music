# blob-music

Cliente de música tipo Stremio: agrega plugins que exponen catálogos y fuentes, y reproduce lo que el usuario elige a través de su cuenta debrid.

## Language

### Plugins

**Plugin**:
Servidor HTTP que expone un manifiesto y, según lo declare, catálogos, metadatos y fuentes. Se instala pegando la URL de su manifiesto.
_Avoid_: addon, extensión, módulo, proveedor

**Manifest**:
El documento que declara la identidad de un Plugin, los recursos que sirve (`catalog`, `meta`, `stream`), los tipos que entiende y los prefijos de id que acepta.
_Avoid_: config, descriptor

**Resource**:
Una de las capacidades de un Plugin: `catalog` (listas), `meta` (detalle) o `stream` (fuentes reproducibles). Un Plugin puede servir una, dos o las tres.
_Avoid_: endpoint, ruta

**Catalog**:
Una lista publicada por un Plugin — tendencias, nuevos lanzamientos, una etiqueta. Es la unidad que la pestaña Descubrir muestra como fila.
_Avoid_: colección, feed, biblioteca

**Stream**:
Una forma concreta de obtener el audio de un item, tal como la publica un Plugin: una URL directa o un `infoHash` de torrent con su índice de archivo, más la calidad declarada.
_Avoid_: link, mirror, fuente (reservado para lo que la app puede reproducir)

**StreamCandidate**:
Un Stream ya deduplicado, clasificado y ordenado por la app. Es lo que la UI muestra al usuario para elegir.
_Avoid_: resultado, opción

### Debrid

**Provider**:
Servicio debrid con el que el usuario tiene cuenta: Real-Debrid, AllDebrid, Premiumize, TorBox. Convierte lo que un Plugin publica en una URL HTTPS reproducible.
_Avoid_: debrid, servicio, cuenta

**Resolve**:
Pedir al Provider la URL reproducible de un Stream. La URL es efímera: se resuelve en el momento de reproducir y nunca se guarda.
_Avoid_: desbloquear, unrestrict (es el nombre de una llamada de Real-Debrid, no el concepto)

### Calidad y resolución

**Quality Tier**:
El nivel de calidad declarado por un Stream en números comparables — codec, bit depth, sample rate, bitrate. No es marketing del Plugin.
_Avoid_: calidad HD, hi-res, premium

**Quality Ladder**:
El orden global de Quality Tiers que decide el ranking de StreamCandidates.
_Avoid_: preferencia de calidad, setting

**Measured Tier**:
El Quality Tier obtenido midiendo el archivo o la respuesta del servidor, cuando se puede. Tiene prioridad sobre el declarado.
_Avoid_: calidad real

**Unknown Quality**:
Un Stream sin bloque `quality`. Nunca se etiqueta con un formato inventado: va al final del ranking y se muestra como "sin metadatos".
_Avoid_: calidad desconocida, genérico

### Identidad

**Track Identity**:
La pista canónica, independiente de Plugin, que agrupa los Streams equivalentes. Necesaria para que la misma canción de tres plugins sea una sola fila.
_Avoid_: canción, track

**Edition**:
La variante de una pista — `remastered-2011`, `live`, `alt-version`. Forma parte de la Track Identity.
_Avoid_: versión, remaster

**Override**:
Preferencia persistente del usuario sobre una Track Identity que fija el Provider o el Plugin preferido.
_Avoid_: pin, favorito

## Ambigüedades resueltas

- **"proveedor"** se usaba para servicios de música y para debrid. Resuelto: `Provider` es **solo** debrid; los servicios de música son `Plugins`.
- **"fuente"** se usaba para el origen del audio y para el plugin que lo propone. Resuelto: `Stream` es lo que publica el plugin; `StreamCandidate` es lo que la app puede reproducir.
- **"biblioteca"** era la colección propia del usuario en macOS. En iOS no hay escaneo: `Catalog` es lo que publica un plugin y `Biblioteca` es solo lo que el usuario guarda (favoritos, playlists locales).

## Example dialogue

> **Dev:** El usuario busca "Bohemian Rhapsody" y tres plugins devuelven nueve Streams. ¿Qué muestro?
> **Experta:** Una sola fila por Track Identity. Al abrirla, los StreamCandidates ordenados por Quality Ladder: FLAC 24/96, luego ALAC, luego AAC. La fila dice de qué Plugin viene cada uno.
>
> **Dev:** ¿Y si el de FLAC es un `infoHash`?
> **Experta:** Se resuelve con el Provider del usuario en el momento de darle play. Si no está cacheado, se dice y se ofrece el siguiente; no se descarga nada por detrás.
>
> **Dev:** ¿Y si un plugin no declara `quality`?
> **Experta:** Unknown Quality: al final, etiquetado "sin metadatos". Nunca inventamos un tier.
