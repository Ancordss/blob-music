#!/usr/bin/env python3
"""Plugin de catálogo musical sobre Last.fm.

Solo metadatos: charts, búsqueda de pistas y detalle. No devuelve audio —
de eso se encarga el plugin indexer, que resuelve torrents con el debrid del
usuario. La API key se configura desde Ajustes (llega en X-Blob-Config).

    python3 tools/lastfm-plugin/server.py [puerto]
"""
import base64
import json
import os
import sys
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8790
API = "https://ws.audioscrobbler.com/2.0/"

def load_dotenv():
    """Lee el .env del repo para que los plugins arranquen ya configurados."""
    here = os.path.dirname(os.path.abspath(__file__))
    for candidate in (os.path.join(here, "..", "..", ".env"),
                      os.path.join(os.getcwd(), ".env")):
        if not os.path.exists(candidate):
            continue
        with open(candidate, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                os.environ.setdefault(key.strip(), value.strip())
        break


load_dotenv()

ENV_KEY = os.environ.get("LASTFM_API_KEY", "")
PLACEHOLDER = "2a96cbd8b46e442fc41c2b86b821562f"

MANIFEST = {
    "id": "org.blobmusic.lastfm",
    "version": "1.0.0",
    "name": "Catálogo Last.fm",
    "description": "Descubre canciones y artistas; el audio lo pone el indexer",
    "resources": ["catalog", "meta"],
    "types": ["track"],
    "catalogs": [
        {"type": "track", "id": "chart", "name": "Top mundial"},
        {"type": "track", "id": "search", "name": "Buscar en Last.fm",
         "extra": [{"name": "search", "isRequired": True}]},
    ],
    "idPrefixes": ["lastfm:"],
    "config": [
        {"key": "lastfm_api_key", "label": "Last.fm API key", "secret": True,
         "required": True, "placeholder": "https://www.last.fm/api/account/create"},
    ],
}

_cache = {}


def config_key(headers):
    """La app manda la config del plugin en base64; el env sirve para curl."""
    raw = headers.get("X-Blob-Config")
    if raw:
        try:
            payload = json.loads(base64.b64decode(raw + "===").decode())
            key = (payload or {}).get("lastfm_api_key") or ""
            if key:
                return key.strip()
        except Exception:
            pass
    return ENV_KEY


def api(key, method, **params):
    query = {"method": method, "api_key": key, "format": "json"}
    query.update({k: v for k, v in params.items() if v is not None})
    url = API + "?" + urllib.parse.urlencode(query)
    if url in _cache:
        return _cache[url]
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=8) as response:
        payload = json.load(response)
    _cache[url] = payload
    if len(_cache) > 256:
        _cache.clear()
    return payload


def poster(images):
    if not isinstance(images, list):
        return None
    for size in ("extralarge", "large", "medium", "small"):
        for image in images:
            if image.get("size") == size and image.get("#text"):
                url = image["#text"]
                if PLACEHOLDER in url:
                    return None
                return url
    return None


def encode_id(artist, title):
    raw = "%s|%s" % (artist, title)
    token = base64.urlsafe_b64encode(raw.encode()).decode().rstrip("=")
    return "lastfm:" + token


def as_item(artist, title, images=None):
    return {
        "id": encode_id(artist, title),
        "type": "track",
        "name": title,
        "artist": artist,
        "poster": poster(images),
    }


def chart(key, limit=24):
    payload = api(key, "chart.gettoptracks", limit=limit)
    tracks = (payload.get("tracks") or {}).get("track") or []
    return [as_item((t.get("artist") or {}).get("name") or "?",
                    t.get("name") or "?", t.get("image")) for t in tracks]


def search(key, term, limit=40):
    payload = api(key, "track.search", track=term, limit=limit)
    tracks = (payload.get("results") or {}).get("trackmatches", {}).get("track") or []
    if isinstance(tracks, dict):
        tracks = [tracks]
    return [as_item((t.get("artist") or "?"), t.get("name") or "?", t.get("image"))
            for t in tracks]


def meta(key, raw_id):
    token = raw_id.removeprefix("lastfm:")
    try:
        decoded = base64.urlsafe_b64decode(token + "=" * (-len(token) % 4)).decode()
        artist, title = decoded.split("|", 1)
    except Exception:
        return None
    payload = api(key, "track.getinfo", artist=artist, track=title)
    track = payload.get("track") or {}
    if not track:
        return None
    album = (track.get("album") or {})
    item = as_item((track.get("artist") or {}).get("name") or artist,
                   track.get("name") or title,
                   (album.get("image") if isinstance(album.get("image"), list) else None))
    if track.get("duration"):
        item["durationMs"] = int(track["duration"]) * 1000
    item["album"] = album.get("title")
    return item


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[lastfm] " + fmt % args + "\n")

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
        key = config_key(self.headers)

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if not key:
            # Sin clave no hay catálogo: se dice, no se finge una lista vacía.
            if len(parts) >= 3 and parts[0] == "catalog":
                return self._json({"metas": [], "error": "configura lastfm_api_key"})
            return self._json({"meta": None})

        if len(parts) >= 3 and parts[0] == "catalog" and parts[1] == "track":
            catalog_id = parts[2].removesuffix(".json")
            extra = parts[3].removesuffix(".json") if len(parts) > 3 else ""
            try:
                if catalog_id == "search" or extra.startswith("search="):
                    term = extra.split("=", 1)[1] if "=" in extra else ""
                    if not term.strip():
                        return self._json({"metas": []})
                    return self._json({"metas": search(key, term.strip())})
                return self._json({"metas": chart(key)})
            except Exception as error:
                sys.stderr.write("[lastfm] error: %s\n" % error)
                return self._json({"metas": []})

        if len(parts) >= 3 and parts[0] == "meta":
            raw_id = parts[2].removesuffix(".json")
            try:
                return self._json({"meta": meta(key, raw_id)})
            except Exception as error:
                sys.stderr.write("[lastfm] meta error: %s\n" % error)
                return self._json({"meta": None})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    print(f"plugin lastfm en http://127.0.0.1:{PORT}/manifest.json")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
