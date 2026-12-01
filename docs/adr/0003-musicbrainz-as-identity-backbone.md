# MusicBrainz as the identity backbone

## Context

To offer "the same song from four sources" the app must decide when two results
are the same track. The natural identifier is ISRC, but it is not consistently
available: Apple Music exposes it, Spotify's Web API does not return it, and
YouTube Music has no stable id. Without an external bridge, matching between
Spotify and Apple degenerates into fuzzy matching on title and duration.

## Decision

MusicBrainz is the backbone: every `TrackIdentity` gets a recording `mbid` when
it can be resolved by ISRC or by `(artist, base title, duration)`. Weak keys
(fuzzy, score < 0.6) never merge identities: they create a new one and a mapping
proposal the user confirms. Editions (`remaster`, `live`, `acoustic`, `deluxe`)
are parsed and produce distinct identities; a remaster is not "the same track"
for quality purposes.

## Consequences

- An external dependency with a rate limit (1 req/s) and a 30-day local cache is
  accepted.
- Recent releases MusicBrainz does not have yet stay as local identities without
  an `mbid` until they appear.
- A user-confirmed `IdentityLink` is the only mechanism that joins two
  identities; it is reversible and syncs.

**Status:** historical; V1 groups by plugin-provided ids and does not call
MusicBrainz.
