# blob-music

A Stremio-like music client: it aggregates plugins that expose catalogs and
sources, and plays whatever the user picks through their own debrid account.

## Language

### Plugins

**Plugin**:
An HTTP server that exposes a manifest and, depending on what it declares,
catalogs, metadata and sources. Installed by pasting its manifest URL.
_Avoid_: addon, extension, module, provider

**Manifest**:
The document declaring a Plugin's identity, the resources it serves (`catalog`,
`meta`, `stream`), the types it understands and the id prefixes it accepts.
_Avoid_: config, descriptor

**Resource**:
One of a Plugin's capabilities: `catalog` (lists), `meta` (detail) or `stream`
(playable sources). A Plugin may serve one, two or all three.
_Avoid_: endpoint, route

**Catalog**:
A list published by a Plugin — charts, new releases, a tag. It is the unit the
Discover tab renders as a row.
_Avoid_: collection, feed, library

**Stream**:
One concrete way of getting the audio for an item, as published by a Plugin: a
direct URL or a torrent `infoHash` with its file index, plus declared quality.
_Avoid_: link, mirror, source (reserved for what the app can play)

**StreamCandidate**:
A Stream already deduplicated, classified and ranked by the app. It is what the
UI shows the user to choose from.
_Avoid_: result, option

### Debrid

**Provider**:
A debrid service the user has an account with: Real-Debrid, AllDebrid,
Premiumize, TorBox. It turns what a Plugin publishes into a playable HTTPS URL.
_Avoid_: debrid, service, account

**Resolve**:
Asking the Provider for a Stream's playable URL. The URL is ephemeral: resolved
at play time and never stored.
_Avoid_: unlock, unrestrict (that is the name of a Real-Debrid call, not the concept)

### Quality and resolution

**Quality Tier**:
The quality level declared by a Stream in comparable numbers — codec, bit depth,
sample rate, bitrate. It is not the Plugin's marketing.
_Avoid_: HD quality, hi-res, premium

**Quality Ladder**:
The global order of Quality Tiers that decides StreamCandidate ranking.
_Avoid_: quality preference, setting

**Measured Tier**:
The Quality Tier obtained by measuring the file or the server response, when
possible. It takes priority over the declared one.
_Avoid_: real quality

**Unknown Quality**:
A Stream without a `quality` block. It is never labelled with an invented format:
it goes last in the ranking and is shown as "no metadata".
_Avoid_: unknown quality, generic

### Identity

**Track Identity**:
The canonical track, independent of Plugin, that groups equivalent Streams. It is
what makes the same song from three plugins a single row.
_Avoid_: song, track

**Edition**:
A variant of a track — `remastered-2011`, `live`, `alt-version`. Part of the Track
Identity.
_Avoid_: version, remaster

**Override**:
A persistent user preference over a Track Identity that pins the preferred
Provider or Plugin.
_Avoid_: pin, favourite

## Resolved ambiguities

- **"provider"** used to mean both music services and debrid. Resolved:
  `Provider` is **only** debrid; music services are `Plugins`.
- **"source"** used to mean both the audio origin and the plugin proposing it.
  Resolved: `Stream` is what the plugin publishes; `StreamCandidate` is what the
  app can play.
- **"library"** was the user's own collection on macOS. On iOS there is no scan:
  `Catalog` is what a plugin publishes and `Library` is only what the user saves
  (favourites, local playlists).

## Example dialogue

> **Dev:** The user searches "Bohemian Rhapsody" and three plugins return nine Streams. What do I show?
> **Expert:** One row per Track Identity. When opened, the StreamCandidates ordered by the Quality Ladder: FLAC 24/96, then ALAC, then AAC. The row says which Plugin each one comes from.
>
> **Dev:** What if the FLAC one is an `infoHash`?
> **Expert:** It is resolved with the user's Provider at play time. If it is not cached, say so and offer the next one; nothing is downloaded in the background.
>
> **Dev:** What if a plugin does not declare `quality`?
> **Expert:** Unknown Quality: last, labelled "no metadata". We never invent a tier.
