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
        "name": "Soulseek",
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
        entry = local_entry(path, "descargado de Soulseek · ")
        if pending.get("bitDepth"):
            entry.setdefault("quality", {})["bitDepth"] = pending["bitDepth"]
        return [entry]

    if "Errored" in state or "Cancelled" in state:
        _downloads.pop(track_id, None)
        return [{"name": "Soulseek", "title": "falló la descarga · vuelve a intentar"}]

    percent = target.get("percentComplete")
    if percent is None:
        percent = 100 * transferred / max(total, 1)
    name = os.path.basename(pending["filename"].replace("\\", "/"))
    place = target.get("placeInQueue")
    if "Queued" in state and place:
        return [{"name": "Soulseek",
                 "title": "en cola #%s · %s" % (place, name)}]
    return [{"name": "Soulseek",
             "title": "descargando %d%% · %s" % (int(percent), name)}]


def streams_for(raw_id):
    base, key, folder = settings()
    if not base or not key:
        return [{"name": "Soulseek",
                 "title": "configura slskd en la página del plugin"}]

    artist, title = decode_track_id(raw_id)
    if not title:
        return []

    path = local_track(folder, title)
    if path:
        return [local_entry(path, "ya descargado en Soulseek · ")]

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
        # Ya estaba en cola (o el plugin se reinició): se adopta el transfer.
        existing = existing_transfer(base, key, pick["filename"])
        if not existing:
            return [{"name": "Soulseek",
                     "title": "slskd rechazó la descarga · revisa la sesión"}]
        pick = existing

    _downloads[raw_id] = pick
    return [{"name": "Soulseek",
             "title": "descargando · "
                      + os.path.basename(pick["filename"].replace("\\", "/"))}]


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
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
