#!/usr/bin/env python3
"""Plugin indexer de audio.

Se comporta como Torrentio, pero por pista: recibe un id del catálogo
(`lastfm:<base64(artista|título)>`), busca torrents, entra al torrent y
devuelve **el archivo de audio que coincide con la pista**, ya resuelto a una
URL de descarga con el debrid configurado en este plugin.

Eso es lo que un addon de Stremio hace con `infoHash` + `fileIdx` +
`behaviorHints.filename`: aquí se resuelve de este lado para que la app solo
reciba URLs reproducibles.

Config (Ajustes → Plugins → este plugin):
  torbox_api_key   obligatorio para reproducir; sin él solo se listan hashes.
Backend de búsqueda:
  TORZNAB_URL + TORZNAB_APIKEY  (Prowlarr/Jackett)   ó torrents-csv por defecto.

    python3 tools/indexer-plugin/server.py [puerto]
"""
import base64
import hashlib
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
TORZNAB_URL = os.environ.get("TORZNAB_URL", "").rstrip("/")
TORZNAB_KEY = os.environ.get("TORZNAB_APIKEY", "")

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

ENV_TORBOX = os.environ.get("TORBOX_API_KEY", "")
MAX_TORRENTS = int(os.environ.get("INDEXER_MAX_TORRENTS", "6"))
BUDGET_SECONDS = float(os.environ.get("INDEXER_BUDGET", "12"))
AUDIO_EXT = {"flac", "alac", "m4a", "mp3", "wav", "aiff", "aif", "opus", "ogg"}

MANIFEST = {
    "id": "org.blobmusic.indexer",
    "version": "3.0.0",
    "name": "Indexer de audio",
    "description": "Busca la pista en Soulseek y torrents, y la entrega resuelta",
    "resources": ["stream"],
    "types": ["track"],
    "idPrefixes": ["lastfm:"],
    "config": [
        {"key": "torbox_api_key", "label": "TorBox API key", "secret": True,
         "required": False, "placeholder": "torbox.app/settings"},
        {"key": "slskd_url", "label": "slskd URL", "secret": False,
         "required": False, "placeholder": "http://127.0.0.1:5030"},
        {"key": "slskd_api_key", "label": "slskd API key", "secret": True,
         "required": False, "placeholder": "slskd → Ajustes → Web/API"},
        {"key": "slskd_downloads", "label": "Carpeta de descargas de slskd",
         "secret": False, "required": False, "placeholder": "/ruta/a/slskd/downloads"},
    ],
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

def plugin_config(headers):
    raw = headers.get("X-Blob-Config")
    if not raw:
        return {}
    try:
        return json.loads(base64.b64decode(raw + "===").decode()) or {}
    except Exception:
        return {}


def torbox_key(headers):
    return (plugin_config(headers).get("torbox_api_key") or ENV_TORBOX or "").strip()


# ---------- ids ----------

def decode_track_id(raw):
    """`lastfm:<b64url(artista|título)>` → (artista, título)."""
    token = raw.split(":", 1)[1] if raw.startswith("lastfm:") else ""
    if not token:
        return None, None
    try:
        decoded = base64.urlsafe_b64decode(token + "=" * (-len(token) % 4)).decode()
        artist, title = decoded.split("|", 1)
        return artist.strip(), title.strip()
    except Exception:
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
    url = "%s/api?%s" % (TORZNAB_URL, urllib.parse.urlencode(
        {"t": "search", "q": query, "apikey": TORZNAB_KEY, "limit": 25}))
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
    if TORZNAB_URL and TORZNAB_KEY:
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
                "name": "Tu biblioteca",
                "title": "ya descargado en TorBox · " + name[:80],
                "behaviorHints": {"filename": name},
            }
            if quality:
                entry["quality"] = {k: v for k, v in quality.items() if v}
            entry["_seeders"] = 10 ** 6
            streams.append(entry)
            break
    return streams


# ---------- Soulseek (slskd) ----------

_soulseek_searches = {}
_soulseek_downloads = {}
_soulseek_paths = {}


def soulseek_settings(cfg):
    base = (cfg.get("slskd_url") or os.environ.get("SLKSD_URL") or "").strip().rstrip("/")
    key = (cfg.get("slskd_api_key") or os.environ.get("SLKSD_API_KEY") or "").strip()
    folder = (cfg.get("slskd_downloads") or os.environ.get("SLKSD_DOWNLOADS") or "").strip()
    return base, key, folder


