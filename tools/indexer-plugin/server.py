#!/usr/bin/env python3
"""Plugin indexer: convierte una pista del catálogo en fuentes reproducibles.

Toma `deezer:track:<id>`, pregunta a Deezer por artista y título, busca esa
consulta en el índice de torrents y devuelve streams. Si el usuario configuró
su clave de TorBox en el plugin (`X-Blob-Config`), cada torrent se resuelve a
una URL HTTPS directa y el cliente no necesita saber nada de debrid. Sin clave
—o si TorBox falla— se devuelve el `infoHash` con un título que explica qué
falta configurar.

Backends de búsqueda:
  * Torznab (Prowlarr / Jackett) si defines TORZNAB_URL y TORZNAB_APIKEY.
  * torrents-csv (índice DHT público) por defecto.

    python3 tools/indexer-plugin/server.py [puerto]
"""
import base64
import concurrent.futures
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8791
TORZNAB_URL = os.environ.get("TORZNAB_URL", "").rstrip("/")
TORZNAB_KEY = os.environ.get("TORZNAB_APIKEY", "")
MAX_RESULTS = int(os.environ.get("INDEXER_MAX_RESULTS", "12"))
# Cuántos torrents se intentan resolver con TorBox por petición: cada intento
# son varias llamadas a su API y el cliente espera como máximo unos segundos.
DEBRID_ATTEMPTS = int(os.environ.get("INDEXER_DEBRID_ATTEMPTS", "2"))
TORBOX_TIMEOUT = float(os.environ.get("INDEXER_TORBOX_TIMEOUT", "6"))

TORBOX_API = "https://api.torbox.app/v1/api"
CONFIG_HEADER = "X-Blob-Config"
CONFIG_KEY = "torbox_api_key"

AUDIO_EXT = {"flac", "alac", "m4a", "mp3", "wav", "aiff", "aif", "opus", "ogg"}
VIDEO_EXT = {"mp4", "mkv", "webm", "mov", "m4v"}

MANIFEST = {
    "id": "org.blobmusic.indexer",
    "version": "1.1.0",
    "name": "Indexer de torrents",
    "description": "Busca torrents para una pista y los entrega resueltos con tu debrid",
    "resources": ["stream"],
    "types": ["track"],
    "idPrefixes": ["deezer:"],
    "config": [
        {
            "key": CONFIG_KEY,
            "label": "TorBox API key",
            "secret": True,
            "required": False,
            "placeholder": "clave de torbox.app",
        }
    ],
}

_cache = {}


class DebridFailure(Exception):
    """TorBox respondió algo que impide devolver una URL reproducible."""


def fetch_json(url, timeout=10):
    if url in _cache:
        return _cache[url]
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        payload = json.load(response)
    _cache[url] = payload
    if len(_cache) > 128:
        _cache.clear()
    return payload


# MARK: - configuración del plugin


def plugin_config(handler):
    """Lee `X-Blob-Config` (JSON en base64). Cualquier problema devuelve {}:
    una cabecera inválida nunca debe tumbar la petición."""
    raw = (handler.headers.get(CONFIG_HEADER) or "").strip()
    if not raw:
        return {}
    try:
        payload = json.loads(base64.b64decode(raw).decode("utf-8"))
    except Exception:
        sys.stderr.write("[indexer] cabecera X-Blob-Config inválida\n")
        return {}
    return payload if isinstance(payload, dict) else {}


# MARK: - TorBox


def _message(payload):
    for key in ("detail", "error"):
        value = payload.get(key)
        if isinstance(value, str) and value.strip():
            return value.strip()
    return ""


def _torbox_call(key, method, path, query=None, fields=None, timeout=None):
    url = TORBOX_API + path
    if query:
        url += "?" + urllib.parse.urlencode(query)
    headers = {"Authorization": "Bearer " + key, "User-Agent": "blob-music/0.1"}
    body = None
    if fields is not None:
        boundary = "blobmusic-boundary"
        chunks = []
        for name, value in fields:
            chunks.append(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n"
                           % (boundary, name, value)).encode("utf-8"))
        chunks.append(("--%s--\r\n" % boundary).encode("utf-8"))
        body = b"".join(chunks)
        headers["Content-Type"] = "multipart/form-data; boundary=" + boundary

    request = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout or TORBOX_TIMEOUT) as response:
            status, raw = response.status, response.read()
    except urllib.error.HTTPError as error:
        status, raw = error.code, error.read()
    except Exception as error:
        raise DebridFailure("sin conexión con TorBox (%s)" % error)

    try:
        payload = json.loads(raw.decode("utf-8") or "{}")
    except Exception:
        payload = {}
    return status, payload if isinstance(payload, dict) else {}


