# Real-Debrid en vivo, con cache tee a disco

## Contexto

Real-Debrid no tiene catálogo: recibe un magnet y devuelve una URL HTTPS temporal (horas) a un archivo, ya sea porque estaba cacheado o después de descargarlo. Se eligió reproducción en vivo por sobre descarga diferida, pero el stream tiene dos problemas: las URLs expiran y el iPhone no puede reproducir sin red.

## Decisión

La reproducción es live-first: el `CacheTeeServer` sirve rangos al decoder desde un servidor loopback y escribe el mismo flujo a disco. Las URLs nunca se persisten; se re-resuelven en cada `load`. Al completarse la descarga, el archivo entra al inbox local, se mide con `AudioFile` y pasa a ser una Source con tier medido.

## Consecuencias

- Si el torrent no está cacheado, RD tarda; la app no bloquea: baja un escalón de la ladder y avisa cuando esté listo.
- El tee duplica tráfico de disco, aceptado a cambio de offline y de calidad medida.
- Si el contenedor no lo soporta `AudioFileStream`, se espera la descarga completa antes de sonar; el inspector lo informa.
