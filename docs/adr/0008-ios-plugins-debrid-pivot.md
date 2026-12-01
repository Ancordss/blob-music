# iOS pivot: Stremio-style plugins, debrid as the only source

## Context

The previous design was a macOS app with its own audio engine, local files and
Real-Debrid, arguing for bit-perfect output. The user changed the product:
**Stremio for music**. The target was also iOS, where there is no hog mode, no
disk scanning, and `AVAudioSession` governs audio.

## Decision

1. **Platform: iOS 17+**, distributed by sideload. The macOS client is frozen; it
   is not the product.
2. **The plugin protocol is the product**, not an extra: manifest +
   `catalog`/`meta`/`stream`, shaped like Stremio addons so the existing ecosystem
   is portable.
3. **Debrid is the only playback source** in V1. A stream with `infoHash` is
   resolved with the user's account; one with `url` plays directly.
4. **The bit-perfect promise is dropped.** Audio routing is not controllable on
   iOS; the app reports source quality and the active route (including AirPlay),
   without promising what it cannot deliver.
5. **The quality axis survives**: `QualityTier`, `QualityLadder` and deterministic
   source ranking are untouched; they now order `StreamCandidate`s instead of local
   files.

## Consequences

- All native audio work (HAL, hog mode, rate matching) leaves the product path; it
  remains as reference.
- Track identity is kept because it is required by M4 (Apple Music, YT Music,
  Spotify as plugins).
- No App Store: sideload, 7-day signing, no review sandbox. A torrent/debrid client
  does not pass guideline 5.2.
- Product value becomes aggregation and ranking, not audio purity. The `ui-v3`
  player remains valid; Discover/Plugins/Debrid are new surfaces.

Partially supersedes ADR 0001 (macOS first) and ADR 0007 regarding local library;
the immersive player from 0007 remains.

**Status:** superseded by ADR 0009: V1 ships as a macOS app again, signed ad-hoc
and distributed from GitHub Releases, with local playback and demo plugins.
