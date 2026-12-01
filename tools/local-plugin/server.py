#!/usr/bin/env python3
"""Demo local-library plugin for BlobMusic.

Plays the audio files already on your computer, like any desktop player:
it scans a folder (``~/Music`` by default, override with ``BLOB_MUSIC_DIR``)
and serves those files to the app with HTTP Range support.

    BLOB_MUSIC_DIR=~/Music python3 tools/local-plugin/server.py [port]

Tags come from mutagen when it is installed; otherwise artist/album/title are
inferred from the folder layout ``Artist/Album/NN - Title.ext``.
"""
import base64
import json
import os
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8794
ROOT = os.path.abspath(os.path.expanduser(
    os.environ.get("BLOB_MUSIC_DIR", os.path.join("~", "Music"))))

AUDIO_EXT = {".mp3", ".flac", ".m4a", ".aac", ".wav", ".aiff", ".aif",
             ".ogg", ".oga", ".opus", ".alac", ".wv", ".dsf"}
CODEC = {".mp3": "mp3", ".flac": "flac", ".m4a": "aac", ".alac": "alac",
         ".aac": "aac", ".wav": "pcm", ".aiff": "pcm", ".aif": "pcm",
         ".ogg": "vorbis", ".oga": "vorbis", ".opus": "opus",
         ".wv": "wavpack", ".dsf": "dsd"}
MIME = {".mp3": "audio/mpeg", ".flac": "audio/flac", ".m4a": "audio/mp4",
        ".aac": "audio/aac", ".wav": "audio/wav", ".aiff": "audio/aiff",
        ".aif": "audio/aiff", ".ogg": "audio/ogg", ".oga": "audio/ogg",
        ".opus": "audio/ogg", ".alac": "audio/mp4", ".wv": "audio/x-wavpack",
        ".dsf": "audio/dsd"}

MANIFEST = {
    "id": "org.blobmusic.demo.local",
    "version": "1.0.0",
    "name": "Demo Local Library",
    "description": "Plays the audio already on this computer. Scans a folder and serves the files with range requests.",
    "resources": ["catalog", "meta", "stream"],
    "types": ["track", "album", "artist"],
    "catalogs": [
        {"type": "track", "id": "library", "name": "Local tracks"},
        {"type": "track", "id": "recent", "name": "Recently added"},
        {"type": "track", "id": "search", "name": "Search local library",
         "extra": [{"name": "search", "isRequired": True}]},
        {"type": "track", "id": "albumtracks", "name": "Album tracks",
         "extra": [{"name": "track", "isRequired": True}]},
        {"type": "track", "id": "artisttracks", "name": "Artist tracks",
         "extra": [{"name": "artist", "isRequired": True}]},
        {"type": "album", "id": "albums", "name": "Local albums"},
        {"type": "album", "id": "search", "name": "Search local albums",
         "extra": [{"name": "search", "isRequired": True}]},
        {"type": "album", "id": "artistalbums", "name": "Artist albums",
         "extra": [{"name": "artist", "isRequired": True}]},
        {"type": "artist", "id": "artists", "name": "Local artists"},
        {"type": "artist", "id": "search", "name": "Search local artists",
         "extra": [{"name": "search", "isRequired": True}]},
    ],
    "idPrefixes": ["local:"],
}

_cache = {"at": 0.0, "tracks": []}


def b64(text):
    return base64.urlsafe_b64encode(text.encode()).decode().rstrip("=")


def unb64(token):
    pad = "=" * (-len(token) % 4)
    return base64.urlsafe_b64decode(token + pad).decode()


def clean_title(stem):
    stem = re.sub(r"^\s*\d{1,3}\s*[-._)]\s*", "", stem)
    return stem.strip() or "Untitled"


