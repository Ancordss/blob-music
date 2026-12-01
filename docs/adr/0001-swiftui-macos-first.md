# Native SwiftUI for macOS first

## Context

The requirement that Apple Music plays *inside* the app without opening Music.app
is only satisfied by `MusicKit` + `ApplicationMusicPlayer`, which exists only on
Apple platforms and only in-process. The product also promised bit-perfect
playback, which on macOS needs hog mode and sample-rate control — CoreAudio APIs
no cross-platform shell exposes without a fight.

## Decision

The app is a native SwiftUI binary with macOS and iOS targets in the same
project. V1 builds macOS only. The `Core`, `Playback` and `Providers` packages are
SPM modules independent of the UI target, so a future Windows/Linux client does
not force a domain rewrite.

## Consequences

- Windows, Linux and Android are out until a second client exists; there is no
  "one app everywhere" in V1.
- The dependency on the Apple Developer Program and MusicKit entitlements is
  accepted.
- Packages must not import SwiftUI or AppKit, or the domain becomes unmigratable.

**Status:** partially superseded by ADR 0008 (platform pivot) and by V1 in
ADR 0009 (macOS app, no MusicKit).
