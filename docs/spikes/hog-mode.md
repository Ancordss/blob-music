# Hog mode — Mac16,8, macOS 27.2.1

Método: el spike del plan (`App/Sources/Spikes/HogModeSpike.swift` se borra al terminar)
se ejecutó como test temporal de `PlaybackTests` (no hay Xcode ni target `App` en este
entorno), llamando a `AudioDevice.defaultOutputDevice()`, `takeHogMode`, `availableRates`,
`setNominalSampleRate(device, 96_000)`, `deviceStreamFormat` y `releaseHogMode`.

Salida medida (dispositivo de salida por defecto, altavoces internos):

```
rate antes: 48000.0
formato: Bits(bitDepth: 32, sampleRateHz: 48000, isFloat: true, channels: 2)
hog: true
rates: [44100.0, 48000.0, 88200.0, 96000.0]
set 96k: true
rate después: 96000.0        (tras esperar ~500 ms: el cambio es asíncrono)
formato después: Bits(bitDepth: 32, sampleRateHz: 96000, isFloat: true, channels: 2)
release: true
rate restaurado: 48000.0
```

Conclusión: hog mode y el cambio de rate exacto son alcanzables en este Mac. El cambio
de rate **no es síncrono**: `setNominalSampleRate` devuelve `true` antes de que
`nominalSampleRate`/`streamFormat` reflejen el nuevo valor, así que `HALOutput` debe
esperar a que el dispositivo confirme el rate (o leer el rate real tras el arranque)
antes de decidir `isBitPerfect`.

Salvedad: el ASBD del dispositivo es PCM de 32 bits en coma flotante (el mezclador del
sistema), de modo que un archivo entero 24/96 produce veredicto `.converted` salvo que
el dispositivo se abra con formato entero vía HAL. `isBitPerfect` se reporta `false`
cuando eso ocurre; no se declara una ruta que convierte.
