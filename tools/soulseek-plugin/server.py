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
import json
import os
import re
import sys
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
    "id": "org.blobmusic.soulseek",
    "version": "1.0.0",
    "name": "Soulseek",
    "description": "Descarga la pista de Soulseek con tu daemon slskd",
    "resources": ["stream"],
    "types": ["track"],
    "idPrefixes": ["lastfm:"],
    "config": [
        {"key": "slskd_url", "label": "slskd URL", "secret": False,
         "required": True, "placeholder": "http://127.0.0.1:5030"},
        {"key": "slskd_api_key", "label": "slskd API key", "secret": True,
         "required": True, "placeholder": "slskd → Ajustes → Web/API"},
        {"key": "slskd_downloads", "label": "Carpeta de descargas",
         "secret": False, "required": True, "placeholder": "/ruta/a/slskd/downloads"},
    ],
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


def plugin_config(headers):
    raw = headers.get("X-Blob-Config")
    if not raw:
        return {}
    try:
        return json.loads(base64.b64decode(raw + "===").decode()) or {}
    except Exception:
        return {}


def settings(headers):
    cfg = plugin_config(headers)
    base = (cfg.get("slskd_url") or os.environ.get("SLKSD_URL") or "").strip().rstrip("/")
    key = (cfg.get("slskd_api_key") or os.environ.get("SLKSD_API_KEY") or "").strip()
    folder = (cfg.get("slskd_downloads") or os.environ.get("SLKSD_DOWNLOADS") or "").strip()
    return base, key, folder


def decode_track_id(raw):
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


def extension(name):
    return name.rsplit(".", 1)[-1].lower() if "." in name else ""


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
            "searchText": term, "searchTimeout": 4000,
            "responseLimit": 40, "filterResponses": True})
        if not data or not data.get("id"):
            return []
        search_id = data["id"]
        _searches[term] = (time.time(), search_id)

    while True:
        status, data = slskd(base, key, "GET", "searches/%s" % search_id)
        state = (data or {}).get("state") or ""
        if "Completed" in state or "Cancelled" in state or time.monotonic() > deadline:
            break
        time.sleep(0.4)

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
    return picks[:2]


def local_path_for(folder, filename):
    if not folder:
        return None
    if filename in _paths:
        return _paths[filename]
    candidate = os.path.join(folder, filename.lstrip("/\\"))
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


def register_local(path):
    filename = os.path.basename(path)
    token = hashlib.sha1(("file|" + path).encode()).hexdigest()[:20]
    MEDIA[token] = path
    if len(MEDIA) > 512:
        MEDIA.clear()
        MEDIA[token] = path
    return token


def progress(base, key, folder, pending, track_id):
    status, data = slskd(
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
        _downloads.pop(track_id, None)
        return [{"name": "Soulseek", "title": "falló la descarga · vuelve a intentar"}]

    percent = int(100 * transferred / max(total, 1))
    return [{"name": "Soulseek",
             "title": "descargando %d%% · %s"
                      % (percent, os.path.basename(pending["filename"]))}]


def streams_for(raw_id, headers):
    base, key, folder = settings(headers)
    if not base or not key:
        return [{"name": "Soulseek",
                 "title": "configura slskd en Ajustes → Plugins → Soulseek"}]

    artist, title = decode_track_id(raw_id)
    if not title:
        return []

    pending = _downloads.get(raw_id)
    if pending:
        return progress(base, key, folder, pending, raw_id)

    picks = candidates(base, key, artist, title, time.monotonic() + 6)
    if not picks:
        return []

    pick = picks[0]
    status, data = slskd(
        base, key, "POST",
        "transfers/downloads/" + urllib.parse.quote(pick["username"], safe=""),
        [{"filename": pick["filename"], "size": pick["size"]}])
    if not 200 <= status < 300:
        return [{"name": "Soulseek",
                 "title": "slskd rechazó la descarga · revisa la sesión"}]

    _downloads[raw_id] = pick
    return [{"name": "Soulseek",
             "title": "descargando · " + os.path.basename(pick["filename"])}]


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

    def do_HEAD(self):
        parts = [unquote(p) for p in urlparse(self.path).path.split("/") if p]
        if len(parts) >= 2 and parts[0] == "media":
            path = MEDIA.get(parts[1].split(".")[0])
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

    def do_GET(self):
        path = urlparse(self.path).path
        parts = [unquote(p) for p in path.split("/") if p]

        if len(parts) >= 2 and parts[0] == "media":
            return self._media(parts[1].split(".")[0])

        if path == "/manifest.json":
            return self._json(MANIFEST)

        if len(parts) >= 3 and parts[0] == "stream":
            raw_id = parts[2].removesuffix(".json")
            try:
                streams = streams_for(raw_id, self.headers)
            except Exception as error:
                sys.stderr.write("[soulseek] error: %s\n" % error)
                streams = []
            return self._json({"streams": streams})

        self._json({"error": "not found"}, 404)


if __name__ == "__main__":
    state = "configurado" if os.environ.get("SLKSD_URL") else "sin SLKSD_URL"
    print(f"plugin soulseek en http://127.0.0.1:{PORT}/manifest.json ({state})")
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
