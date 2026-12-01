# V1: a macOS app with demo plugins and a self-hosted plugin ecosystem

## Context

The project started as an iOS/tvOS-style aggregator and went through a macOS
prototype, an iOS pivot (ADR 0008) and back. For the first public release the
constraint is different: people must be able to download a working `.app`, play
their own music immediately, and understand how plugins work without cloning the
repository.

## Decision

1. **Platform: macOS 14+**, universal intent, shipped as an ad-hoc signed
   `BlobMusic.app` inside a zip from GitHub Releases. No App Store, no notarization.
2. **A player first.** The local-library plugin scans a folder and serves files
   with HTTP Range, so the app behaves like any desktop player before any external
   service is configured. Playback is AVPlayer over HTTP.
3. **Plugins are remote HTTP servers**, installed by manifest URL. The app executes
   no third-party code and stores no plugin credentials; each plugin owns its
   configuration and keys.
4. **Demo plugins, neutral names.** Everything in `tools/` is labelled "Demo …".
   They are examples of the protocol, not official integrations, and are not
   affiliated with any service. Anyone can publish a plugin and anyone can run it;
   anyone can fork the app.
5. **English by default, Spanish available.** The first launch asks once; the
   choice lives in Settings → General. All source strings are English and the
   Spanish table lives in `Localization.swift`.
6. **A single file-backed quality ladder.** `QualityTier`, `QualityLadder` and the
   deterministic ranking of `StreamCandidate`s are unchanged from the original
   design.
7. **CI/CD is part of the definition of done.** Every push runs build + tests;
   every `v*` tag produces the `.app` zip, a checksum and a GitHub Release.

## Consequences

- Local library is the default happy path; torrents/debrid/peer-to-peer are
  optional demo plugins the user starts themselves.
- The app is not notarized, so the README documents the right-click/open and
  `xattr` paths.
- The demo catalog plugin uses Deezer's public API for metadata because Last.fm
  now requires a Pro subscription for the chart/search methods the earlier
  prototype used.
- The iOS target stays out of the repository until a second client exists.
