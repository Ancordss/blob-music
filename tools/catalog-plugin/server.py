#!/usr/bin/env python3
"""Demo catalog plugin for BlobMusic.

Metadata only, no audio: charts, search, albums and artists from Deezer's
public API. Audio is served by the other demo plugins (local library, debrid
indexer, peer source), so this plugin works without any API key.

    python3 tools/catalog-plugin/server.py [port]

Item ids carry the context the app needs to navigate:

    deezer:track:<trackId>:<artistId>:<albumId>
    deezer:album:<albumId>:<artistId>
    deezer:artist:<artistId>
"""
import base64
import json
import os
import sys
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8790
API = "https://api.deezer.com"

MANIFEST = {
    "id": "org.blobmusic.demo.catalog",
    "version": "1.0.0",
    "name": "Demo Catalog",
    "description": "Charts, search and artist pages from Deezer's public API. Metadata only.",
    "resources": ["catalog", "meta"],
    "types": ["track", "album", "artist"],
    "catalogs": [
        {"type": "track", "id": "chart", "name": "Top tracks"},
        {"type": "track", "id": "search", "name": "Search tracks",
         "extra": [{"name": "search", "isRequired": True}]},
        {"type": "track", "id": "albumfortrack", "name": "From album",
         "extra": [{"name": "track", "isRequired": True}]},
        {"type": "track", "id": "similar", "name": "Recommended",
         "extra": [{"name": "track", "isRequired": True}]},
        {"type": "track", "id": "artisttracks", "name": "Artist tracks",
         "extra": [{"name": "artist", "isRequired": True}]},
        {"type": "track", "id": "albumtracks", "name": "Album tracks",
         "extra": [{"name": "album", "isRequired": True}]},
        {"type": "track", "id": "genre", "name": "By genre",
         "extra": [{"name": "genre", "isRequired": True}]},
        {"type": "album", "id": "top", "name": "Top albums"},
        {"type": "album", "id": "search", "name": "Search albums",
         "extra": [{"name": "search", "isRequired": True}]},
        {"type": "album", "id": "artistalbums", "name": "Artist albums",
         "extra": [{"name": "artist", "isRequired": True}]},
        {"type": "artist", "id": "top", "name": "Popular artists"},
        {"type": "artist", "id": "search", "name": "Search artists",
         "extra": [{"name": "search", "isRequired": True}]},
    ],
    "idPrefixes": ["deezer:"],
}

GENRES = {
    "rock": 152, "pop": 132, "hip-hop": 116, "electronic": 106,
    "jazz": 129, "r&b": 165, "metal": 464, "indie": 85,
    "classical": 98, "reggaeton": 197,
}

_cache = {}


def get_json(path):
    url = API + path
    if url in _cache and time.time() - _cache[url][0] < 600:
        return _cache[url][1]
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/1.0"})
    with urllib.request.urlopen(request, timeout=10) as response:
        payload = json.load(response)
    if isinstance(payload, dict) and payload.get("error"):
        raise RuntimeError(payload["error"].get("message", "deezer error"))
    _cache[url] = (time.time(), payload)
    return payload


def encode(*parts):
    return ":".join(str(p) for p in parts)


def track_term(artist, title):
    """Suffix the audio plugins use to search without knowing Deezer ids."""
    raw = "%s|%s" % (artist or "", title or "")
    return base64.urlsafe_b64encode(raw.encode()).decode().rstrip("=")


def decode(id_, expected_type):
    """deezer:<type>:<id>[:<id>...] -> the ids after the type."""
    parts = id_.split(":")
    if len(parts) < 3 or parts[0] != "deezer" or parts[1] != expected_type:
        raise ValueError("bad id %s" % id_)
    return parts[2:]


def album_poster(album):
    return (album or {}).get("cover_xl") or (album or {}).get("cover_big") or (album or {}).get("cover_medium")


def artist_poster(artist):
    return (artist or {}).get("picture_xl") or (artist or {}).get("picture_big")


def as_track(track):
    artist = track.get("artist") or {}
    album = track.get("album") or {}
    return {
        "id": encode("deezer", "track", track["id"], artist.get("id", 0),
                     album.get("id", 0), track_term(artist.get("name"), track.get("title"))),
        "type": "track",
        "name": track.get("title") or track.get("title_short") or "Track",
        "artist": artist.get("name"),
        "album": album.get("title"),
        "poster": album_poster(album),
        "durationMs": (track.get("duration") or 0) * 1000 or None,
    }


def as_album(album):
    artist = album.get("artist") or {}
    return {
        "id": encode("deezer", "album", album["id"], artist.get("id", 0)),
        "type": "album",
        "name": album.get("title") or "Album",
        "artist": artist.get("name"),
        "poster": album_poster(album),
    }


