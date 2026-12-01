# Live Real-Debrid with a disk cache tee

## Context

Real-Debrid has no catalog: it takes a magnet and returns a temporary HTTPS URL
(hours) to a file, either because it was cached or after downloading it. Live
playback was chosen over deferred downloads, but the stream has two problems: URLs
expire, and the iPhone cannot play without a network.

## Decision

Playback is live-first: the `CacheTeeServer` serves ranges to the decoder from a
loopback server and writes the same stream to disk. URLs are never persisted; they
are re-resolved on every `load`. Once the download completes, the file enters the
local inbox, is measured with `AudioFile`, and becomes a Source with a measured
tier.

## Consequences

- If the torrent is not cached, RD is slow; the app does not block: it steps down
  the ladder and notifies when ready.
- The tee doubles disk traffic, accepted in exchange for offline playback and
  measured quality.
- If the container is not supported by `AudioFileStream`, playback waits for the
  full download; the inspector says so.

**Status:** historical. V1 resolves debrid streams at play time and does not tee
to disk.
