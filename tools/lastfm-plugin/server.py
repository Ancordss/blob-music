#!/usr/bin/env python3
"""Plugin de catálogo musical sobre Last.fm.

Solo metadatos: charts, búsqueda de pistas y detalle. No devuelve audio —
de eso se encarga el plugin indexer, que resuelve torrents con el debrid del
usuario. La API key se escribe en su propia página (`/`) y queda en
`config.json` junto a este archivo; la app no guarda credenciales.

    python3 tools/lastfm-plugin/server.py [puerto]
"""
import base64
import html
import json
import os
import re
from concurrent.futures import ThreadPoolExecutor, as_completed
import sys
import time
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

PLACEHOLDER = "2a96cbd8b46e442fc41c2b86b821562f"
CONFIG_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "config.json")

# key, etiqueta, secreto, ayuda, variable de entorno de respaldo
FIELDS = [
    ("lastfm_api_key", "Last.fm API key", True,
     "https://www.last.fm/api/account/create", "LASTFM_API_KEY"),
]


def read_config():
    try:
        with open(CONFIG_PATH, encoding="utf-8") as handle:
            return json.load(handle) or {}
    except Exception:
        return {}


def write_config(values):
    tmp = CONFIG_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(values, handle, indent=2)
    os.chmod(tmp, 0o600)
    os.replace(tmp, CONFIG_PATH)


def setting(key, env):
    return (read_config().get(key) or os.environ.get(env) or "").strip()


def config_page():
    values = read_config()
    rows = []
    for key, label, secret, hint, env in FIELDS:
        current = values.get(key) or os.environ.get(env) or ""
        kind = "password" if secret else "text"
        rows.append(
            '<label>%s<input name="%s" type="%s" value="%s" placeholder="%s"'
            ' autocomplete="off" spellcheck="false"></label>'
            % (html.escape(label), key, kind, html.escape(current), html.escape(hint)))
    return """<!doctype html><html lang="es"><head><meta charset="utf-8">
<title>Catálogo Last.fm</title>
<style>
 body{margin:0;font:14px/1.5 -apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif;
      background:#0f1618;color:#e6f0ee;display:grid;place-items:center;min-height:100vh}
 form{width:min(520px,92vw);background:#16212466;border:1px solid #2b3a3d;border-radius:14px;padding:22px}
 h1{font-size:16px;margin:0 0 2px} p{color:#8fa6a2;margin:0 0 16px;font-size:12px}
 label{display:block;font-size:12px;color:#b7c9c5;margin-bottom:14px}
 input{width:100%%;margin-top:6px;padding:8px 10px;border-radius:8px;border:1px solid #2b3a3d;
       background:#0f1618;color:#e6f0ee;font:inherit;box-sizing:border-box}
 button{padding:8px 14px;border-radius:8px;border:0;background:#2fbf9f;color:#06110e;
        font-weight:600;cursor:pointer}
 small{display:block;color:#6f8582;margin-top:10px;font-size:11px}
</style></head><body><form method="post" action="/config">
<h1>Catálogo Last.fm</h1>
<p>Credenciales de este plugin. Se guardan en config.json, junto al plugin.</p>
%s
<button type="submit">Guardar</button>
<small>Dejar un campo vacío lo borra.</small>
</form></body></html>""" % "\n".join(rows)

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
        {"type": "album", "id": "top", "name": "Top álbumes"},
        {"type": "track", "id": "albumtracks", "name": "Pistas del álbum",
         "extra": [{"name": "album", "isRequired": True}]},
    ],
    "idPrefixes": ["lastfm:"],
    "configUrl": "/",
}

_cache = {}
_art_cache = {}
_art_dirty = 0
ART_CACHE_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "art-cache.json")


def load_art_cache():
    global _art_cache
    try:
        with open(ART_CACHE_PATH, encoding="utf-8") as handle:
            # Los nulos no se conservan: con el respaldo de iTunes merecen
            # otro intento en cada arranque (el presupuesto los limita).
            _art_cache = {k: v for k, v in (json.load(handle) or {}).items() if v}
    except Exception:
        _art_cache = {}


def save_art_cache():
    global _art_dirty
    if not _art_dirty:
        return
    try:
        tmp = ART_CACHE_PATH + ".tmp"
        with open(tmp, "w", encoding="utf-8") as handle:
            json.dump(_art_cache, handle)
        os.replace(tmp, ART_CACHE_PATH)
        _art_dirty = 0
    except Exception:
        pass


load_art_cache()


def normalizeish(text):
    return re.sub(r"[^a-z0-9]+", " ", (text or "").lower()).strip()