def _check_auth(status, payload):
    if status in (401, 403):
        raise DebridFailure("TorBox rechazó la clave")
    if status == 429:
        raise DebridFailure("TorBox: límite de peticiones")


def torbox_list(key, torrent_id=None):
    query = [("bypass_cache", "true")]
    if torrent_id is not None:
        query.append(("id", str(torrent_id)))
    status, payload = _torbox_call(key, "GET", "/torrents/mylist", query=query)
    _check_auth(status, payload)
    if not (200 <= status < 300) or not payload.get("success"):
        raise DebridFailure(_message(payload) or "mylist HTTP %d" % status)
    data = payload.get("data")
    if isinstance(data, dict):
        return [data]
    return [item for item in (data or []) if isinstance(item, dict)]


def _add(key, info_hash, cached_only):
    """Añade el magnet. Con `cached_only` responde None si TorBox no lo tiene
    cacheado, para poder reintentar sin exigir la caché."""
    fields = [("magnet", "magnet:?xt=urn:btih:" + info_hash), ("seed", "3")]
    if cached_only:
        fields.append(("add_only_if_cached", "true"))

    status, payload = _torbox_call(key, "POST", "/torrents/createtorrent", fields=fields)
    _check_auth(status, payload)

    message = _message(payload)
    if cached_only and (status == 404 or "CACH" in message.upper()):
        return None

    data = payload.get("data") or {}
    if 200 <= status < 300 and isinstance(data, dict) and data.get("torrent_id") is not None:
        return int(data["torrent_id"])

    duplicate = status == 409 or "DUPLICATE" in ((payload.get("error") or "") + message).upper()
    if duplicate:
        for torrent in torbox_list(key):
            if (torrent.get("hash") or "").lower() == info_hash.lower():
                return int(torrent["id"])
        raise DebridFailure("TorBox: torrent duplicado pero no aparece en la lista")

    raise DebridFailure(message or "createtorrent HTTP %d" % status)


def _extension(file):
    name = file.get("short_name") or file.get("name") or ""
    return name.rsplit(".", 1)[-1].lower() if "." in name else ""


def _pick_file(files):
    def is_audio(file):
        return _extension(file) in AUDIO_EXT or (file.get("mimetype") or "").startswith("audio/")

    def is_video(file):
        return _extension(file) in VIDEO_EXT or (file.get("mimetype") or "").startswith("video/")

    for file in files:
        if is_audio(file):
            return file
    for file in files:
        if is_video(file):
            return file
    sized = [file for file in files if file.get("size")]
    if sized:
        return max(sized, key=lambda file: file.get("size") or 0)
    return files[0] if files else None


def _ready(torrent):
    if torrent.get("download_present") or torrent.get("download_finished"):
        return True
    state = (torrent.get("download_state") or "").lower()
    return state in ("cached", "completed", "uploading", "downloaded", "finished")


def torbox_download_url(key, torrent_id, file_id):
    query = [
        ("token", key),
        ("torrent_id", str(torrent_id)),
        ("file_id", str(file_id)),
        # redirect=false: con true TorBox responde 302 y perdemos el JSON.
        ("redirect", "false"),
    ]
    status, payload = _torbox_call(key, "GET", "/torrents/requestdl", query=query)
    _check_auth(status, payload)
    if not (200 <= status < 300) or not payload.get("success"):
        raise DebridFailure(_message(payload) or "requestdl HTTP %d" % status)
    link = payload.get("data")
    if isinstance(link, dict):
        link = link.get("url")
    if not isinstance(link, str) or not link.startswith("http"):
        raise DebridFailure("requestdl sin enlace")
    return link


