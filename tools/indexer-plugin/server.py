#!/usr/bin/env python3
"""Plugin indexer de audio.

Se comporta como Torrentio, pero por pista: recibe un id del catálogo
(`lastfm:<base64(artista|título)>`), busca torrents, entra al torrent y
devuelve **el archivo de audio que coincide con la pista**, ya resuelto a una
URL de descarga con el debrid configurado en este plugin.

Eso es lo que un addon de Stremio hace con `infoHash` + `fileIdx` +
`behaviorHints.filename`: aquí se resuelve de este lado para que la app solo
reciba URLs reproducibles.

Config (su propia página en `/`, guardada en config.json):
  torbox_api_key   obligatorio para reproducir; sin él solo se listan hashes.
Backend de búsqueda:
  TORZNAB_URL + TORZNAB_APIKEY  (Prowlarr/Jackett)   ó torrents-csv por defecto.

    python3 tools/indexer-plugin/server.py [puerto]
"""
import base64
import hashlib
import html
import json
import os
import re
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8791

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

MAX_TORRENTS = int(os.environ.get("INDEXER_MAX_TORRENTS", "6"))
BUDGET_SECONDS = float(os.environ.get("INDEXER_BUDGET", "12"))
AUDIO_EXT = {"flac", "alac", "m4a", "mp3", "wav", "aiff", "aif", "opus", "ogg"}
CONFIG_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "config.json")

# key, etiqueta, secreto, ayuda, variable de entorno de respaldo
FIELDS = [
    ("torbox_api_key", "TorBox API key", True, "torbox.app/settings", "TORBOX_API_KEY"),
    ("torznab_url", "Prowlarr / Jackett URL", False,
     "http://127.0.0.1:9696", "TORZNAB_URL"),
    ("torznab_apikey", "Prowlarr / Jackett API key", True, "", "TORZNAB_APIKEY"),
]

MANIFEST = {
    "id": "org.blobmusic.demo.indexer",
    "version": "2.2.0",
    "name": "Demo Indexer",
    "description": "Searches torrents and returns the file resolved with your TorBox account.",
    "resources": ["stream"],
    "types": ["track"],
    "idPrefixes": ["lastfm:", "deezer:"],
    "configUrl": "/",
}

_cache = {}
_library_cache = {}
MEDIA = {}   # token -> (url, filename)
CONTENT_TYPES = {
    "flac": "audio/flac", "mp3": "audio/mpeg", "m4a": "audio/mp4",
    "alac": "audio/mp4", "wav": "audio/wav", "aiff": "audio/aiff",
    "aif": "audio/aiff", "opus": "audio/ogg", "ogg": "audio/ogg",
}


# ---------- config ----------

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


def torbox_key():
    return setting("torbox_api_key", "TORBOX_API_KEY")