def deezer_art(artist, title):
    try:
        url = "https://api.deezer.com/search?" + urllib.parse.urlencode(
            {"q": 'artist:"%s" track:"%s"' % (artist, title), "limit": 1})
        with urllib.request.urlopen(
                urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"}),
                timeout=4) as response:
            payload = json.load(response)
        data = payload.get("data") or []
        if data:
            album = data[0].get("album") or {}
            return (album.get("cover_xl") or album.get("cover_big")
                    or album.get("cover_medium"))
    except Exception:
        pass
    return None


def itunes_art(artist, title):
    """Respaldo cuando Deezer no tiene la edición. Sin clave, con validación."""
    try:
        query = urllib.parse.urlencode({"term": "%s %s" % (artist, title),
                                        "entity": "song", "limit": 3})
        with urllib.request.urlopen(
                urllib.request.Request("https://itunes.apple.com/search?" + query,
                                       headers={"User-Agent": "blob-music/0.1"}),
                timeout=4) as response:
            payload = json.load(response)
        want_title = normalizeish(title)
        want_artist = normalizeish(artist)
        for result in payload.get("results") or []:
            got_title = normalizeish(result.get("trackName"))
            got_artist = normalizeish(result.get("artistName"))
            if want_title and want_title not in got_title and got_title not in want_title:
                continue
            if want_artist and want_artist not in got_artist and got_artist not in want_artist:
                continue
            raw = result.get("artworkUrl100") or ""
            if raw:
                return raw.replace("100x100bb", "600x600bb")
    except Exception:
        pass
    return None


def cover_art(artist, title):
    """Deezer primero; iTunes después; si no, el placeholder de iniciales."""
    key = (artist.lower() + "|" + title.lower())
    if key in _art_cache:
        return _art_cache[key]
    art = deezer_art(artist, title) or itunes_art(artist, title)
    _art_cache[key] = art
    global _art_dirty
    _art_dirty += 1
    if _art_dirty >= 20:
        save_art_cache()
    if len(_art_cache) > 2000:
        _art_cache.clear()
    return art


def with_art(items, budget=1.5):
    """Rellena portadas en paralelo con un presupuesto de tiempo."""
    missing = [item for item in items if not item.get("poster")]
    if not missing:
        return items
    pool = ThreadPoolExecutor(max_workers=12)
    futures = {pool.submit(cover_art, item.get("artist") or "", item.get("name") or ""): item
               for item in missing}
    try:
        for future in as_completed(futures, timeout=max(budget, 0.1)):
            art = future.result()
            if art:
                futures[future]["poster"] = art
    except Exception:
        pass
    # Sin esperar a los que sigan colgados: se cortan y se devuelve ya.
    pool.shutdown(wait=False, cancel_futures=True)
    save_art_cache()
    return items


def config_key():
    return setting("lastfm_api_key", "LASTFM_API_KEY")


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


def encode_album(artist, album):
    raw = "%s|%s" % (artist, album)
    return "lastfm:album:" + base64.urlsafe_b64encode(raw.encode()).decode().rstrip("=")


def decode_album(raw):
    token = raw.removeprefix("lastfm:album:")
    try:
        artist, album = base64.urlsafe_b64decode(token + "=" * (-len(token) % 4)).decode().split("|", 1)
        return artist.strip(), album.strip()
    except Exception:
        return None, None


def as_album(artist, album, images=None):
    return {
        "id": encode_album(artist, album),
        "type": "album",
        "name": album,
        "artist": artist,
        "album": album,
        "poster": poster(images),
    }


def album_art(artist, album):
    """Portada del álbum: Deezer por álbum y, si falla, iTunes."""
    key = "album|" + artist.lower() + "|" + album.lower()
    if key in _art_cache:
        return _art_cache[key]
    art = None
    try:
        url = "https://api.deezer.com/search/album?" + urllib.parse.urlencode(
            {"q": 'artist:"%s" album:"%s"' % (artist, album), "limit": 1})
        with urllib.request.urlopen(
                urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"}),
                timeout=4) as response:
            data = (json.load(response).get("data") or [])
        if data:
            art = data[0].get("cover_xl") or data[0].get("cover_big")
    except Exception:
        pass
    if not art:
        try:
            query = urllib.parse.urlencode({"term": "%s %s" % (artist, album),
                                            "entity": "album", "limit": 3})
            with urllib.request.urlopen(
                    urllib.request.Request("https://itunes.apple.com/search?" + query,
                                           headers={"User-Agent": "blob-music/0.1"}),
                    timeout=4) as response:
                results = json.load(response).get("results") or []
            want_album = normalizeish(album)
            want_artist = normalizeish(artist)
            for result in results:
                got = normalizeish(result.get("collectionName"))
                who = normalizeish(result.get("artistName"))
                if want_album and want_album not in got and got not in want_album:
                    continue
                if want_artist and want_artist not in who and who not in want_artist:
                    continue
                raw = result.get("artworkUrl100") or ""
                if raw:
                    art = raw.replace("100x100bb", "600x600bb")
                    break
        except Exception:
            pass
    _art_cache[key] = art
    return art


