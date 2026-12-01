# BlobMusic

**Stremio, but for music.** A self-hosted desktop player that aggregates plugins:
each plugin publishes catalogs and playable sources, and the app plays whatever
the plugin hands back as a direct URL — your own files, your debrid account, a
peer-to-peer network, or anything else someone builds.

BlobMusic is audio-only, runs on macOS (Apple Silicon and Intel), and ships with
demo plugins so you can see the whole loop working on a fresh install.

![Home](docs/screenshots/03-home.jpg)

## Why

You already pay for several music services and also keep local files or use a
debrid account. Instead of one more closed catalog, BlobMusic gives you:

- **One library view** over every catalog a plugin exposes (charts, search,
  albums, artists, your local folder).
- **Source choice per track.** The Quality sheet lists every file a plugin can
  serve, with codec/bit depth/size, and lets you switch mid-song.
- **Local playback first.** Point it at a folder and it behaves like any desktop
  player: browse, queue, play, gapless source switching.
- **Plugins, not lock-in.** Anyone can publish a plugin by hosting a manifest.
  Anyone can fork the app and change it.

## Screenshots

| | |
|---|---|
| ![Player](docs/screenshots/04-player.jpg) | ![Sources](docs/screenshots/05-sources.jpg) |
| Player with plugin-provided FLAC | Pick the source for a track |
| ![Search](docs/screenshots/06-search.jpg) | ![First launch](docs/screenshots/01-language.jpg) |
| Search across plugins | First launch: English by default |
| ![Settings](docs/screenshots/07-settings.jpg) | ![Plugins](docs/screenshots/08-plugins.jpg) |
| Language, theme and audio output | Installed demo plugins |

Spanish is available; pick it on first launch or in Settings → General.

## Install (macOS 14+)

Download `BlobMusic-<version>-macos.dmg` from
[Releases](../../releases/latest), or run it end to end:

```sh
curl -L -o /tmp/BlobMusic.dmg \
  https://github.com/Ancordss/blob-music/releases/latest/download/BlobMusic-1.0.0-macos.dmg
hdiutil attach /tmp/BlobMusic.dmg
cp -R "/Volumes/BlobMusic 1.0.0/BlobMusic.app" /Applications/
hdiutil detach "/Volumes/BlobMusic 1.0.0"
xattr -dr com.apple.quarantine /Applications/BlobMusic.app
open /Applications/BlobMusic.app
```

There is also a `BlobMusic-<version>-macos.zip` with the same `.app` if you
prefer not to mount a disk image. `BlobMusic.sha256` covers both files.

The build is signed ad-hoc, not notarized, so Gatekeeper blocks the first launch:
right-click the app → **Open**, or run the `xattr` line above once.

Then start the demo plugins (see below). Without plugins the app has nothing to
show; it is a player, not a catalog.

## The demo plugins

Everything under `tools/` is a **demo plugin**: working examples, not official
integrations and not affiliated with any service. They also exist to prove that
a plugin can be written in any language that speaks HTTP.

| Plugin | Port | What it does |
|---|---|---|
| **Demo Local Library** | 8794 | Scans a folder (`~/Music` by default) and plays the files with range requests. This is the "any desktop player" part. |
| **Demo Catalog** | 8790 | Charts, search, albums and artists from Deezer's public API. Metadata only. |
| **Demo Indexer** | 8791 | Searches torrents and resolves them through your own TorBox account. |
| **Demo Peer Source** | 8792 | Downloads tracks from the Soulseek network through your slskd daemon. |
| **Demo Lyrics** | 8793 | Plain and synced lyrics from lrclib.net. |

```sh
make local-plugin     # 8794 — point it elsewhere with BLOB_MUSIC_DIR=/path
make catalog-plugin   # 8790
make indexer-plugin   # 8791
make peer-plugin      # 8792
make lyrics-plugin    # 8793
```

The app seeds those five URLs on first run. Install any other plugin from
**Settings → Plugins** by pasting its manifest URL.

The local plugin reads tags through [mutagen](https://mutagen.readthedocs.io)
when it is installed (`pip install mutagen`); otherwise it infers
`Artist/Album/NN - Title` from the path and the filename.

> **Local is the default path.** If you only want a player for the music you
> own, run the local plugin and ignore the rest.

## Self-hosted, open plugin ecosystem

BlobMusic is self-hosted by design: the app is a client, plugins are servers you
run. There is no central service and no account.

Nothing stops you from:

- publishing your own plugin somewhere and sharing its manifest URL,
- running someone else's plugin to play your music,
- forking this repository and shipping your own build.

The demo plugins are references, not gatekeepers.

## Legal

BlobMusic does not host, index, or distribute any content. It plays URLs that
plugins return.

- Play content you have the rights to.
- Torrents, debrid services and peer-to-peer networks have their own terms of
  service and may be restricted where you live; you are responsible for how you
  use them.
- The demo plugins talk to public APIs (Deezer metadata, lrclib) and to accounts
  you configure yourself (TorBox, slskd).

## Build from source

Requirements: macOS 14+, Xcode Command Line Tools (Swift 6).

```sh
make test       # Swift Testing suite
make app        # run from source
make bundle     # .app + zip in .build/
```

`make bundle` produces `.build/BlobMusic.app` and
`.build/BlobMusic-1.0.0-macos.zip`, with an ad-hoc signature.

## CI/CD

- `.github/workflows/ci.yml` builds and tests on every push and pull request.
- `.github/workflows/release.yml` runs on tags (`v1.0.0`), builds the `.app`,
  checksums the zip, and publishes it as a GitHub Release.

## How it works

```
┌────────────────────────────┐        HTTP        ┌──────────────────────────┐
│ BlobMusic.app              │ ─────────────────► │ Plugin (any language)    │
│  • Home / Search / Player  │  manifest, catalog │  • manifest.json         │
│  • Quality sheet           │  meta, stream      │  • /catalog/{t}/{id}.json│
│  • Queue, playlists, lyrics│ ◄───────────────── │  • /stream/{t}/{id}.json │
└────────────────────────────┘   JSON + media     └──────────────────────────┘
```

A plugin is an HTTP server with a manifest. It can serve catalogs, metadata and
streams, and the app decides nothing on its own: it shows what plugins return.
See [docs/plugins.md](docs/plugins.md).

## Repository

```
Packages/BlobMusicKit/   Swift package (Core, Playback, Providers, app, CLI)
tools/                   demo plugins (Python, stdlib only)
packaging/               Info.plist template
docs/                    ADRs, screenshots and protocol notes
```

Tests: `swift test --package-path Packages/BlobMusicKit`.
