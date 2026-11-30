# CloudKit privado para State Sync

## Contexto

El estado que debe viajar entre dispositivos es pequeño y personal: cola, historial, playlists locales, Quality Ladder, Overrides y grants de plugins. Un backend propio (Supabase/Firebase) daría portabilidad a Windows/Android, pero añade auth, hosting y un servicio que mantener para un solo usuario.

## Decisión

Se sincroniza con la base privada de CloudKit, detrás de un protocolo `StateStore` para poder cambiarlo sin tocar el dominio. Conflictos: last-writer-wins por registro usando `modifiedAt`; colecciones son aditivas y los borrados usan tombstone. `QueueEntry.orderKey` es un fractional index, así reordenar no reescribe la lista. `SourceRecord`, `TorrentJob` y `Download` no se sincronizan: describen el disco de una máquina.

## Consecuencias

- Sin backend ni auth propios; se hereda el límite de CloudKit y la dependencia de iCloud.
- Los archivos de audio no viajan: el iPhone no tendrá el FLAC hasta que se descargue localmente.
- Migrar a otro backend exige reimplementar `StateStore` y exportar tombstones.
