#!/usr/bin/env python3
"""Plugin de demostración para blob-music.

Sirve el protocolo completo (manifest, catalog, meta, stream) y un WAV de
prueba, para ejercitar la app y el CLI sin depender de internet ni de un debrid.

    python3 tools/demo-plugin/server.py [puerto]
"""
import json
import math
import os
import struct
import sys
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8787
HERE = os.path.dirname(os.path.abspath(__file__))
AUDIO = os.path.join(HERE, "demo.wav")

MANIFEST = {
    "id": "org.blobmusic.demo",
    "version": "1.0.0",
    "name": "Demo Signals",
    "description": "Test plugin with real synthesized audio served from localhost.",
    "resources": ["catalog", "meta", "stream"],
    "types": ["track", "album"],
    "catalogs": [
        {"type": "track", "id": "top", "name": "Trending"},
        {"type": "track", "id": "lossless", "name": "Lossless only"},
    ],
    "idPrefixes": ["demo:"],
}

TRACKS = [
    {
        "id": "demo:1",
        "type": "track",
        "name": "Sine 440",
        "artist": "Demo",
        "album": "Test Signals",
        "durationMs": 3000,
    },
    {
        "id": "demo:2",
        "type": "track",
        "name": "Sine 660",
        "artist": "Demo",
        "album": "Test Signals",
        "durationMs": 3000,
    },
]

SAMPLE_RATE = 44100


def ensure_audio():
    """Genera un WAV de 3 s, 16-bit, si no existe."""
    if os.path.exists(AUDIO):
        return
    with wave.open(AUDIO, "wb") as handle:
        handle.setnchannels(2)
        handle.setsampwidth(2)
        handle.setframerate(SAMPLE_RATE)
        frames = bytearray()
        for i in range(SAMPLE_RATE * 3):
            value = int(6000 * math.sin(2 * math.pi * 440 * i / SAMPLE_RATE))
            frames += struct.pack("<hh", value, value)
        handle.writeframes(bytes(frames))


def streams_for(track_id):
    base = f"http://127.0.0.1:{PORT}/audio/demo.wav"
    if track_id == "demo:1":
        return [
            {
                "url": base,
                "name": "Demo",
                "title": "Sine 440 · WAV 16/44",
                "behaviorHints": {"notWebReady": False},
                "quality": {
                    "codec": "wav",
                    "bitDepth": 16,
                    "sampleRateHz": 44100,
                    "sizeBytes": os.path.getsize(AUDIO),
                },
            },
            {
                "url": base + "?variant=mp3",
                "name": "Demo",
                "title": "Sine 440 · MP3 320",
                "quality": {"codec": "mp3", "bitrateKbps": 320},
            },
        ]
    return [
        {
            "infoHash": "0123456789abcdef0123456789abcdef01234567",
            "fileIdx": 0,
            "name": "Debrid",
            "title": "Sine 660 · FLAC 24/96 (requiere debrid)",
            "quality": {"codec": "flac", "bitDepth": 24, "sampleRateHz": 96000},
        }
    ]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[plugin] " + fmt % args + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _audio(self, include_body):
        ensure_audio()
        with open(AUDIO, "rb") as handle:
            body = handle.read()

        start, end = 0, len(body) - 1
        status = 200
        header = self.headers.get("Range")
        if header and header.startswith("bytes="):
            spec = header.split("=", 1)[1].split("-")
            try:
                start = int(spec[0]) if spec[0] else 0
                end = int(spec[1]) if len(spec) > 1 and spec[1] else len(body) - 1
            except ValueError:
                start, end = 0, len(body) - 1
            end = min(end, len(body) - 1)
            if start <= end:
                status = 206

        chunk = body[start:end + 1]
        self.send_response(status)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(len(chunk)))
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(body)}")
        self.end_headers()
        if include_body:
            self.wfile.write(chunk)

    def do_HEAD(self):
        path = urlparse(self.path).path
        if path == "/audio/demo.wav":
            return self._audio(include_body=False)
        self._json({}, 404)

    def do_GET(self):
        path = urlparse(self.path).path

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if path.startswith("/catalog/track/"):
            catalog_id = unquote(path.split("/")[-1].removesuffix(".json"))
            items = TRACKS if catalog_id in ("top", "lossless") else []
            return self._json({"metas": items})

        if path.startswith("/meta/track/"):
            track_id = unquote(path.split("/")[-1].removesuffix(".json"))
            for track in TRACKS:
                if track["id"] == track_id:
                    return self._json({"meta": track})
            return self._json({"error": "not found"}, 404)

        if path.startswith("/stream/track/"):
            track_id = unquote(path.split("/")[-1].removesuffix(".json"))
            return self._json({"streams": streams_for(track_id)})

        if path == "/audio/demo.wav":
            return self._audio(include_body=True)

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    ensure_audio()
    print(f"plugin demo en http://127.0.0.1:{PORT}/manifest.json")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
