#!/usr/bin/env python3
"""Plugin de letras.

Publica el recurso `lyrics` del protocolo: la app pide
`/lyrics/track/<id>.json` y recibe letra normal y sincronizada (LRC).

Fuente: lrclib.net (pública, sin clave). Cachea en memoria.

    python3 tools/lyrics-plugin/server.py [puerto]
"""
import base64
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8793
UA = {"User-Agent": "blobmusic/0.1 (https://github.com/slskd)"}

MANIFEST = {
    "id": "org.blobmusic.demo.lyrics",
    "version": "1.0.0",
    "name": "Demo Lyrics",
    "description": "Plain and synced lyrics from lrclib.net.",
    "resources": ["lyrics"],
    "types": ["track"],
    "idPrefixes": ["lastfm:"],
    "configUrl": "/",
}

_cache = {}


def decode_track(raw):
    token = raw.removeprefix("lastfm:")
    try:
        artist, title = base64.urlsafe_b64decode(
            token + "=" * (-len(token) % 4)).decode().split("|", 1)
        return artist.strip(), title.strip()
    except Exception:
        return None, None


def http_json(url, timeout=8):
    request = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def lyrics_for(artist, title):
    key = (artist.lower(), title.lower())
    if key in _cache:
        return _cache[key]

    payload = None
    try:
        payload = http_json("https://lrclib.net/api/get?" + urllib.parse.urlencode(
            {"artist_name": artist, "track_name": title}))
    except urllib.error.HTTPError as error:
        if error.code != 404:
            sys.stderr.write("[lyrics] get: %s\n" % error)
    except Exception as error:
        sys.stderr.write("[lyrics] get: %s\n" % error)

    if not payload or not (payload.get("syncedLyrics") or payload.get("plainLyrics")):
        try:
            results = http_json("https://lrclib.net/api/search?" + urllib.parse.urlencode(
                {"artist_name": artist, "track_name": title}))
            for item in results or []:
                if item.get("syncedLyrics") or item.get("plainLyrics"):
                    payload = item
                    break
        except Exception as error:
            sys.stderr.write("[lyrics] search: %s\n" % error)

    result = None
    if payload:
        result = {
            "plain": payload.get("plainLyrics"),
            "synced": payload.get("syncedLyrics"),
            "source": "lrclib",
        }
    _cache[key] = result
    if len(_cache) > 500:
        _cache.clear()
    return result


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[lyrics] " + fmt % args + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _html(self, page):
        body = page.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if path in ("/", "/index.html"):
            return self._html("""<!doctype html><meta charset="utf-8">
<title>Letras</title><style>
body{margin:0;font:14px/1.6 -apple-system,sans-serif;background:#0f1618;color:#e6f0ee;
     display:grid;place-items:center;min-height:100vh}
div{max-width:460px;padding:24px;border:1px solid #2b3a3d;border-radius:14px}
p{color:#8fa6a2;font-size:12px;margin:8px 0 0}
</style><div><b>Letras</b><p>No requiere configuración. Usa lrclib.net y cachea en memoria.</p></div>""")

        if len(parts) >= 3 and parts[0] == "lyrics":
            raw_id = parts[2].removesuffix(".json")
            artist, title = decode_track(raw_id)
            if not title:
                return self._json({"lyrics": None})
            try:
                return self._json({"lyrics": lyrics_for(artist, title)})
            except Exception as error:
                sys.stderr.write("[lyrics] error: %s\n" % error)
                return self._json({"lyrics": None})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    print(f"plugin letras en http://127.0.0.1:{PORT}/manifest.json")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
