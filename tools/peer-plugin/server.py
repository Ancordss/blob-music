#!/usr/bin/env python3
"""Plugin de Soulseek para blob-music.

Busca `artista título` en un daemon slskd, elige el archivo que es la pista
(FLAC 24 > FLAC 16 > ALAC > MP3 320…), lo encola y, cuando terminó, lo sirve
por el proxy local con `Range` y el Content-Type correcto.

Soulseek no hace streaming: la primera apertura devuelve "descargando" y la
segunda, si el archivo ya está en disco, devuelve la URL reproducible.

Config (Ajustes → Plugins):
  slskd_url        p. ej. http://127.0.0.1:5030
  slskd_api_key    slskd → Ajustes → Web/API
  slskd_downloads  carpeta del host donde slskd guarda las descargas

    python3 tools/soulseek-plugin/server.py [puerto]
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
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8792
AUDIO_EXT = {"flac", "alac", "m4a", "mp3", "wav", "aiff", "aif", "opus", "ogg"}
CONTENT_TYPES = {
    "flac": "audio/flac", "mp3": "audio/mpeg", "m4a": "audio/mp4",
    "alac": "audio/mp4", "wav": "audio/wav", "aiff": "audio/aiff",
    "aif": "audio/aiff", "opus": "audio/ogg", "ogg": "audio/ogg",
}

MANIFEST = {
    "id": "org.blobmusic.demo.peer",
    "version": "1.0.0",
    "name": "Demo Peer Source",
    "description": "Downloads tracks from the Soulseek network through your own slskd daemon.",
    "resources": ["stream"],
    "types": ["track"],
    "idPrefixes": ["lastfm:", "deezer:"],
    "configUrl": "/",
}

_searches = {}
_downloads = {}
_paths = {}
MEDIA = {}   # token -> path


def load_dotenv():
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


CONFIG_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "config.json")

# key, etiqueta, secreto, ayuda, variable de entorno de respaldo
FIELDS = [
    ("slskd_url", "slskd URL", False, "http://127.0.0.1:5030", "SLKSD_URL"),
    ("slskd_api_key", "slskd API key", True, "slskd → Ajustes → Web/API",
     "SLKSD_API_KEY"),
    ("slskd_downloads", "Carpeta de descargas", False,
     "/ruta/a/slskd/downloads", "SLKSD_DOWNLOADS"),
    ("cache_days", "Borrar caché tras N días (0 = nunca)", False, "7",
     "SLKSD_CACHE_DAYS"),
    ("cache_max_gb", "Tope de caché en GB (0 = sin tope)", False, "5",
     "SLKSD_CACHE_MAX_GB"),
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
<title>Soulseek</title>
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
<h1>Soulseek</h1>
<p>Conexión con tu daemon slskd. Se guarda en config.json, junto al plugin.</p>
%s
<button type="submit">Guardar</button>
<small>Dejar un campo vacío lo borra. La carpeta debe ser la del host.</small>
</form></body></html>""" % "\n".join(rows)


def settings():
    return (
        setting("slskd_url", "SLKSD_URL").rstrip("/"),
        setting("slskd_api_key", "SLKSD_API_KEY"),
        setting("slskd_downloads", "SLKSD_DOWNLOADS"),
    )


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


def extension(name):
    return name.rsplit(".", 1)[-1].lower() if "." in name else ""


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


# ---------- slskd ----------

def slskd(base, key, method, path, payload=None, timeout=12):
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
        sys.stderr.write("[soulseek] slskd: %s\n" % error)
        return 0, None


def candidates(base, key, artist, title, deadline):
    """Busca y devuelve los archivos que son la pista, mejor primero."""
    term = ("%s %s" % (artist, title)).strip()
    cached = _searches.get(term)
    if cached and time.time() - cached[0] < 300:
        search_id = cached[1]
    else:
        status, data = slskd(base, key, "POST", "searches", {
            "searchText": term, "searchTimeout": 3000,
            "responseLimit": 40, "filterResponses": True})
        if not data or not data.get("id"):
            return []
        search_id = data["id"]
        _searches[term] = (time.time(), search_id)

    started = time.monotonic()
    while True:
        status, data = slskd(base, key, "GET", "searches/%s" % search_id)
        state = (data or {}).get("state") or ""
        if "Completed" in state or "Cancelled" in state or time.monotonic() > deadline:
            break
        # Con resultados tempranos ya se puede empezar: no se espera el timeout.
        if time.monotonic() - started > 1.2 and (data or {}).get("fileCount"):
            break
        time.sleep(0.3)

    status, data = slskd(base, key, "GET", "searches/%s/responses" % search_id)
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
    return picks[:4]


