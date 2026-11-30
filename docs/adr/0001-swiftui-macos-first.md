# SwiftUI nativo para macOS primero

## Contexto

El requisito de que Apple Music suene *dentro* de la app sin abrir Music.app solo lo cumple `MusicKit` + `ApplicationMusicPlayer`, que existe únicamente en plataformas Apple y únicamente en proceso nativo. Además, el producto promete reproducción bit-perfect, que en macOS exige hog mode y control del sample rate del dispositivo — APIs de CoreAudio que ningún shell multiplataforma expone sin pelear.

## Decisión

La app es un binario SwiftUI nativo con targets macOS e iOS en el mismo proyecto. V1 construye solo macOS. Los paquetes `Core`, `Playback`, `Providers`, `Plugins` y `Sync` son SPM independientes del target de UI, así que un cliente Windows/Linux futuro no obliga a reescribir el dominio.

## Consecuencias

- Windows, Linux y Android quedan fuera hasta que exista un segundo cliente; no habrá "una sola app en todo" en V1.
- Se acepta la dependencia de Apple Developer Program y de los entitlements de MusicKit.
- Los paquetes no deben importar SwiftUI ni AppKit, o el dominio se vuelve inmigrable.
