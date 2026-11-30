#!/usr/bin/env python3
"""Plugin de catálogo real sobre Internet Archive (dominio público / CC).

Descubre música de verdad y devuelve URLs de audio reproducibles: FLAC y MP3
servidos por archive.org. No necesita debrid.

    python3 tools/archive-plugin/server.py [puerto]
"""
import json
import sys
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8789
SEARCH = "https://archive.org/advancedsearch.php"
META = "https://archive.org/metadata/"

MANIFEST = {
    "id": "org.blobmusic.archive",
    "version": "1.0.0",
    "name": "Internet Archive",
    "description": "Música de dominio público y Creative Commons",
    "resources": ["catalog", "meta", "stream"],
    "types": ["track"],
    "catalogs": [
        {"type": "track", "id": "popular", "name": "Archivo: populares"},
        {"type": "track", "id": "search", "name": "Archivo: buscar",
         "extra": [{"name": "search", "isRequired": True}]},
    ],
    "idPrefixes": ["archive:"],
}

_cache = {}


def fetch_json(url, timeout=8):
    if url in _cache:
        return _cache[url]
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        payload = json.load(response)
    _cache[url] = payload
    if len(_cache) > 128:
        _cache.clear()
    return payload


def as_text(value, fallback=""):
    """Internet Archive devuelve `creator`/`title` como string o lista."""
    if isinstance(value, list):
        joined = ", ".join(str(v) for v in value if v)
        return joined or fallback
    if value is None:
        return fallback
    return str(value)


def search_items(query, rows=24):
    params = [
        ("q", query),
        ("fl[]", "identifier"), ("fl[]", "title"), ("fl[]", "creator"),
        ("rows", str(rows)), ("page", "1"), ("output", "json"),
        ("sort[]", "downloads desc"),
    ]
    url = SEARCH + "?" + urllib.parse.urlencode(params)
    try:
        payload = fetch_json(url)
    except Exception as error:  # red caída: catálogo vacío, no 500
        sys.stderr.write(f"[archive] search failed: {error}\n")
        return []
    docs = (payload.get("response") or {}).get("docs") or []
    return [{
        "id": "archive:" + as_text(doc.get("identifier")),
        "type": "track",
        "name": as_text(doc.get("title"), as_text(doc.get("identifier"))),
        "artist": as_text(doc.get("creator"), "Internet Archive"),
        "_identifier": as_text(doc.get("identifier")),
    } for doc in docs if doc.get("identifier")]


def audio_streams(identifier):
    try:
        payload = fetch_json(META + urllib.parse.quote(identifier))
    except Exception as error:
        sys.stderr.write(f"[archive] meta failed: {error}\n")
        return []

    streams = []
    for item in payload.get("files", []):
        fmt = (item.get("format") or "").lower()
        name = item.get("name") or ""
        if not name:
            continue
        quality = None
        if "flac" in fmt:
            quality = {"codec": "flac", "bitDepth": 24 if "24bit" in fmt else 16}
        elif "mp3" in fmt:
            bitrate = 128
            if "320" in fmt or "vbr" in fmt:
                bitrate = 320
            quality = {"codec": "mp3", "bitrateKbps": bitrate}
        if quality is None:
            continue

        try:
            seconds = float(item.get("length") or 0)
        except ValueError:
            seconds = 0
        if seconds:
            quality["durationSeconds"] = seconds

        streams.append({
            "url": "https://archive.org/download/"
                   + urllib.parse.quote(identifier) + "/" + urllib.parse.quote(name),
            "name": "Archive",
            "title": (fmt.title() or "audio") + " · " + name.rsplit("/", 1)[-1],
            "quality": quality,
        })

    streams.sort(key=lambda s: 0 if s["quality"]["codec"] == "flac" else 1)
    return streams[:4]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[archive] " + fmt % args + "\n")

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

            if catalog_id == "search" or extra.startswith("search="):
                term = extra.split("=", 1)[1] if "=" in extra else ""
                term = term.strip()
                if not term:
                    return self._json({"metas": []})
                quoted = term.replace('"', "")
                query = ('mediatype:audio AND (title:"%s" OR creator:"%s")' % (quoted, quoted))
                return self._json({"metas": search_items(query, rows=40)})

            return self._json({"metas": search_items(
                "mediatype:audio AND collection:(audio_music OR etree)", rows=24)})

        if len(parts) >= 3 and parts[0] == "meta":
            identifier = parts[2].removesuffix(".json").removeprefix("archive:")
            items = search_items(f"identifier:{identifier}", rows=1)
            return self._json({"meta": items[0] if items else None})

        if len(parts) >= 3 and parts[0] == "stream":
            identifier = parts[2].removesuffix(".json").removeprefix("archive:")
            return self._json({"streams": audio_streams(identifier)})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    print(f"plugin archive en http://127.0.0.1:{PORT}/manifest.json")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
