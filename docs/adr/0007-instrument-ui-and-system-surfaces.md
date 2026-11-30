# UI de instrumento y presencia en las superficies del sistema

## Contexto

La primera dirección —editorial, tipo Bandcamp— fue rechazada por el usuario: "muy simple". El problema no era el gusto sino el argumento: la app compite contra Spotify y Apple Music, que ya son bonitas, y sólo puede ganar si el control de calidad por pista es el objeto principal y si la app está presente donde el usuario ya está (teclas multimedia, Spotlight, menú, widget), en vez de encerrarse en su ventana.

## Decisión

La UI es un instrumento de tres columnas (sidebar, contenido, inspector) donde el objeto central es la **matriz de fuentes**, no el artwork, con un *quality spine* por pista para leer la calidad de un álbum entero de un vistazo. El color proviene del artwork y del estado; los materiales son los del sistema (vibrancy en 14–15, `glassEffect` en 26+).

Se integran cinco superficies del sistema en V1: `MenuBarExtra`, `MPNowPlayingInfoCenter`/`MPRemoteCommandCenter`, `CSSearchableIndex`/`NSUserActivity`, `AppIntents` y `WidgetKit`, más tipos de documento y servicios de Finder.

## Consecuencias

- V1 crece: dos targets nuevos (widget e intents) y un `AppModel` que debe publicar estado a cuatro consumidores externos.
- `MPNowPlayingInfoCenter` obliga a una sola fuente de verdad del "ahora suena": `PlaybackController`. Cualquier otro publicador es un bug.
- Se acepta que la app no compile en macOS 14 sin paths de disponibilidad para glass.
- Rechazado: la dirección editorial (no diferenciaba) y la inmersiva tipo Apple Music (escondía el control que justifica la app).
