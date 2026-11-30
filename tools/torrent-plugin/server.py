#!/usr/bin/env python3
"""Plugin de torrents (estilo Torrentio) para blob-music.

Devuelve fuentes con `infoHash` que la app resuelve con TorBox, más una fuente
directa para poder probar sin debrid.

    python3 tools/torrent-plugin/server.py [puerto]
"""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8788

# Sintel (Blender Foundation) es un torrent de dominio público, útil para
# verificar el flujo completo sin tocar contenido con derechos.
SINTEL_HASH = "08ada5a7a6183aae1e09d831df6748d566095a10"
DEMO_AUDIO = "http://127.0.0.1:8787/audio/demo.wav"

MANIFEST = {
    "id": "org.blobmusic.torrents",
    "version": "1.0.0",
    "name": "Torrents (demo)",
    "description": "Fuentes por infoHash que se resuelven con TorBox",
    "resources": ["catalog", "stream"],
    "types": ["track"],
    "catalogs": [{"type": "track", "id": "top", "name": "Torrents"}],
    "idPrefixes": ["torrents:"],
}

ITEMS = [
    {
        "id": "torrents:direct",
        "type": "track",
        "name": "Sine 440 (directo)",
        "artist": "Demo local",
        "album": "Test Signals",
        "durationMs": 3000,
    },
    {
        "id": "torrents:sintel",
        "type": "track",
        "name": "Sintel (torrent público)",
        "artist": "Blender Foundation",
        "album": "Demo",
        "durationMs": 0,
    },
]


def streams_for(track_id):
    if track_id == "torrents:direct":
        return [{
            "url": DEMO_AUDIO,
            "name": "Directo",
            "title": "Sine 440 · WAV 16/44",
            "quality": {"codec": "wav", "bitDepth": 16, "sampleRateHz": 44100},
        }]
    if track_id == "torrents:sintel":
        return [{
            "infoHash": SINTEL_HASH,
            "name": "TorBox",
            "title": "Sintel · mp4 (se resuelve con tu cuenta)",
        }]
    return []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[torrents] " + fmt % args + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urlparse(self.path).path

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if path.startswith("/catalog/track/"):
            return self._json({"metas": ITEMS})

        if path.startswith("/meta/track/"):
            track_id = unquote(path.split("/")[-1].removesuffix(".json"))
            for item in ITEMS:
                if item["id"] == track_id:
                    return self._json({"meta": item})
            return self._json({"error": "not found"}, 404)

        if path.startswith("/stream/track/"):
            track_id = unquote(path.split("/")[-1].removesuffix(".json"))
            return self._json({"streams": streams_for(track_id)})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    print(f"plugin torrents en http://127.0.0.1:{PORT}/manifest.json")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
