# Private CloudKit for state sync

## Context

The state that must travel between devices is small and personal: queue, history,
local playlists, Quality Ladder, overrides and plugin grants. A custom backend
(Supabase/Firebase) would offer portability to Windows/Android, but adds auth,
hosting and a service to maintain for a single user.

## Decision

Sync with CloudKit's private database behind a `StateStore` protocol so it can be
replaced without touching the domain. Conflicts: last-writer-wins per record using
`modifiedAt`; collections are additive and deletions use tombstones.
`QueueEntry.orderKey` is a fractional index, so reordering does not rewrite the
list. `SourceRecord`, `TorrentJob` and `Download` do not sync: they describe one
machine's disk.

## Consequences

- No backend and no own auth; CloudKit's limits and the iCloud dependency are
  inherited.
- Audio files do not travel: the iPhone will not have the FLAC until it is
  downloaded locally.
- Migrating to another backend requires reimplementing `StateStore` and exporting
  tombstones.

**Status:** not implemented in V1 (single-machine app).