def local_path_for(folder, filename):
    if not folder:
        return None
    filename = filename.replace("\\", "/")
    if filename in _paths:
        return _paths[filename]
    candidate = os.path.join(folder, filename.lstrip("/"))
    if os.path.exists(candidate):
        _paths[filename] = candidate
        return candidate
    base = os.path.basename(filename)
    for root, _, files in os.walk(folder):
        if base in files:
            found = os.path.join(root, base)
            _paths[filename] = found
            return found
    return None


_index = {}


def local_files(folder):
    """Archivos de audio ya descargados; se recorre la carpeta cada minuto."""
    if not folder:
        return []
    cached = _index.get(folder)
    if cached and time.time() - cached[0] < 60:
        return cached[1]
    found = []
    for root, _, files in os.walk(folder):
        for name in files:
            if extension(name) in AUDIO_EXT:
                found.append(os.path.join(root, name))
    _index[folder] = (time.time(), found)
    return found


def local_track(folder, title):
    """La pista ya está en disco: no hace falta buscar ni encolar nada."""
    title_norm = normalize(title)
    if not title_norm:
        return None
    for path in local_files(folder):
        if title_norm in normalize(os.path.basename(path)):
            return path
    return None


def cleanup():
    """Borra caché vieja o de más. Nunca toca un archivo en transferencia."""
    folder = settings()[2]
    if not folder:
        return
    days = float(setting("cache_days", "SLKSD_CACHE_DAYS") or 7)
    max_gb = float(setting("cache_max_gb", "SLKSD_CACHE_MAX_GB") or 5)

    base, key, _ = settings()
    active = set()
    if base and key:
        status, data = slskd(base, key, "GET", "transfers/downloads")
        for user in data or []:
            for directory in user.get("directories") or []:
                for file in directory.get("files") or []:
                    state = file.get("state") or ""
                    if any(word in state for word in ("Succeeded", "Errored", "Cancelled")):
                        continue
                    active.add(os.path.basename((file.get("filename") or "").replace("\\", "/")))

    now = time.time()
    removed = 0
    for path in local_files(folder):
        name = os.path.basename(path)
        if name in active:
            continue
        try:
            if days > 0 and now - os.path.getmtime(path) > days * 86400:
                os.remove(path)
                removed += 1
        except OSError:
            continue

    remaining = [p for p in local_files(folder) if os.path.exists(p)]
    total = 0
    for path in remaining:
        try:
            total += os.path.getsize(path)
        except OSError:
            pass
    if max_gb > 0 and total > max_gb * 1e9:
        for path in sorted(remaining, key=lambda p: os.path.getmtime(p)):
            if total <= max_gb * 1e9:
                break
            if os.path.basename(path) in active:
                continue
            try:
                size = os.path.getsize(path)
                os.remove(path)
                total -= size
                removed += 1
            except OSError:
                continue

    _index.pop(folder, None)
    if removed:
        sys.stderr.write("[soulseek] caché: borrados %d archivos\n" % removed)


def janitor_loop():
    while True:
        time.sleep(600)
        try:
            cleanup()
        except Exception as error:
            sys.stderr.write("[soulseek] caché: %s\n" % error)


def local_entry(path, prefix):
    token = register_local(path)
    name = os.path.basename(path)
    quality = quality_from_text(path) or {}
    try:
        quality["sizeBytes"] = os.path.getsize(path)
    except OSError:
        pass
    entry = {
        "url": "http://127.0.0.1:%d/media/%s.%s" % (PORT, token, extension(name) or "bin"),
        "name": "Demo Peer Source",
        "title": prefix + name,
        "behaviorHints": {"filename": name},
    }
    if quality:
        entry["quality"] = {k: v for k, v in quality.items() if v}
    return entry


def register_local(path):
    filename = os.path.basename(path)
    token = hashlib.sha1(("file|" + path).encode()).hexdigest()[:20]
    MEDIA[token] = path
    if len(MEDIA) > 512:
        MEDIA.clear()
        MEDIA[token] = path
    return token


LIVE = {}   # token -> {username, filename, size}


def register_live(username, filename, size):
    token = hashlib.sha1(("live|" + username + "|" + filename).encode()).hexdigest()[:20]
    LIVE[token] = {"username": username, "filename": filename, "size": size}
    if len(LIVE) > 256:
        LIVE.clear()
        LIVE[token] = {"username": username, "filename": filename, "size": size}
    return token