def torznab():
    return setting("torznab_url", "TORZNAB_URL").rstrip("/"), \
        setting("torznab_apikey", "TORZNAB_APIKEY")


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
<title>Indexer de audio</title>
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
<h1>Indexer de audio</h1>
<p>Se guarda en config.json, junto al plugin. La app no ve estos valores.</p>
%s
<button type="submit">Guardar</button>
<small>Dejar un campo vacío lo borra. Sin Torznab se usa torrents-csv.</small>
</form></body></html>""" % "\n".join(rows)


# ---------- ids ----------

def decode_track_id(raw):
    """Any id with a base64url `artist|title` segment -> (artist, title).

    Supports `lastfm:<b64>` and `deezer:track:<i>:<i>:<i>:<b64>`.
    """
    for token in raw.split(":")[1:]:
        try:
            decoded = base64.urlsafe_b64decode(token + "=" * (-len(token) % 4)).decode()
        except Exception:
            continue
        if "|" not in decoded:
            continue
        artist, title = decoded.split("|", 1)
        artist, title = artist.strip(), title.strip()
        if artist and title:
            return artist, title
    return None, None



def normalize(text):
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9]+", " ", text.lower())).strip()


# ---------- búsqueda de torrents ----------

def http_json(url, timeout=10):
    if url in _cache:
        return _cache[url]
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        payload = json.load(response)
    _cache[url] = payload
    if len(_cache) > 128:
        _cache.clear()
    return payload


def search_torrents_csv(query):
    url = "https://torrents-csv.com/service/search?" + urllib.parse.urlencode(
        {"q": query, "size": 25})
    payload = http_json(url)
    results = []
    for entry in payload.get("torrents", []):
        info_hash = (entry.get("infohash") or "").lower()
        if len(info_hash) == 40:
            results.append({"infoHash": info_hash, "name": entry.get("name") or "",
                            "size": entry.get("size_bytes") or 0,
                            "seeders": entry.get("seeders") or 0})
    return results


def search_torznab(query):
    base, key = torznab()
    url = "%s/api?%s" % (base, urllib.parse.urlencode(
        {"t": "search", "q": query, "apikey": key, "limit": 25}))
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=12) as response:
        root = ET.fromstring(response.read())
    ns = {"torznab": "http://torznab.com/schemas/2015/feed"}
    results = []
    for item in root.iter("item"):
        magnet = ""
        enclosure = item.find("enclosure")
        if enclosure is not None and (enclosure.get("url") or "").startswith("magnet:"):
            magnet = enclosure.get("url")
        for link in item.findall("link"):
            if (link.text or "").startswith("magnet:"):
                magnet = link.text
        for attr in item.findall("torznab:attr", ns):
            if attr.get("name") == "magneturl" and attr.get("value"):
                magnet = attr.get("value")
        match = re.search(r"btih:([a-fA-F0-9]{40})", magnet or "")
        if not match:
            continue
        seeders = 0
        for attr in item.findall("torznab:attr", ns):
            if attr.get("name") == "seeders":
                try:
                    seeders = int(attr.get("value") or 0)
                except ValueError:
                    pass
        results.append({"infoHash": match.group(1).lower(),
                        "name": (item.findtext("title") or "").strip(),
                        "size": 0, "seeders": seeders})
    return results


def search(query):
    base, key = torznab()
    if base and key:
        try:
            return search_torznab(query)
        except Exception as error:
            sys.stderr.write("[indexer] torznab: %s\n" % error)
            return []
    try:
        return search_torrents_csv(query)
    except Exception as error:
        sys.stderr.write("[indexer] torrents-csv: %s\n" % error)
        return []


# ---------- TorBox ----------

def torbox(key, method, path, params=None, fields=None, timeout=10):
    url = "https://api.torbox.app/v1/api/" + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    headers = {"Authorization": "Bearer " + key, "User-Agent": "blob-music/0.1"}
    data = None
    if fields is not None:
        boundary = "blobmusic-" + uuid.uuid4().hex
        chunks = []
        for name, value in fields.items():
            chunks.append("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n"
                          % (boundary, name, value))
        chunks.append("--%s--\r\n" % boundary)
        data = "".join(chunks).encode()
        headers["Content-Type"] = "multipart/form-data; boundary=" + boundary
    request = urllib.request.Request(url, method=method, headers=headers, data=data)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            status = response.status
            payload = json.load(response)
    except urllib.error.HTTPError as error:
        status = error.code
        try:
            payload = json.load(error)
        except Exception:
            payload = {}
    except Exception:
        return 0, {}
    return status, payload


def trigger_background_add(key, info_hash):
    """Añade el torrent sin esperar: con el plan de pago estará listo luego."""
    def worker():
        try:
            torbox(key, "POST", "torrents/createtorrent", fields={
                "magnet": "magnet:?xt=urn:btih:" + info_hash,
                "seed": "3",
            })
        except Exception as error:
            sys.stderr.write("[indexer] add %s: %s\n" % (info_hash[:8], error))

    threading.Thread(target=worker, daemon=True).start()


def add_cached(key, info_hash):
    """Devuelve torrent_id solo si ya está cacheado (respuesta en segundos)."""
    status, payload = torbox(key, "POST", "torrents/createtorrent", fields={
        "magnet": "magnet:?xt=urn:btih:" + info_hash,
        "add_only_if_cached": "true",
        "seed": "3",
    })
    if 200 <= status < 300:
        return (payload.get("data") or {}).get("torrent_id")
    return None


def torrent_files(key, torrent_id):
    status, payload = torbox(key, "GET", "torrents/mylist",
                             params={"id": torrent_id, "bypass_cache": "true"})
    if not 200 <= status < 300:
        return []
    data = payload.get("data")
    if isinstance(data, list):
        data = data[0] if data else {}
    return (data or {}).get("files") or []


def download_url(key, torrent_id, file_id):
    status, payload = torbox(key, "GET", "torrents/requestdl", params={
        "token": key, "torrent_id": torrent_id, "file_id": file_id,
        "redirect": "false",
    })
    if 200 <= status < 300:
        return payload.get("data")
    return None


def library_index(key):
    """Torrents que ya están en la cuenta de TorBox, cacheados unos minutos."""
    cache_key = "mylist:" + hashlib.sha1(key.encode()).hexdigest()[:10]
    cached = _library_cache.get(cache_key)
    if cached and time.time() - cached[0] < 90:
        return cached[1]
    status, payload = torbox(key, "GET", "torrents/mylist",
                             params={"bypass_cache": "true"}, timeout=15)
    torrents = payload.get("data") if 200 <= status < 300 else []
    if not isinstance(torrents, list):
        torrents = []
    _library_cache[cache_key] = (time.time(), torrents)
    if not torrents:
        sys.stderr.write("[indexer] biblioteca TorBox vacía o inaccesible\n")
    return torrents


def library_streams(key, artist, title, deadline):
    """Busca la pista entre lo ya descargado en TorBox. Instantáneo y siempre disponible."""
    if not key:
        return []
    artist_norm = normalize(artist)
    title_norm = normalize(title)
    streams = []
    for torrent in library_index(key):
        if time.monotonic() > deadline or len(streams) >= 3:
            break
        torrent_norm = normalize(torrent.get("name") or "")
        for file in torrent.get("files") or []:
            name = file.get("name") or file.get("short_name") or ""
            if extension(name) not in AUDIO_EXT:
                continue
            name_norm = normalize(name)
            if title_norm not in name_norm:
                continue
            if artist_norm and artist_norm not in name_norm and artist_norm not in torrent_norm:
                continue
            url = download_url(key, torrent.get("id"), file.get("id"))
            if not url:
                continue
            quality = quality_from_text(name) or {}
            if file.get("size"):
                quality["sizeBytes"] = file["size"]
            token = register_media(url, file.get("short_name") or name)
            entry = {
                "url": "http://127.0.0.1:%d/media/%s.%s"
                       % (PORT, token, extension(name) or "bin"),
                "name": "TorBox library",
                "title": "cached · " + name[:80],
                "behaviorHints": {"filename": name},
            }
            if quality:
                entry["quality"] = {k: v for k, v in quality.items() if v}
            entry["_seeders"] = 10 ** 6
            streams.append(entry)
            break
    return streams


# ---------- calidad ----------

def quality_from_text(text):
    low = text.lower()
    if ("24bit" in low or "24-bit" in low or "hi-res" in low or "hires" in low
            or "24-96" in low or "24/96" in low or "24 96" in low):
        return {"codec": "flac", "bitDepth": 24}
    if "flac" in low or "lossless" in low:
        return {"codec": "flac", "bitDepth": 16}
    if "320" in low:
        return {"codec": "mp3", "bitrateKbps": 320}
    if "v0" in low or "vbr" in low:
        return {"codec": "mp3", "bitrateKbps": 256}
    if "aac" in low or "m4a" in low:
        return {"codec": "aac", "bitrateKbps": 256}
    return None


def register_media(url, filename):
    """Registra la URL de TorBox y devuelve un token para el proxy local."""
    token = hashlib.sha1((url + "|" + filename).encode()).hexdigest()[:20]
    MEDIA[token] = (url, filename)
    if len(MEDIA) > 512:
        MEDIA.clear()
        MEDIA[token] = (url, filename)
    return token


def extension(name):
    return name.rsplit(".", 1)[-1].lower() if "." in name else ""


# ---------- resolución ----------

def resolve_torrent(key, torrent, artist, title, deadline):
    """Entra al torrent y devuelve streams para los archivos que son la pista."""
    if time.monotonic() > deadline:
        return []
    torrent_id = add_cached(key, torrent["infoHash"])
    if not torrent_id:
        # No está cacheado: solo se ofrece si el nombre del release contiene la
        # pista. Un álbum sin caché no se puede verificar sin descargarlo.
        if normalize(title) and normalize(title) in normalize(torrent["name"]):
            trigger_background_add(key, torrent["infoHash"])
            return [{
                "infoHash": torrent["infoHash"],
                "name": "TorBox",
                "title": "preparing in TorBox · " + torrent["name"][:80],
                "behaviorHints": {"filename": torrent["name"]},
            }]
        return []

    files = torrent_files(key, torrent_id)
    track_norm = normalize(title)
    artist_norm = normalize(artist)

    candidates = []
    for index, file in enumerate(files):
        name = file.get("name") or file.get("short_name") or ""
        if extension(name) not in AUDIO_EXT:
            continue
        name_norm = normalize(name)
        if track_norm and track_norm not in name_norm:
            continue
        # Si el torrent es de un artista distinto, no vale como "esa pista".
        if artist_norm and artist_norm not in normalize(torrent["name"]) and artist_norm not in name_norm:
            continue
        candidates.append((index, file, name))

    streams = []
    for _, file, name in candidates[:2]:
        if time.monotonic() > deadline:
            break
        url = download_url(key, torrent_id, file.get("id"))
        if not url:
            continue
        quality = quality_from_text(torrent["name"] + " " + name) or {}
        if file.get("size"):
            quality["sizeBytes"] = file["size"]
        token = register_media(url, file.get("short_name") or name)
        entry = {
            # TorBox entrega `application/octet-stream`: AVPlayer necesita el
            # tipo correcto, así que se sirve a través del proxy del plugin.
            "url": "http://127.0.0.1:%d/media/%s.%s"
                   % (PORT, token, extension(name) or "bin"),
            "name": "TorBox",
            "title": "%s · %s" % (torrent["name"][:70], file.get("short_name") or name),
            "behaviorHints": {"filename": file.get("name") or name},
        }
        if quality:
            entry["quality"] = {k: v for k, v in quality.items() if v}
        entry["_seeders"] = torrent["seeders"]
        streams.append(entry)
    return streams


def streams_for(raw_id, key, deadline):
    artist, title = decode_track_id(raw_id)
    if not title:
        return []

    queries = ["%s %s" % (artist, title), "%s %s flac" % (artist, title), artist]
    merged = {}
    for query in [q.strip() for q in queries if q.strip()]:
        for result in search(query):
            current = merged.get(result["infoHash"])
            if current is None or result["seeders"] > current["seeders"]:
                merged[result["infoHash"]] = result

    artist_norm = normalize(artist)
    title_norm = normalize(title)

    # torrents-csv es difuso: "Adela" trae un documental de 1978 y un libro de
    # ética. Solo pasan los releases cuyo nombre contiene al artista.
    plausible = [r for r in merged.values()
                 if (artist_norm and artist_norm in normalize(r["name"]))
                 or (title_norm and title_norm in normalize(r["name"]))]
    if not plausible:
        return []

    ranked = sorted(plausible, key=lambda r: r["seeders"], reverse=True)[:MAX_TORRENTS]

    if not key:
        # Sin debrid solo se puede listar el hash, nunca reproducir.
        ranked = [r for r in ranked if artist_norm in normalize(r["name"])] or ranked
        return [{
            "infoHash": result["infoHash"],
            "name": "TorBox",
            "title": "configura TorBox en la página del indexer · " + result["name"][:90],
            "behaviorHints": {"filename": result["name"]},
        } for result in ranked]

    streams = library_streams(key, artist, title, deadline)
    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = [pool.submit(resolve_torrent, key, torrent, artist, title, deadline)
                   for torrent in ranked]
        for future in futures:
            try:
                streams.extend(future.result())
            except Exception as error:
                sys.stderr.write("[indexer] resolve: %s\n" % error)

    # Sin coincidencia de archivo no se inventan fuentes: mejor vacío y honesto.
    if not streams:
        return []

    streams.sort(key=lambda s: (
        0 if (s.get("quality") or {}).get("codec") == "flac" else 1,
        -(s.get("_seeders") or 0)))
    for stream in streams:
        stream.pop("_seeders", None)
    return streams


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[indexer] " + fmt % args + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _media(self, token):
        url, filename = MEDIA.get(token, (None, None))
        if not url:
            return self._json({"error": "token desconocido"}, 404)

        ext = extension(filename)
        upstream = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
        upstream = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
        range_header = self.headers.get("Range")
        if range_header:
            upstream.add_header("Range", range_header)

        try:
            response = urllib.request.urlopen(upstream, timeout=30)
        except Exception as error:
            sys.stderr.write("[indexer] proxy: %s\n" % error)
            return self._json({"error": "no se pudo abrir"}, 502)

        status = 200
        try:
            status = response.status
        except Exception:
            pass

        self.send_response(status)
        self.send_header("Content-Type", CONTENT_TYPES.get(ext, "application/octet-stream"))
        self.send_header("Accept-Ranges", "bytes")
        for header in ("Content-Length", "Content-Range"):
            value = response.headers.get(header)
            if value:
                self.send_header(header, value)
        self.end_headers()

        try:
            while True:
                chunk = response.read(65536)
                if not chunk:
                    break
                self.wfile.write(chunk)
        except Exception:
            pass
        finally:
            response.close()

    def do_HEAD(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]
        if len(parts) >= 2 and parts[0] == "media":
            url, filename = MEDIA.get(parts[1].split(".")[0], (None, None))
            if not url:
                return self._json({"error": "token desconocido"}, 404)
            ext = extension(filename)
            request = urllib.request.Request(url, method="HEAD",
                                             headers={"User-Agent": "blob-music/0.1"})
            try:
                with urllib.request.urlopen(request, timeout=10) as response:
                    self.send_response(200)
                    self.send_header("Content-Type", CONTENT_TYPES.get(ext, "application/octet-stream"))
                    self.send_header("Accept-Ranges", "bytes")
                    length = response.headers.get("Content-Length")
                    if length:
                        self.send_header("Content-Length", length)
                    self.end_headers()
                    return
            except Exception:
                pass
            return self._json({"error": "no se pudo abrir"}, 502)
        self._json({"error": "not found"}, 404)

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

        if path in ("/", "/index.html"):
            return self._html(config_page())

        if len(parts) >= 2 and parts[0] == "media":
            return self._media(parts[1].split(".")[0])

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if len(parts) >= 3 and parts[0] == "stream":
            raw_id = parts[2].removesuffix(".json")
            deadline = time.monotonic() + BUDGET_SECONDS
            try:
                streams = streams_for(raw_id, torbox_key(), deadline)
            except Exception as error:
                sys.stderr.write("[indexer] error: %s\n" % error)
                streams = []
            return self._json({"streams": streams})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    base, key = torznab()
    backend = "torznab" if base and key else "torrents-csv"
    print(f"plugin indexer en http://127.0.0.1:{PORT}/manifest.json (backend: {backend})")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
