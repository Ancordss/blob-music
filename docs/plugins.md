# Plugin protocol

A plugin is an HTTP server. The app talks to it over plain HTTP, on localhost or
anywhere else; there is no shared library, no registration and no account. You
publish a plugin by publishing a manifest URL.

## Manifest

```
GET /manifest.json
```

```json
{
  "id": "org.example.myplugin",
  "version": "1.0.0",
  "name": "My Plugin",
  "description": "What it adds to the app.",
  "resources": ["catalog", "meta", "stream"],
  "types": ["track", "album", "artist"],
  "catalogs": [
    {"type": "track", "id": "chart", "name": "Top tracks"},
    {"type": "track", "id": "search", "name": "Search tracks",
     "extra": [{"name": "search", "isRequired": true}]}
  ],
  "idPrefixes": ["example:"]
}
```

| Field | Meaning |
|---|---|
| `id` | Stable identifier. The app keys installed plugins by it. |
| `resources` | Which endpoints the plugin serves: `catalog`, `meta`, `stream`. |
| `types` | Item types it understands (`track`, `album`, `artist`). |
| `catalogs` | Lists the app may show as shelves. A catalog whose `extra` declares `search` is used for search. |
| `idPrefixes` | Item-id prefixes this plugin accepts. Omit it to receive every id. |

## Endpoints

```
GET /catalog/{type}/{catalogId}.json                   -> {"metas": [item, ...]}
GET /catalog/{type}/{catalogId}/{extra}={value}.json  -> {"metas": [...]}
GET /meta/{type}/{itemId}.json                        -> {"meta": item}
GET /stream/{type}/{itemId}.json                      -> {"streams": [entry, ...]}
GET /lyrics/{type}/{itemId}.json                      -> {"plain": "...", "synced": "..."}
```

The `{extra}` segment comes from the catalog's `extra` entry: the app sends
`/catalog/track/genre/genre=rock.json` for a catalog declaring `genre`.

## Items

```json
{
  "id": "example:track:42",
  "type": "track",
  "name": "Track title",
  "artist": "Artist",
  "album": "Album",
  "poster": "https://…/cover.jpg",
  "durationMs": 214000
}
```

`id` is opaque to the app. Whatever context a plugin needs must travel inside it
(ids, base64, whatever), because the app only echoes it back.

## Streams

```json
{
  "streams": [
    {
      "url": "https://…/file.flac",
      "name": "Local Library",
      "title": "local file · 02 - Creep.flac",
      "behaviorHints": {"filename": "02 - Creep.flac"},
      "quality": {"codec": "flac", "bitDepth": 24, "sampleRateHz": 96000,
                  "sizeBytes": 89610174}
    }
  ]
}
```

- `url` or `infoHash` + `fileIdx` (torrents), never both.
- `quality.codec` is required when `quality` is present; `bitDepth`,
  `sampleRateHz`, `bitrateKbps` and `sizeBytes` are optional.
- The app never stores URLs: they are resolved at play time. Debrid links keep
  their token in the query string and are treated as secrets.
- Streams may be served progressively while a download continues; returning a
  URL before the file is complete is fine as long as the endpoint blocks or
  streams.

## Demo plugins as references

| Plugin | Shows how to |
|---|---|
| `tools/local-plugin` | Serve files from disk with HTTP Range, parse tags. |
| `tools/catalog-plugin` | Paginate a public metadata API and encode navigation state in ids. |
| `tools/indexer-plugin` | Resolve a torrent through a debrid provider. |
| `tools/peer-plugin` | Drive an external daemon (slskd) and expose live downloads. |
| `tools/lyrics-plugin` | Serve a small `lyrics` resource. |

Run any of them with `python3 tools/<plugin>/server.py <port>` and install
`http://127.0.0.1:<port>/manifest.json`.
