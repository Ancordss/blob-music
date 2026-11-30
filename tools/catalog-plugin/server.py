#!/usr/bin/env python3
"""Plugin de catálogo musical sobre la API pública de Deezer.

Descubre canciones reales (charts y búsqueda) con carátula, artista y álbum, y
devuelve el preview oficial de 30 s como fuente reproducible para poder probar
sin debrid ni indexer.

    python3 tools/catalog-plugin/server.py [puerto]
"""
import json
import sys
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8790
API = "https://api.deezer.com"

MANIFEST = {
    "id": "org.blobmusic.catalog",
    "version": "1.0.0",
    "name": "Catálogo Deezer",
    "description": "Descubre canciones, artistas y álbumes",
    "resources": ["catalog", "meta", "stream"],
    "types": ["track"],
    "catalogs": [
        {"type": "track", "id": "chart", "name": "Top mundial"},
        {"type": "track", "id": "search", "name": "Buscar en Deezer",
         "extra": [{"name": "search", "isRequired": True}]},
    ],
    "idPrefixes": ["deezer:"],
}

_cache = {}


def api(path, params=None, timeout=8):
    url = API + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    if url in _cache:
        return _cache[url]
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        payload = json.load(response)
    _cache[url] = payload
    if len(_cache) > 256:
        _cache.clear()
    return payload


def as_item(track):
    album = track.get("album") or {}
    artist = track.get("artist") or {}
    return {
        "id": "deezer:track:%s" % track["id"],
        "type": "track",
        "name": track.get("title") or "?",
        "artist": artist.get("name") or "?",
        "album": album.get("title"),
        "poster": album.get("cover_medium") or album.get("cover_big"),
        "durationMs": int(track.get("duration") or 0) * 1000,
        "_trackId": str(track["id"]),
    }


def chart(limit=24):
    payload = api("/chart/0/tracks", {"limit": limit})
    return [as_item(t) for t in payload.get("data", [])]


def search(term, limit=40):
    payload = api("/search", {"q": term, "limit": limit})
    return [as_item(t) for t in payload.get("data", [])]


def track(track_id):
    try:
        payload = api("/track/%s" % urllib.parse.quote(track_id))
    except Exception:
        return None
    if not payload or payload.get("error"):
        return None
    return as_item(payload)


def streams_for(track_id):
    detail = track(track_id)
    if not detail:
        return []
    # El preview es la única fuente legal que Deezer expone sin cuenta.
    preview_id = api("/track/%s" % track_id).get("preview")
    if not preview_id:
        return []
    return [{
        "url": preview_id,
        "name": "Deezer",
        "title": "Preview 30 s · MP3 128",
        "quality": {"codec": "mp3", "bitrateKbps": 128},
    }]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[catalog] " + fmt % args + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if len(parts) >= 3 and parts[0] == "catalog" and parts[1] == "track":
            catalog_id = parts[2].removesuffix(".json")
            extra = parts[3].removesuffix(".json") if len(parts) > 3 else ""
            try:
                if catalog_id == "search" or extra.startswith("search="):
                    term = extra.split("=", 1)[1] if "=" in extra else ""
                    if not term.strip():
                        return self._json({"metas": []})
                    return self._json({"metas": search(term.strip())})
                return self._json({"metas": chart()})
            except Exception as error:
                sys.stderr.write("[catalog] deezer error: %s\n" % error)
                return self._json({"metas": []})

        if len(parts) >= 3 and parts[0] == "meta":
            track_id = parts[2].removesuffix(".json").removeprefix("deezer:track:")
            item = track(track_id)
            return self._json({"meta": item})

        if len(parts) >= 3 and parts[0] == "stream":
            track_id = parts[2].removesuffix(".json").removeprefix("deezer:track:")
            try:
                return self._json({"streams": streams_for(track_id)})
            except Exception as error:
                sys.stderr.write("[catalog] deezer stream error: %s\n" % error)
                return self._json({"streams": []})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    print(f"plugin catálogo en http://127.0.0.1:{PORT}/manifest.json")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