def read_tags(path, rel):
    """Title/artist/album/duration, from mutagen when available."""
    title = artist = album = None
    duration = None
    try:
        import mutagen  # type: ignore
        audio = mutagen.File(path, easy=True)
        if audio is not None:
            def first(key):
                values = audio.get(key) or []
                return str(values[0]).strip() if values else None
            title, artist, album = first("title"), first("artist"), first("album")
            if getattr(audio, "info", None) is not None:
                duration = int(getattr(audio.info, "length", 0) or 0) * 1000 or None
    except Exception:
        pass
    parts = rel.split(os.sep)
    stem = os.path.splitext(parts[-1])[0]
    guessed_artist = guessed_album = None
    chunks = [c.strip() for c in stem.split(" - ") if c.strip()]
    numeric = lambda c: re.fullmatch(r"\d{1,3}", c) is not None
    if len(chunks) >= 3 and not numeric(chunks[0]):
        guessed_artist, guessed_album = chunks[0], chunks[1]
        stem = " - ".join(chunks[2:])
    elif len(chunks) == 2 and not numeric(chunks[0]):
        guessed_artist, stem = chunks[0], chunks[1]
    title = title or clean_title(stem)
    album = album or guessed_album or (parts[-2] if len(parts) >= 2 else "Unknown album")
    artist = artist or guessed_artist or (parts[-3] if len(parts) >= 3 else "Unknown artist")
    return title, artist, album, duration


def scan():
    if time.time() - _cache["at"] < 60 and _cache["tracks"]:
        return _cache["tracks"]
    tracks = []
    if os.path.isdir(ROOT):
        for base, dirs, files in os.walk(ROOT):
            dirs[:] = [d for d in dirs if not d.startswith(".")]
            for name in files:
                ext = os.path.splitext(name)[1].lower()
                if ext not in AUDIO_EXT:
                    continue
                path = os.path.join(base, name)
                try:
                    stat = os.stat(path)
                except OSError:
                    continue
                rel = os.path.relpath(path, ROOT)
                title, artist, album, duration = read_tags(path, rel)
                tracks.append({
                    "rel": rel,
                    "path": path,
                    "title": title,
                    "artist": artist,
                    "album": album,
                    "durationMs": duration,
                    "mtime": stat.st_mtime,
                    "size": stat.st_size,
                    "ext": ext,
                })
    tracks.sort(key=lambda t: (t["artist"].lower(), t["album"].lower(),
                               t["title"].lower()))
    _cache["tracks"] = tracks
    _cache["at"] = time.time()
    return tracks


def track_item(track):
    item = {
        "id": "local:track:" + b64(track["rel"]),
        "type": "track",
        "name": track["title"],
        "artist": track["artist"],
        "album": track["album"],
    }
    if track.get("durationMs"):
        item["durationMs"] = track["durationMs"]
    return item


def album_key(track):
    return track["artist"] + "\u0000" + track["album"]


def album_item(key):
    artist, album = key.split("\u0000", 1)
    return {
        "id": "local:album:" + b64(key),
        "type": "album",
        "name": album,
        "artist": artist,
    }


def artist_item(name):
    return {"id": "local:artist:" + b64(name), "type": "artist", "name": name}


def albums(tracks):
    keys = []
    seen = set()
    for track in tracks:
        key = album_key(track)
        if key not in seen:
            seen.add(key)
            keys.append(key)
    return keys


def filter_query(items, query, fields):
    needle = query.lower().strip()
    if not needle:
        return items

    def text(item):
        return " ".join(str(item.get(f) or "") for f in fields).lower()

    return [item for item in items if needle in text(item)]