def slskd_call(base, key, method, path, payload=None, timeout=12):
    url = "%s/api/v0/%s" % (base, path)
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(url, method=method, data=data, headers={
        "X-API-Key": key, "Content-Type": "application/json",
        "Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = response.read()
            return response.status, (json.loads(body) if body.strip() else None)
    except urllib.error.HTTPError as error:
        return error.code, None
    except Exception as error:
        sys.stderr.write("[indexer] slskd: %s\n" % error)
        return 0, None


def soulseek_candidates(base, key, artist, title, deadline):
    """Busca en Soulseek y devuelve los archivos que son la pista, mejor primero."""
    term = ("%s %s" % (artist, title)).strip()
    cached = _soulseek_searches.get(term)
    if cached and time.time() - cached[0] < 300:
        search_id = cached[1]
    else:
        status, data = slskd_call(base, key, "POST", "searches", {
            "searchText": term, "searchTimeout": 4000,
            "responseLimit": 40, "filterResponses": True})
        if not data or not data.get("id"):
            return []
        search_id = data["id"]
        _soulseek_searches[term] = (time.time(), search_id)

    while True:
        status, data = slskd_call(base, key, "GET", "searches/%s" % search_id)
        state = (data or {}).get("state") or ""
        if "Completed" in state or "Cancelled" in state or time.monotonic() > deadline:
            break
        time.sleep(0.4)

    status, data = slskd_call(base, key, "GET", "searches/%s/responses" % search_id)
    responses = data if isinstance(data, list) else []

    artist_norm = normalize(artist)
    title_norm = normalize(title)
    picks = []
    for response in responses:
        queue = response.get("queueLength") or 0
        slot = bool(response.get("hasFreeUploadSlot"))
        for file in response.get("files") or []:
            name = file.get("filename") or ""
            ext = extension(name)
            if ext not in AUDIO_EXT:
                continue
            norm = normalize(name)
            if title_norm and title_norm not in norm:
                continue
            if artist_norm and artist_norm not in norm:
                continue
            depth = file.get("bitDepth") or 0
            rate = file.get("bitRate") or 0
            if ext == "flac":
                score = 100 if depth >= 24 else 90
            elif ext == "alac":
                score = 85
            elif ext == "mp3":
                score = 70 if rate >= 320 else 60 if rate >= 192 else 45
            elif ext in ("m4a", "aac"):
                score = 55
            elif ext == "opus":
                score = 50
            else:
                score = 40
            picks.append({"score": score, "slot": slot, "queue": queue,
                          "username": response.get("username") or "",
                          "filename": name, "size": file.get("size") or 0,
                          "bitDepth": depth, "bitRate": rate})
    picks.sort(key=lambda p: (p["score"], p["slot"], -p["queue"]), reverse=True)
    return picks[:2]


def local_path_for(folder, filename):
    if not folder:
        return None
    if filename in _soulseek_paths:
        return _soulseek_paths[filename]
    candidate = os.path.join(folder, filename.lstrip("/\\"))
    if os.path.exists(candidate):
        _soulseek_paths[filename] = candidate
        return candidate
    base = os.path.basename(filename)
    for root, _, files in os.walk(folder):
        if base in files:
            found = os.path.join(root, base)
            _soulseek_paths[filename] = found
            return found
    return None


def soulseek_progress(base, key, folder, pending, track_id):
    status, data = slskd_call(
        base, key, "GET",
        "transfers/downloads/" + urllib.parse.quote(pending["username"], safe=""))
    files = []
    for directory in (data or {}).get("directories") or []:
        files.extend(directory.get("files") or [])
    target = next((f for f in files if f.get("filename") == pending["filename"]), None)
    if not target:
        return []

    state = target.get("state") or ""
    transferred = target.get("bytesTransferred") or 0
    total = target.get("size") or pending.get("size") or 1

    if "Succeeded" in state:
        path = local_path_for(folder, pending["filename"])
        if not path:
            return [{"name": "Soulseek",
                     "title": "descargado, pero slskd_downloads no apunta a la carpeta"}]
        token = register_local(path)
        quality = quality_from_text(pending["filename"]) or {}
        if pending.get("size"):
            quality["sizeBytes"] = pending["size"]
        if pending.get("bitDepth"):
            quality["bitDepth"] = pending["bitDepth"]
        entry = {
            "url": "http://127.0.0.1:%d/media/%s.%s"
                   % (PORT, token, extension(pending["filename"]) or "bin"),
            "name": "Soulseek",
            "title": "descargado de Soulseek · " + os.path.basename(pending["filename"]),
            "behaviorHints": {"filename": pending["filename"]},
        }
        if quality:
            entry["quality"] = {k: v for k, v in quality.items() if v}
        return [entry]

    if "Errored" in state or "Cancelled" in state:
        _soulseek_downloads.pop(track_id, None)
        return [{"name": "Soulseek",
                 "title": "falló la descarga · vuelve a intentar"}]

    percent = int(100 * transferred / max(total, 1))
    return [{"name": "Soulseek",
             "title": "descargando %d%% · %s"
                      % (percent, os.path.basename(pending["filename"]))}]


def soulseek_streams(cfg, artist, title, track_id, deadline):
    base, key, folder = soulseek_settings(cfg)
    if not base or not key:
        return []

    pending = _soulseek_downloads.get(track_id)
    if pending:
        return soulseek_progress(base, key, folder, pending, track_id)

    if time.monotonic() > deadline:
        return []
    picks = soulseek_candidates(base, key, artist, title, deadline)
    if not picks:
        return []

    pick = picks[0]
    status, data = slskd_call(
        base, key, "POST",
        "transfers/downloads/" + urllib.parse.quote(pick["username"], safe=""),
        [{"filename": pick["filename"], "size": pick["size"]}])
    if not 200 <= status < 300:
        return [{"name": "Soulseek",
                 "title": "slskd rechazó la descarga · revisa la sesión"}]

    _soulseek_downloads[track_id] = pick
    return [{"name": "Soulseek",
             "title": "descargando · " + os.path.basename(pick["filename"])}]


# ---------- calidad ----------

def quality_from_text(text):
    low = text.lower()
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


def register_media(url, filename):
    """Registra la URL de TorBox y devuelve un token para el proxy local."""
    token = hashlib.sha1((url + "|" + filename).encode()).hexdigest()[:20]
    MEDIA[token] = (url, filename, None)
    if len(MEDIA) > 512:
        MEDIA.clear()
        MEDIA[token] = (url, filename, None)
    return token


def register_local(path):
    """Sirve un archivo ya descargado (Soulseek) por el mismo proxy."""
    filename = os.path.basename(path)
    token = hashlib.sha1(("file|" + path).encode()).hexdigest()[:20]
    MEDIA[token] = (None, filename, path)
    if len(MEDIA) > 512:
        MEDIA.clear()
        MEDIA[token] = (None, filename, path)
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
                "title": "preparando en TorBox · " + torrent["name"][:80],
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


def streams_for(raw_id, cfg, deadline):
    key = (cfg.get("torbox_api_key") or ENV_TORBOX or "").strip()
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

    # Soulseek y la biblioteca no necesitan TorBox: se juntan antes del hash.
    streams = library_streams(key, artist, title, deadline)
    streams.extend(soulseek_streams(cfg, artist, title, raw_id, deadline))

    if not key:
        # Sin debrid solo se puede listar el hash, nunca reproducir.
        ranked = [r for r in ranked if artist_norm in normalize(r["name"])] or ranked
        return streams + [{
            "infoHash": result["infoHash"],
            "name": "TorBox",
            "title": "configura TorBox en el plugin (Ajustes) · " + result["name"][:90],
            "behaviorHints": {"filename": result["name"]},
        } for result in ranked]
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

    def _media_file(self, path, ext):
        try:
            size = os.path.getsize(path)
        except OSError:
            return self._json({"error": "archivo ausente"}, 404)

        start, end, status = 0, size - 1, 200
        match = re.match(r"bytes=(\d*)-(\d*)", self.headers.get("Range") or "")
        if match:
            if match.group(1):
                start = int(match.group(1))
            if match.group(2):
                end = min(int(match.group(2)), size - 1)
            if start > end or start >= size:
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % size)
                self.end_headers()
                return
            status = 206

        length = end - start + 1
        self.send_response(status)
        self.send_header("Content-Type", CONTENT_TYPES.get(ext, "application/octet-stream"))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(length))
        if status == 206:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
        self.end_headers()

        with open(path, "rb") as handle:
            handle.seek(start)
            remaining = length
            while remaining > 0:
                chunk = handle.read(min(65536, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _media(self, token):
        url, filename, local = MEDIA.get(token, (None, None, None))
        if not url and not local:
            return self._json({"error": "token desconocido"}, 404)

        ext = extension(filename)
        if local:
            return self._media_file(local, ext)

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
            url, filename, local = MEDIA.get(parts[1].split(".")[0], (None, None, None))
            if local:
                try:
                    size = os.path.getsize(local)
                except OSError:
                    return self._json({"error": "archivo ausente"}, 404)
                self.send_response(200)
                self.send_header("Content-Type", CONTENT_TYPES.get(extension(filename), "application/octet-stream"))
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(size))
                self.end_headers()
                return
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

    def do_GET(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]

        if len(parts) >= 2 and parts[0] == "media":
            return self._media(parts[1].split(".")[0])

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if len(parts) >= 3 and parts[0] == "stream":
            raw_id = parts[2].removesuffix(".json")
            deadline = time.monotonic() + BUDGET_SECONDS
            try:
                streams = streams_for(raw_id, plugin_config(self.headers), deadline)
            except Exception as error:
                sys.stderr.write("[indexer] error: %s\n" % error)
                streams = []
            return self._json({"streams": streams})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    backend = "torznab" if TORZNAB_URL and TORZNAB_KEY else "torrents-csv"
    soulseek = "on" if (os.environ.get("SLKSD_URL") and os.environ.get("SLKSD_API_KEY")) else "off"
    print(f"plugin indexer en http://127.0.0.1:{PORT}/manifest.json "
          f"(torrents: {backend}, soulseek: {soulseek})")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
