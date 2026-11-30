# Adopción de iOS con plugins estilo Stremio y debrid como única fuente

## Contexto

El diseño anterior era una app macOS con motor de audio propio, archivos locales y Real-Debrid, cuyo argumento era el bit-perfect. El usuario decidió cambiar el producto: **Stremio para música**. Además está construyendo para iOS, donde no hay hog mode, no hay escaneo de disco y el audio lo gobierna `AVAudioSession`.

## Decisión

1. **Plataforma: iOS 17+**, distribuida por sideload. El cliente macOS se congela; no es el producto.
2. **El protocolo de plugins es el producto**, no un extra: manifiesto + `catalog`/`meta`/`stream`, con la forma de los addons de Stremio para que el ecosistema existente sea portable.
3. **Debrid es la única fuente de reproducción** en V1. Un stream con `infoHash` se resuelve con la cuenta del usuario; uno con `url` se reproduce directo.
4. **Se elimina la promesa de bit-perfect.** En iOS la ruta de audio no es controlable; la app informa la calidad de la fuente y la ruta activa (incluido AirPlay), sin prometer nada que no puede cumplir.
5. **El eje de calidad se mantiene**: `QualityTier`, `QualityLadder` y el ranking determinista de fuentes pasan intactos; ahora ordenan `StreamCandidate`s en lugar de archivos locales.

## Consecuencias

- Todo el trabajo de audio nativo (HAL, hog mode, rate matching) sale de la ruta del producto; queda como referencia.
- La identidad de pista se conserva porque es requisito del M4 (Apple Music, YT Music, Spotify como plugins).
- Sin App Store: sideload, firma de 7 días y sin sandbox de revisión. Un cliente de torrents/debrid no pasa la guía 5.2.
- El valor del producto pasa a ser la agregación y el ranking, no la pureza de audio. La UI de `ui-v3` sigue siendo válida para el reproductor; Descubrir/Plugins/Debrid son superficies nuevas.

Supersede parcialmente el ADR 0001 (macOS primero) y el 0007 en lo relativo a biblioteca local; el reproductor inmersivo del 0007 sigue vigente.