def live_file(folder, username, filename):
    """Archivo parcial en camino o ya completo, por nombre."""
    base = os.path.basename(filename.replace("\\", "/"))
    root = os.path.join(os.path.dirname(os.path.abspath(folder)), "incomplete", username)
    if os.path.isdir(root):
        for dirpath, _, files in os.walk(root):
            if base in files:
                return os.path.join(dirpath, base)
    return local_path_for(folder, filename)


def transfer_state(base, key, username, filename):
    status, data = slskd(
        base, key, "GET",
        "transfers/downloads/" + urllib.parse.quote(username, safe=""))
    for directory in (data or {}).get("directories") or []:
        for file in directory.get("files") or []:
            if file.get("filename") == filename:
                return file
    return None


def live_entry(pick, state=None):
    """Fila reproducible mientras el archivo sigue bajando."""
    name = os.path.basename(pick["filename"].replace("\\", "/"))
    token = register_live(pick["username"], pick["filename"], pick.get("size") or 0)
    entry = {
        "url": "http://127.0.0.1:%d/media/%s.%s"
               % (PORT, token, extension(name) or "bin"),
        "name": "Demo Peer Source",
        "title": "live · " + name,
        "behaviorHints": {"filename": name},
    }
    quality = quality_from_text(pick["filename"]) or {}
    if pick.get("bitDepth"):
        quality["bitDepth"] = pick["bitDepth"]
    if pick.get("size"):
        quality["sizeBytes"] = pick["size"]
    if quality:
        entry["quality"] = {k: v for k, v in quality.items() if v}

    if state is None:
        entry.pop("url", None)
        entry["title"] = "preparing · " + name
    elif state:
        percent = state.get("percentComplete") or 0
        transferred = state.get("bytesTransferred") or 0
        place = state.get("placeInQueue")
        if transferred <= 0:
            entry.pop("url", None)
            entry["title"] = ("queued #%s · %s" % (place, name)
                              if place else "waiting for peer · " + name)
        else:
            entry["title"] = "live %d%% · %s" % (int(percent), name)
    return entry


def streams_for(raw_id):
    base, key, folder = settings()
    if not base or not key:
        return [{"name": "Demo Peer Source",
                 "title": "configura slskd en la página del plugin"}]

    artist, title = decode_track_id(raw_id)
    if not title:
        return []

    path = local_track(folder, title)
    if path:
        return [local_entry(path, "downloaded · ")]

    pending = _downloads.get(raw_id)
    if pending:
        state = transfer_state(base, key, pending["username"], pending["filename"])
        if state and "Succeeded" in (state.get("state") or ""):
            path = local_path_for(folder, pending["filename"])
            if path:
                entry = local_entry(path, "descargado de Soulseek · ")
                if pending.get("bitDepth"):
                    entry.setdefault("quality", {})["bitDepth"] = pending["bitDepth"]
                return [entry]
        state_text = (state or {}).get("state") or ""
        if state and any(word in state_text for word in
                         ("Errored", "Cancelled", "Rejected", "Aborted", "Failed")):
            _downloads.pop(raw_id, None)
            return []
        if state is None:
            _downloads.pop(raw_id, None)
            return []
        return [live_entry(pending, state)]

    picks = candidates(base, key, artist, title, time.monotonic() + 6)
    if not picks:
        return []

    # Primero uno que pueda empezar ya (slot libre y sin cola); si slskd
    # rechaza ese archivo (duplicado, peer caído) se prueba el siguiente.
    ordered = []
    fast = next((p for p in picks if p["slot"] and not p["queue"]), None)
    if fast:
        ordered.append(fast)
    ordered += [p for p in picks if p["filename"] != (fast or {}).get("filename")]

    # Hasta tres archivos distintos de la pista, para que la hoja de calidad
    # ofrezca alternativas reales (FLAC, 320, otro peer).
    chosen = []
    for candidate in ordered[:5]:
        if len(chosen) >= 3:
            break
        if any(c["filename"] == candidate["filename"] for c in chosen):
            continue
        status, data = slskd(
            base, key, "POST",
            "transfers/downloads/" + urllib.parse.quote(candidate["username"], safe=""),
            [{"filename": candidate["filename"], "size": candidate["size"]}])
        if 200 <= status < 300:
            chosen.append(candidate)
            continue
        existing = existing_transfer(base, key, candidate["filename"])
        if existing:
            chosen.append(dict(candidate, **existing))

    if not chosen:
        # Ningún peer aceptó: que la app siga con otras fuentes.
        return []
    pick = chosen[0]
    _downloads[raw_id] = pick
    return [live_entry(c, transfer_state(base, key, c["username"], c["filename"]))
            for c in chosen]