def torbox_resolve(key, info_hash):
    """Torrent cacheado → URL; si no está cacheado se añade y, si TorBox ya
    tiene los archivos, se pide el enlace. Devuelve la URL o lanza."""
    torrent_id = _add(key, info_hash, cached_only=True)
    if torrent_id is None:
        torrent_id = _add(key, info_hash, cached_only=False)

    torrents = torbox_list(key, torrent_id)
    if not torrents:
        raise DebridFailure("TorBox no tiene el torrent")
    torrent = torrents[0]
    if not _ready(torrent):
        progress = torrent.get("progress")
        suffix = " (%d%%)" % progress if isinstance(progress, (int, float)) else ""
        raise DebridFailure("TorBox aún descarga%s" % suffix)

    files = [file for file in (torrent.get("files") or []) if isinstance(file, dict)]
    file = _pick_file(files)
    if not file or file.get("id") is None:
        raise DebridFailure("el torrent no tiene archivos reproducibles")
    return torbox_download_url(key, torrent_id, int(file["id"]))


# MARK: - búsqueda


def track_query(track_id):
    """Pregunta a Deezer por artista y título de la pista."""
    try:
        payload = fetch_json("https://api.deezer.com/track/" + urllib.parse.quote(track_id))
    except Exception as error:
        sys.stderr.write("[indexer] deezer lookup failed: %s\n" % error)
        return None
    if not payload or payload.get("error"):
        return None
    artist = (payload.get("artist") or {}).get("name") or ""
    title = payload.get("title") or ""
    if not title:
        return None
    return (artist + " " + title).strip()


def quality_score(quality):
    """Orden aproximado de atractivo (mismo criterio que la Quality Ladder):
    primero lossless y bit depth, luego bitrate. Decide qué torrents se
    intentan resolver con el debrid cuando hay más que intentos."""
    if not quality:
        return 0
    lossless = 1_000_000 if quality.get("codec") in ("flac", "alac", "wav", "aiff") else 0
    depth = quality.get("bitDepth") or 0
    kbps = quality.get("bitrateKbps") or 0
    return lossless + depth * 1_000 + kbps // 32


def quality_from_name(name):
    """Adivina la calidad a partir del nombre del release."""
    low = name.lower()
    if "24bit" in low or "24-bit" in low or "hi-res" in low or "hires" in low:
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


def search_torrents_csv(query):
    url = "https://torrents-csv.com/service/search?" + urllib.parse.urlencode(
        {"q": query, "size": MAX_RESULTS})
    payload = fetch_json(url)
    results = []
    for entry in payload.get("torrents", []):
        info_hash = (entry.get("infohash") or "").lower()
        if len(info_hash) != 40:
            continue
        results.append({
            "infoHash": info_hash,
            "name": entry.get("name") or "",
            "size": entry.get("size_bytes") or 0,
            "seeders": entry.get("seeders") or 0,
        })
    return results


def search_torznab(query):
    url = "%s/api?%s" % (TORZNAB_URL, urllib.parse.urlencode(
        {"t": "search", "q": query, "apikey": TORZNAB_KEY, "limit": MAX_RESULTS}))
    request = urllib.request.Request(url, headers={"User-Agent": "blob-music/0.1"})
    with urllib.request.urlopen(request, timeout=12) as response:
        root = ET.fromstring(response.read())

    ns = {"torznab": "http://torznab.com/schemas/2015/feed"}
    results = []
    for item in root.iter("item"):
        title = (item.findtext("title") or "").strip()
        magnet = ""
        enclosure = item.find("enclosure")
        if enclosure is not None:
            magnet = enclosure.get("url") or ""
        for link in item.findall("link"):
            if (link.text or "").startswith("magnet:"):
                magnet = link.text
        for attr in item.findall("torznab:attr", ns):
            if attr.get("name") == "magneturl" and attr.get("value"):
                magnet = attr.get("value")

        match = re.search(r"btih:([a-fA-F0-9]{40})", magnet)
        if not match:
            continue
        size = 0
        try:
            size = int(item.findtext("size") or 0)
        except ValueError:
            pass
        seeders = 0
        for attr in item.findall("torznab:attr", ns):
            if attr.get("name") == "seeders":
                try:
                    seeders = int(attr.get("value") or 0)
                except ValueError:
                    pass
        results.append({"infoHash": match.group(1).lower(), "name": title,
                        "size": size, "seeders": seeders})
    return results


