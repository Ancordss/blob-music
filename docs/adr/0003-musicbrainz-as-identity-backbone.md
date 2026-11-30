# MusicBrainz como eje de identidad

## Contexto

Para ofrecer "la misma canción desde cuatro fuentes" hay que decidir cuándo dos resultados son la misma pista. El identificador natural es ISRC, pero no está disponible de forma consistente: Apple Music lo expone, la Web API de Spotify no lo devuelve, y YouTube Music no tiene identificador estable. Sin un puente externo, el matching entre Spotify y Apple degenera en fuzzy sobre título y duración.

## Decisión

MusicBrainz es la columna vertebral: cada `TrackIdentity` obtiene un `mbid` de recording cuando se puede resolver por ISRC o por `(artista, título base, duración)`. Las claves débiles (fuzzy, score < 0.6) nunca fusionan identidades: crean una nueva y una propuesta de mapeo que el usuario confirma. Las ediciones (`remaster`, `live`, `acoustic`, `deluxe`) se parsean y producen identidades distintas; un remaster no es "la misma pista" a efectos de calidad.

## Consecuencias

- Se asume una dependencia externa con rate limit (1 req/s) y cache local de 30 días.
- Hay lanzamientos recientes que MusicBrainz todavía no tiene: quedan como identidad local sin `mbid` hasta que aparezcan.
- Un `IdentityLink` confirmado por el usuario es el único mecanismo que une dos identidades; es reversible y se sincroniza.