def catalog(type_, id_, extra):
    tracks = scan()
    if type_ == "track":
        if id_ == "library":
            return [track_item(t) for t in tracks]
        if id_ == "recent":
            recent = sorted(tracks, key=lambda t: t["mtime"], reverse=True)
            return [track_item(t) for t in recent[:60]]
        if id_ == "search":
            items = [track_item(t) for t in tracks]
            return filter_query(items, extra, ["name", "artist", "album"])
        if id_ == "albumtracks":
            key = unb64(extra.split(":", 2)[-1])
            return [track_item(t) for t in tracks if album_key(t) == key]
        if id_ == "artisttracks":
            name = unb64(extra.split(":", 2)[-1])
            return [track_item(t) for t in tracks if t["artist"] == name]
    if type_ == "album":
        items = [album_item(k) for k in albums(tracks)]
        if id_ == "albums":
            return items
        if id_ == "search":
            return filter_query(items, extra, ["name", "artist"])
        if id_ == "artistalbums":
            name = unb64(extra.split(":", 2)[-1])
            return [item for item in items if item["artist"] == name]
    if type_ == "artist":
        names = []
        seen = set()
        for track in tracks:
            if track["artist"] not in seen:
                seen.add(track["artist"])
                names.append(track["artist"])
        items = [artist_item(n) for n in names]
        if id_ == "artists":
            return items
        if id_ == "search":
            return filter_query(items, extra, ["name"])
    return []


def stream_entries(track_id):
    rel = unb64(track_id.split(":", 2)[-1])
    for track in scan():
        if track["rel"] == rel:
            ext = track["ext"]
            return [{
                "url": "http://127.0.0.1:%d/media/%s%s" % (PORT, b64(rel), ext),
                "name": "Local Library",
                "title": "local file · " + os.path.basename(rel),
                "behaviorHints": {"filename": os.path.basename(rel)},
                "quality": {"codec": CODEC.get(ext.lower(), "unknown"),
                            "sizeBytes": track["size"]},
            }]
    return []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[local] " + (fmt % args) + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _media(self, token_with_ext):
        token, ext = os.path.splitext(token_with_ext)
        rel = unb64(token)
        path = os.path.normpath(os.path.join(ROOT, rel))
        if not path.startswith(ROOT + os.sep) or not os.path.isfile(path):
            return self._json({"error": "not found"}, 404)
        size = os.path.getsize(path)
        ctype = MIME.get(ext.lower(), "application/octet-stream")
        start, end = 0, size - 1
        header = self.headers.get("Range")
        if header and header.startswith("bytes="):
            raw = header.split("=", 1)[1].split(",")[0]
            first, _, last = raw.partition("-")
            if first:
                start = int(first)
            if last:
                end = min(int(last), size - 1)
            if start > end:
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % size)
                self.end_headers()
                return
            self.send_response(206)
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
        else:
            self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        with open(path, "rb") as handle:
            handle.seek(start)
            remaining = end - start + 1
            while remaining > 0:
                chunk = handle.read(min(65536, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)

    def do_GET(self):
        path = urlparse(self.path).path

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if path.startswith("/media/"):
            return self._media(unquote(path.split("/media/", 1)[1]))

        parts = [unquote(p) for p in path.strip("/").split("/")]
        if len(parts) >= 3 and parts[0] == "catalog":
            type_, rest = parts[1], parts[2:]
            id_ = rest[0].removesuffix(".json")
            extra = ""
            if len(rest) > 1:
                extra = rest[1].removesuffix(".json")
                if "=" in extra:
                    extra = extra.split("=", 1)[1]
            return self._json({"metas": catalog(type_, id_, extra)})

        if len(parts) >= 3 and parts[0] == "meta":
            type_ = parts[1]
            item_id = parts[2].removesuffix(".json")
            for track in scan():
                if track_item(track)["id"] == item_id:
                    return self._json({"meta": track_item(track)})
            if type_ == "album":
                key = unb64(item_id.split(":", 2)[-1])
                if key:
                    return self._json({"meta": album_item(key)})
            if type_ == "artist":
                name = unb64(item_id.split(":", 2)[-1])
                if name:
                    return self._json({"meta": artist_item(name)})
            return self._json({"error": "not found"}, 404)

        if len(parts) >= 3 and parts[0] == "stream":
            item_id = parts[2].removesuffix(".json")
            return self._json({"streams": stream_entries(item_id)})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    print("plugin local library en http://127.0.0.1:%d/manifest.json" % PORT)
    print("carpeta: %s" % ROOT)
    unquote("")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