def existing_transfer(base, key, filename):
    status, data = slskd(base, key, "GET", "transfers/downloads")
    for user in data or []:
        for directory in user.get("directories") or []:
            for file in directory.get("files") or []:
                if file.get("filename") == filename:
                    return {"username": user.get("username") or "",
                            "filename": filename, "size": file.get("size") or 0}
    return None


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("[soulseek] " + fmt % args + "\n")

    def _json(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _media(self, token):
        live = LIVE.get(token)
        if live:
            return self._live_media(live)
        path = MEDIA.get(token)
        if not path:
            return self._json({"error": "token desconocido"}, 404)
        try:
            size = os.path.getsize(path)
        except OSError:
            return self._json({"error": "archivo ausente"}, 404)

        name = os.path.basename(path)
        ext = extension(name)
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

    def _live_media(self, meta):
        """Transmisión progresiva real: cabeceras ya, cuerpo según llega."""
        folder = settings()[2]
        if not folder:
            return self._json({"error": "falta la carpeta de descargas"}, 400)

        wait_until = time.monotonic() + 30
        path = None
        while True:
            path = live_file(folder, meta["username"], meta["filename"])
            if path or time.monotonic() > wait_until:
                break
            time.sleep(0.5)
        total = meta.get("size") or 0
        if not path:
            self.send_response(503)
            self.send_header("Retry-After", "10")
            self.end_headers()
            return

        start, end, ranged = 0, total - 1, False
        match = re.match(r"bytes=(\d*)-(\d*)", self.headers.get("Range") or "")
        if match:
            ranged = True
            start = int(match.group(1) or 0)
            if match.group(2):
                end = min(int(match.group(2)), max(total - 1, 0))
            if total and start > end:
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % total)
                self.end_headers()
                return

        # Al menos un byte antes de contestar: si el peer no ha dado nada, 503.
        wait_until = time.monotonic() + 30
        while True:
            try:
                size = os.path.getsize(path)
            except OSError:
                size = 0
            if size > start or time.monotonic() > wait_until:
                break
            time.sleep(0.2)
        if size <= start:
            self.send_response(503)
            self.send_header("Retry-After", "5")
            self.end_headers()
            return

        length = end - start + 1
        self.send_response(206 if ranged else 200)
        self.send_header("Content-Type",
                         CONTENT_TYPES.get(extension(path), "application/octet-stream"))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(length))
        if ranged:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, total))
        self.end_headers()

        # Cuerpo: se lee lo que hay y se espera el resto, sin inventar el final.
        stall_since = time.monotonic()
        with open(path, "rb") as handle:
            handle.seek(start)
            sent = 0
            while sent < length:
                chunk = handle.read(min(65536, length - sent))
                if chunk:
                    self.wfile.write(chunk)
                    sent += len(chunk)
                    stall_since = time.monotonic()
                    continue
                if time.monotonic() - stall_since > 60:
                    break
                time.sleep(0.2)

    def do_HEAD(self):
        parts = [unquote(p) for p in urlparse(self.path).path.split("/") if p]
        if len(parts) >= 2 and parts[0] == "media":
            token = parts[1].split(".")[0]
            live = LIVE.get(token)
            if live:
                self.send_response(200)
                self.send_header("Content-Type", CONTENT_TYPES.get(
                    extension(live["filename"]), "application/octet-stream"))
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(live.get("size") or 0))
                self.end_headers()
                return
            path = MEDIA.get(token)
            if not path:
                return self._json({"error": "token desconocido"}, 404)
            try:
                size = os.path.getsize(path)
            except OSError:
                return self._json({"error": "archivo ausente"}, 404)
            self.send_response(200)
            self.send_header("Content-Type",
                             CONTENT_TYPES.get(extension(path), "application/octet-stream"))
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(size))
            self.end_headers()
            return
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
            try:
                streams = streams_for(raw_id)
            except Exception as error:
                sys.stderr.write("[soulseek] error: %s\n" % error)
                streams = []
            return self._json({"streams": streams})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    base, _, _ = settings()
    state = "configurado" if base else "sin slskd_url"
    print(f"plugin soulseek en http://127.0.0.1:{PORT}/manifest.json ({state})")
    threading.Thread(target=janitor_loop, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