def query_terms(track_id):
    """Devuelve (artista, título) para poder buscar por pista y por artista."""
    try:
        payload = fetch_json("https://api.deezer.com/track/" + urllib.parse.quote(track_id))
    except Exception:
        return None, None
    if not payload or payload.get("error"):
        return None, None
    return ((payload.get("artist") or {}).get("name") or "",
            payload.get("title") or "")


def search(query):
    if TORZNAB_URL and TORZNAB_KEY:
        try:
            return search_torznab(query)
        except Exception as error:
            sys.stderr.write("[indexer] torznab failed: %s\n" % error)
            return []
    try:
        return search_torrents_csv(query)
    except Exception as error:
        sys.stderr.write("[indexer] torrents-csv failed: %s\n" % error)
        return []


def _entry(name, base_title, quality, size):
    entry = {"name": "TorBox", "title": base_title,
             "behaviorHints": {"filename": name}}
    if quality:
        quality = dict(quality)
        quality["sizeBytes"] = size or None
        entry["quality"] = {key: value for key, value in quality.items() if value is not None}
    return entry


def streams_for(track_id, config):
    artist, title = query_terms(track_id)
    if not title:
        return []

    queries = ["%s %s" % (artist, title), "%s %s flac" % (artist, title), artist]
    merged = {}
    for query in [q for q in queries if q.strip()]:
        for candidate in search(query):
            key = candidate["infoHash"]
            if key not in merged or candidate["seeders"] > merged[key]["seeders"]:
                merged[key] = candidate

    debrid_key = (config.get(CONFIG_KEY) or "").strip()
    # Los intentos de debrid se gastan en los releases más atractivos: si se
    # resolvieran por seeders, el mejor FLAC podía quedarse sin URL.
    ranked = sorted(
        merged.values(),
        key=lambda r: (quality_score(quality_from_name(r["name"])), r["seeders"]),
        reverse=True,
    )
    # Las resoluciones van en paralelo: cada una son tres llamadas a TorBox y el
    # cliente espera pocos segundos por la respuesta completa.
    attempts = ranked[:min(DEBRID_ATTEMPTS, MAX_RESULTS)] if debrid_key else []
    urls = {}
    errors = {}
    if attempts:
        with concurrent.futures.ThreadPoolExecutor(max_workers=len(attempts)) as pool:
            futures = {
                pool.submit(torbox_resolve, debrid_key, result["infoHash"]): result["infoHash"]
                for result in attempts
            }
            for future, info_hash in futures.items():
                try:
                    urls[info_hash] = future.result()
                except DebridFailure as error:
                    errors[info_hash] = str(error)
                except Exception as error:  # nunca tumbar la respuesta por un torrent
                    errors[info_hash] = str(error)

    streams = []
    for result in ranked[:MAX_RESULTS]:
        quality = quality_from_name(result["name"])
        # Si el release no nombra la pista, es un álbum o una colección: se
        # etiqueta así para que el usuario sepa que puede sonar otra canción.
        is_track_release = title.lower() in result["name"].lower()
        label = ("" if is_track_release else "álbum: ") + result["name"][:110]
        entry = _entry(result["name"], label, quality, result["size"])
        info_hash = result["infoHash"]

        if not debrid_key:
            entry["infoHash"] = info_hash
            entry["title"] = "configura TorBox en el plugin (Ajustes) · " + label
        elif info_hash in urls:
            entry["url"] = urls[info_hash]
        elif info_hash in errors:
            entry["infoHash"] = info_hash
            entry["title"] = "TorBox: %s · %s" % (errors[info_hash][:90], label)
        else:
            entry["infoHash"] = info_hash
            entry["title"] = "TorBox: no consultado (límite por petición) · " + label
        streams.append(entry)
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

    def do_GET(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if len(parts) >= 3 and parts[0] == "stream":
            track_id = parts[2].removesuffix(".json").removeprefix("deezer:track:")
            return self._json({"streams": streams_for(track_id, plugin_config(self))})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    backend = "torznab" if TORZNAB_URL and TORZNAB_KEY else "torrents-csv"
    print(f"plugin indexer en http://127.0.0.1:{PORT}/manifest.json (backend: {backend})")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
