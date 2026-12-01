# Immersive player with glass, and presence in the system

## Context

Two directions were rejected: the editorial Bandcamp-like one ("too simple") and
the instrument one with a source matrix and cards. The accepted reference is an
immersive mobile player: large cover over a blurred version of the artwork,
centered typography, scrubbable waveform, big controls and glass pills. The app
competes with Spotify and Apple Music, so the value cannot be table density: it is
immersion and living where the user already is.

## Decision

The window **is** the player: artwork-derived blurred backdrop, one surface at a
time (Cover / Lyrics / Queue), 64 pt rail, 96-bar waveform and a glass dock. The
quality control — the product's differentiator — moves to a **sheet** that slides
from the quality chip, without competing with the cover. Color comes from the
artwork; materials are system ones (`ultraThinMaterial` on 14–15, `glassEffect`
on 26+).

Five system surfaces are integrated in V1: `MenuBarExtra`,
`MPNowPlayingInfoCenter`/`MPRemoteCommandCenter`, `CSSearchableIndex`/
`NSUserActivity`, `AppIntents` and `WidgetKit`, plus document types and Finder
services.

## Consequences

- V1 grows: two new targets (widget and intents) and an `AppModel` that must
  publish state to four external consumers.
- `MPNowPlayingInfoCenter` forces a single source of truth for "now playing":
  `PlaybackController`. Any other publisher is a bug.
- The app is accepted not compiling on macOS 14 without availability paths for
  glass.
- Rejected: the editorial layout (no differentiation) and the instrument layout
  with a matrix (too dense for the user's taste). The quality control survives,
  but in a sheet, not on the main surface.

**Status:** the player layout survives in V1; the macOS system surfaces are not
shipped.