def as_artist(artist):
    return {
        "id": encode("deezer", "artist", artist["id"]),
        "type": "artist",
        "name": artist.get("name") or "Artist",
        "poster": artist_poster(artist),
    }


def track_catalog(id_, extra):
    if id_ == "chart":
        data = get_json("/chart/0/tracks?limit=24").get("data") or []
        return [as_track(t) for t in data]
    if id_ == "search":
        data = get_json("/search/track?limit=24&q=" + urllib.parse.quote(extra)).get("data") or []
        return [as_track(t) for t in data]
    if id_ == "albumtracks":
        album_id = decode(extra, "album")[0]
        data = get_json("/album/%s" % album_id).get("tracks", {}).get("data") or []
        return [as_track(t) for t in data]
    if id_ == "albumfortrack":
        album_id = decode(extra, "track")[2]
        if not album_id or album_id == "0":
            return []
        data = get_json("/album/%s" % album_id).get("tracks", {}).get("data") or []
        return [as_track(t) for t in data]
    if id_ == "artisttracks":
        artist_id = decode(extra, "artist")[0]
        data = get_json("/artist/%s/top?limit=24" % artist_id).get("data") or []
        return [as_track(t) for t in data]
    if id_ == "similar":
        artist_id = decode(extra, "track")[1]
        data = get_json("/artist/%s/related?limit=12" % artist_id).get("data") or []
        items = []
        for artist in data[:6]:
            top = get_json("/artist/%s/top?limit=4" % artist["id"]).get("data") or []
            items.extend(as_track(t) for t in top)
        return items
    if id_ == "genre":
        genre_id = GENRES.get((extra or "").lower().strip())
        if not genre_id:
            data = get_json("/search/track?limit=24&q=" + urllib.parse.quote(extra)).get("data") or []
            return [as_track(t) for t in data]
        data = get_json("/chart/%d/tracks?limit=24" % genre_id).get("data") or []
        return [as_track(t) for t in data]
    return []


def album_catalog(id_, extra):
    if id_ == "top":
        data = get_json("/chart/0/albums?limit=24").get("data") or []
        return [as_album(a) for a in data]
    if id_ == "search":
        data = get_json("/search/album?limit=24&q=" + urllib.parse.quote(extra)).get("data") or []
        return [as_album(a) for a in data]
    if id_ == "artistalbums":
        artist_id = decode(extra, "artist")[0]
        data = get_json("/artist/%s/albums?limit=24" % artist_id).get("data") or []
        return [as_album(a) for a in data]
    return []


def artist_catalog(id_, extra):
    if id_ == "top":
        data = get_json("/chart/0/artists?limit=18").get("data") or []
        return [as_artist(a) for a in data]
    if id_ == "search":
        data = get_json("/search/artist?limit=18&q=" + urllib.parse.quote(extra)).get("data") or []
        return [as_artist(a) for a in data]
    return []


def meta(type_, id_):
    if type_ == "track":
        track_id = decode(id_, "track")[0]
        return as_track(get_json("/track/%s" % track_id))
    if type_ == "album":
        album_id = decode(id_, "album")[0]
        return as_album(get_json("/album/%s" % album_id))
    if type_ == "artist":
        artist_id = decode(id_, "artist")[0]
        return as_artist(get_json("/artist/%s" % artist_id))
    raise ValueError("unknown type")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[catalog] " + (fmt % args) + "\n")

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

        parts = [unquote(p) for p in path.strip("/").split("/")]
        try:
            if len(parts) >= 3 and parts[0] == "catalog":
                type_, rest = parts[1], parts[2:]
                id_ = rest[0].removesuffix(".json")
                extra = ""
                if len(rest) > 1:
                    extra = rest[1].removesuffix(".json")
                    if "=" in extra:
                        extra = extra.split("=", 1)[1]
                if type_ == "track":
                    return self._json({"metas": track_catalog(id_, extra)})
                if type_ == "album":
                    return self._json({"metas": album_catalog(id_, extra)})
                if type_ == "artist":
                    return self._json({"metas": artist_catalog(id_, extra)})
            if len(parts) >= 3 and parts[0] == "meta":
                item = meta(parts[1], parts[2].removesuffix(".json"))
                return self._json({"meta": item})
        except Exception as error:
            sys.stderr.write("[catalog] %s\n" % error)
        self._json({"metas": []} if parts and parts[0] == "catalog" else {"meta": None})


if __name__ == "__main__":
    print("demo catalog en http://127.0.0.1:%d/manifest.json" % PORT)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