def top_albums(key, artists_limit=8, per_artist=4):
    payload = api(key, "chart.gettopartists", limit=artists_limit)
    artists = [a.get("name") for a in
               ((payload.get("artists") or {}).get("artist") or []) if a.get("name")]

    def one(name):
        try:
            data = api(key, "artist.gettopalbums", artist=name, limit=per_artist)
            return [(name, a.get("name"), a.get("image"))
                    for a in ((data.get("topalbums") or {}).get("album") or [])
                    if a.get("name")]
        except Exception:
            return []

    albums = []
    with ThreadPoolExecutor(max_workers=8) as pool:
        for chunk in pool.map(one, artists):
            albums.extend(chunk)

    items = [as_album(artist, name, images) for artist, name, images in albums]

    def decorate(item):
        if not item.get("poster"):
            art = album_art(item.get("artist") or "", item["name"])
            if art:
                item["poster"] = art
        return item

    with ThreadPoolExecutor(max_workers=12) as pool:
        items = list(pool.map(decorate, items))
    return items


def album_tracks(key, raw_album):
    artist, album = decode_album(raw_album)
    if not album:
        return []
    payload = api(key, "album.getinfo", artist=artist, album=album)
    data = payload.get("album") or {}
    tracks = ((data.get("tracks") or {}).get("track") or [])
    cover = poster(data.get("image")) or album_art(artist, album)
    items = []
    for track in tracks:
        item = as_item((track.get("artist") or {}).get("name") or artist or "?",
                       track.get("name") or "?")
        item["album"] = data.get("name") or album
        if cover:
            item["poster"] = cover
        if track.get("duration"):
            item["durationMs"] = int(track["duration"]) * 1000
        items.append(item)
    return items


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
    return with_art([as_item((t.get("artist") or {}).get("name") or "?",
                              t.get("name") or "?", t.get("image")) for t in tracks])


def search(key, term, limit=40):
    payload = api(key, "track.search", track=term, limit=limit)
    tracks = (payload.get("results") or {}).get("trackmatches", {}).get("track") or []
    if isinstance(tracks, dict):
        tracks = [tracks]
    return with_art([as_item((t.get("artist") or "?"), t.get("name") or "?", t.get("image"))
                     for t in tracks])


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
    if not item.get("poster"):
        art = cover_art(item.get("artist") or artist, item["name"])
        if art:
            item["poster"] = art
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

    def _html(self, page, status=200):
        body = page.encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if urlparse(self.path).path == "/config":
            length = int(self.headers.get("Content-Length") or 0)
            form = urllib.parse.parse_qs(self.rfile.read(length).decode())
            values = read_config()
            for key, _, _, _, _ in FIELDS:
                value = (form.get(key, [""])[0]).strip()
                if value:
                    values[key] = value
                else:
                    values.pop(key, None)
            write_config(values)
            self.send_response(303)
            self.send_header("Location", "/")
            self.end_headers()
            return
        self._json({"error": "not found"}, 404)

    def do_GET(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]
        key = config_key()

        if path in ("/", "/index.html"):
            return self._html(config_page())

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if not key:
            # Sin clave no hay catálogo: se dice, no se finge una lista vacía.
            if len(parts) >= 3 and parts[0] == "catalog":
                return self._json({"metas": [], "error": "configura lastfm_api_key"})
            return self._json({"meta": None})

        if len(parts) >= 3 and parts[0] == "catalog" and parts[1] == "album":
            catalog_id = parts[2].removesuffix(".json")
            try:
                if catalog_id == "top":
                    return self._json({"metas": top_albums(key)})
                return self._json({"metas": []})
            except Exception as error:
                sys.stderr.write("[lastfm] albums: %s\n" % error)
                return self._json({"metas": []})

        if len(parts) >= 3 and parts[0] == "catalog" and parts[1] == "track":
            catalog_id = parts[2].removesuffix(".json")
            extra = parts[3].removesuffix(".json") if len(parts) > 3 else ""
            try:
                if catalog_id == "albumtracks":
                    value = extra.split("=", 1)[1] if "=" in extra else ""
                    if not value:
                        return self._json({"metas": []})
                    return self._json({"metas": album_tracks(key, value)})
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
