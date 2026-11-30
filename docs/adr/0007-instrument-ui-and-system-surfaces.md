# Reproductor inmersivo con vidrio y presencia en el sistema

## Contexto

Dos direcciones fueron rechazadas: la editorial tipo Bandcamp ("muy simple") y la de instrumento con matriz de fuentes y tarjetas. La referencia aceptada es un reproductor móvil inmersivo: portada grande sobre fondo difuminado del propio artwork, tipografía centrada, waveform scrubbable, controles grandes y píldoras de vidrio. La app compite contra Spotify y Apple Music, así que el valor no puede estar en la densidad de una tabla: está en la inmersión y en que la app viva donde el usuario ya está.

## Decisión

La ventana **es** el reproductor: fondo derivado del artwork difuminado, una superficie por vez (Portada / Letra / Cola), rail de 64 pt, waveform de 96 barras y dock de vidrio. El control de calidad —el diferencial del producto— se mueve a una **hoja** que baja desde el chip de calidad, sin competir con la portada. El color sale del artwork; los materiales son los del sistema (`ultraThinMaterial` en 14–15, `glassEffect` en 26+).

Se integran cinco superficies del sistema en V1: `MenuBarExtra`, `MPNowPlayingInfoCenter`/`MPRemoteCommandCenter`, `CSSearchableIndex`/`NSUserActivity`, `AppIntents` y `WidgetKit`, más tipos de documento y servicios de Finder.

## Consecuencias

- V1 crece: dos targets nuevos (widget e intents) y un `AppModel` que debe publicar estado a cuatro consumidores externos.
- `MPNowPlayingInfoCenter` obliga a una sola fuente de verdad del "ahora suena": `PlaybackController`. Cualquier otro publicador es un bug.
- Se acepta que la app no compile en macOS 14 sin paths de disponibilidad para glass.
- Rechazadas: la editorial (no diferenciaba) y la de instrumento con matriz (demasiado densa para el gusto del usuario). El control de calidad se conserva, pero en una hoja, no en la superficie principal.
