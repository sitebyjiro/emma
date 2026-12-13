# pulse_server.py - local link between pulse_alt.lua (alt account) and your main.
# Run:  python pulse_server.py        then open http://127.0.0.1:5055 to control the alt.
# Only listens on 127.0.0.1, so nothing outside this PC can reach it.
import json, os, random, secrets, shutil, subprocess, sys, threading, time, urllib.error, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

try:  # music: Lavalink only (loadtracks + /youtube/stream), ffmpeg → CABLE, lavalink.json required
    import numpy as np
    import sounddevice as sd
except Exception:
    np = sd = None

HOST, PORT = "127.0.0.1", 5055
URL = f"http://{HOST}:{PORT}"
HERE = os.path.dirname(os.path.abspath(__file__))
STATE_FILE = os.path.join(HERE, "pulse_server_state.json")
WORKSPACE = os.environ.get("VOLT_WORKSPACE") or os.path.join(os.environ.get("LOCALAPPDATA", ""), "Volt", "workspace")
KEY_FILES = ["MusicPlayerServer.key", "MusicPlayerServer.json"]  # .json copy in case the executor won't read .key files
ALT_TIMEOUT = 5  # seconds without a beat before the alt shows as offline

lock = threading.Lock()

# music ------------------------------------------------------------------------------
SR, CH, BLOCK = 48000, 2, 2048
CABLE = os.environ.get("PULSE_CABLE", "CABLE Input")  # the alt's mic is CABLE Output, so music goes into CABLE Input
MAX_QUEUE = 50
# autoplay: when nobody has requested anything, play these (one song name or link per line, # for comments)
AUTOPLAY_FILE = os.path.join(HERE, "autoplay.txt")
AUTOPLAY_DEFAULT = """# Songs the alt plays on its own when nobody has asked for one.
# One song name (or link) per line. They play shuffled. Edit and save; no restart needed.
blinding lights the weeknd
levitating dua lipa
as it was harry styles
flowers miley cyrus
espresso sabrina carpenter
stay the kid laroi justin bieber
heat waves glass animals
cruel summer taylor swift
peaches justin bieber
sunflower post malone swae lee
good 4 u olivia rodrigo
dance the night dua lipa
lofi hip hop beats
"""
NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)
LAVALINK_FILE = os.path.join(HERE, "lavalink.json")


def load_lavalink():
    cfg = {"enabled": False}
    try:
        if os.path.isfile(LAVALINK_FILE):
            with open(LAVALINK_FILE, encoding="utf-8") as f:
                cfg.update(json.load(f))
    except Exception as e:
        print(f"[lavalink] config: {e}")
    if os.environ.get("PULSE_LAVALINK_HOST"):
        cfg["host"] = os.environ.get("PULSE_LAVALINK_HOST", "").strip()
    if os.environ.get("PULSE_LAVALINK_PASSWORD"):
        cfg["password"] = os.environ.get("PULSE_LAVALINK_PASSWORD", "").strip()
    if os.environ.get("PULSE_LAVALINK_PORT"):
        try:
            cfg["port"] = int(os.environ.get("PULSE_LAVALINK_PORT"))
        except ValueError:
            pass
    if os.environ.get("PULSE_LAVALINK_SSL"):
        cfg["ssl"] = os.environ.get("PULSE_LAVALINK_SSL", "").strip().lower() in ("1", "true", "yes")
    if cfg.get("host") and cfg.get("password"):
        cfg["enabled"] = bool(cfg.get("enabled", True))
    else:
        cfg["enabled"] = False
    cfg["port"] = int(cfg.get("port") or 2333)
    cfg["ssl"] = bool(cfg.get("ssl", False))
    cfg["api_version"] = int(cfg.get("api_version") or 4)
    return cfg


LAVALINK = load_lavalink()


def lavalink_enabled():
    return LAVALINK.get("enabled") is True


def lavalink_identifier(url):
    """Everything is resolved by the Lavalink node (search prefixes or URL)."""
    url = str(url or "").strip()
    if not url:
        return ""
    if url.lower().startswith(("http://", "https://")):
        return url
    if url.startswith("ytsearch1:"):
        return "ytsearch:" + url[10:]
    if url.startswith(("ytsearch:", "ytmsearch:", "scsearch:")):
        return url
    return "ytmsearch:" + url[:120]


def lavalink_pick_track(payload):
    lt = payload.get("loadType")
    if isinstance(lt, str):
        lt_l = lt.lower()
        if lt_l == "error":
            data = payload.get("data") or {}
            raise RuntimeError(data.get("message") or data.get("cause") or "Lavalink error")
        if lt_l == "empty":
            raise RuntimeError("No matches")
        if lt_l == "track":
            return payload.get("data")
        if lt_l == "search":
            data = payload.get("data") or []
            if not data:
                raise RuntimeError("No matches")
            return data[0]
        if lt_l == "playlist":
            data = payload.get("data") or {}
            tracks = data.get("tracks") if isinstance(data, dict) else data
            tracks = tracks or []
            if not tracks:
                raise RuntimeError("Empty playlist")
            return tracks[0]
    if lt == "LOAD_FAILED":
        raise RuntimeError((payload.get("exception") or {}).get("message") or "Load failed")
    if lt == "NO_MATCHES":
        raise RuntimeError("No matches")
    tracks = payload.get("tracks") or []
    if lt in ("SEARCH_RESULT", "PLAYLIST_LOADED", "TRACK_LOADED") and tracks:
        return tracks[0]
    raise RuntimeError("Unexpected Lavalink response")


def lavalink_load(identifier):
    if not lavalink_enabled():
        raise RuntimeError("Lavalink not configured")
    scheme = "https" if LAVALINK["ssl"] else "http"
    path = "/v4/loadtracks" if LAVALINK["api_version"] >= 4 else "/loadtracks"
    q = urllib.parse.urlencode({"identifier": identifier})
    url = f"{scheme}://{LAVALINK['host']}:{LAVALINK['port']}{path}?{q}"
    req = urllib.request.Request(url, headers={"Authorization": str(LAVALINK["password"])})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return lavalink_pick_track(json.loads(r.read()))
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")
        raise RuntimeError(body[:120] or f"Lavalink HTTP {e.code}") from e
    except urllib.error.URLError as e:
        raise RuntimeError(f"Can't reach Lavalink ({short(e.reason)})") from e


def track_duration_sec(info):
    if not isinstance(info, dict):
        return 0
    if info.get("length") is not None:
        return int((int(info["length"]) + 500) // 1000)
    if info.get("duration") is not None:
        return int(info["duration"])
    return 0


def lavalink_base():
    scheme = "https" if LAVALINK["ssl"] else "http"
    return f"{scheme}://{LAVALINK['host']}:{LAVALINK['port']}"


def lavalink_auth_headers():
    return {"Authorization": str(LAVALINK["password"])}


def youtube_id_from_uri(uri, fallback=""):
    uri = str(uri or "")
    if "youtu.be/" in uri:
        return uri.rsplit("/", 1)[-1].split("?")[0]
    if "youtube.com/watch" in uri:
        return urllib.parse.parse_qs(urllib.parse.urlparse(uri).query).get("v", [fallback])[0]
    return fallback


def lavalink_youtube_stream(video_id):
    video_id = str(video_id or "").strip()
    if not video_id:
        raise RuntimeError("No YouTube video id")
    url = f"{lavalink_base()}/youtube/stream/{urllib.parse.quote(video_id, safe='')}"
    return url, lavalink_auth_headers()


def lavalink_playback(track):
    """Audio bytes always come from the Lavalink node (YouTube stream plugin)."""
    info = track.get("info") or {}
    source = (info.get("sourceName") or "").lower()
    ident = str(info.get("identifier") or "")
    uri = str(info.get("uri") or "")
    if source == "youtube" and ident:
        return lavalink_youtube_stream(ident)
    if uri.startswith(("http://", "https://")) and ("youtube.com/watch" in uri or "youtu.be/" in uri):
        return lavalink_youtube_stream(youtube_id_from_uri(uri, ident))
    raise RuntimeError(
        f"Not a Lavalink YouTube track (source={source or '?'}). Try a song name so we can ytmsearch it."
    )


def short(e, n=90):
    s = str(e).strip().splitlines()
    s = s[-1] if s else type(e).__name__
    return (s[:n] + "...") if len(s) > n else s


def find_cables():
    """Every CABLE Input device, best first. DirectSound goes last: on this PC it accepts audio but passes none to CABLE Output."""
    if not sd:
        return []
    apis = sd.query_hostapis()
    rank = {"Windows WASAPI": 0, "MME": 1, "Windows DirectSound": 2}
    found = []
    for i, d in enumerate(sd.query_devices()):
        if d["max_output_channels"] < CH or CABLE.lower() not in d["name"].lower():
            continue
        found.append((rank.get(apis[d["hostapi"]]["name"], 3), i))
    return [i for _, i in sorted(found)]


def find_cable():
    c = find_cables()
    return c[0] if c else None


def song_key(url, title=""):
    s = str(url or title or "").strip().lower()
    return " ".join(s.split())[:160]


class Player:
    def __init__(self):
        self.lock = threading.Lock()
        self.queue = []
        self.now = None
        self.paused = False
        self.volume = 0.6
        self.error = ""
        self.frames = 0
        self.proc = None
        self.skip = threading.Event()
        self.wake = threading.Event()
        self.device = None
        self.auto = False  # off by default: only plays what people request (no background loop)
        self.auto_hold = False  # set by stop: stay quiet until the next request or "auto on"
        self.auto_bag = []
        threading.Thread(target=self.loop, daemon=True).start()

    def next_auto(self):
        if not (self.auto and not self.auto_hold):
            return None
        if not self.auto_bag:
            try:
                if not os.path.isfile(AUTOPLAY_FILE):
                    with open(AUTOPLAY_FILE, "w", encoding="utf-8") as f:
                        f.write(AUTOPLAY_DEFAULT)
                with open(AUTOPLAY_FILE, encoding="utf-8") as f:
                    songs = [s.strip() for s in f if s.strip() and not s.strip().startswith("#")]
            except Exception as e:
                print(f"[music] autoplay list: {e}")
                songs = []
            random.shuffle(songs)
            self.auto_bag = songs
        if not self.auto_bag:
            return None
        name = self.auto_bag.pop()
        return {"url": name, "title": name, "by": "autoplay", "dur": 0, "auto": True}

    def problem(self):
        if not (np and sd):
            return "pip install sounddevice numpy"
        if not shutil.which("ffmpeg"):
            return "ffmpeg not found on PATH"
        if not lavalink_enabled():
            return "Set up lavalink.json (see lavalink.example.json)"
        if self.device is None:
            self.device = find_cable()
        if self.device is None:
            return "VB-Cable 'CABLE Input' not found"
        return ""

    def add(self, url, by):
        url = str(url or "").strip()
        title = url
        if not lavalink_enabled():
            return "Set up lavalink.json (see lavalink.example.json)"
        if not url:
            return "Type a song name (Lavalink ytmsearch)"
        key = song_key(url, title)
        with self.lock:
            if len(self.queue) >= MAX_QUEUE:
                return "Queue is full"
            if self.now and song_key(self.now.get("url"), self.now.get("title")) == key:
                return "Already playing"
            for q in self.queue:
                if song_key(q.get("url"), q.get("title")) == key:
                    return "Already in queue"
            self.queue.append({"url": url, "title": title, "by": str(by or "")[:40], "dur": 0})
            self.auto_hold = False
            if self.now and self.now.get("auto"):  # a real request beats autoplay: start it now
                self.skip.set()
        self.wake.set()
        return ""

    def command(self, op, value=None):
        if op == "skip":
            self.skip.set()
        elif op == "stop":
            with self.lock:
                self.queue.clear()
            self.paused = False
            self.auto_hold = True
            self.skip.set()
        elif op == "auto":
            self.auto = (not self.auto) if value is None else bool(value)
            self.auto_hold = False
            self.wake.set()
            if not self.auto and self.now and self.now.get("auto"):
                self.skip.set()
        elif op == "pause":
            self.paused = not self.paused if value is None else bool(value)
        elif op == "volume":
            try:
                self.volume = max(0.0, min(1.0, float(value)))
            except (TypeError, ValueError):
                return "Bad volume"
        else:
            return "Unknown command"
        return ""

    def status(self):
        with self.lock:
            now = self.now
            return {
                "now": {"title": now["title"], "by": now["by"], "dur": now["dur"], "pos": round(self.frames / SR, 1)} if now else None,
                "queue": [{"title": q["title"], "by": q["by"]} for q in self.queue[:10]],
                "count": len(self.queue), "paused": self.paused, "volume": round(self.volume, 2),
                "error": self.error, "ready": self.problem() == "", "auto": self.auto and not self.auto_hold,
            }

    def resolve(self, item):
        if not lavalink_enabled():
            raise RuntimeError("lavalink.json is not configured")
        track = lavalink_load(lavalink_identifier(item["url"]))
        info = track.get("info") or {}
        item["title"] = (info.get("title") or item.get("title") or item["url"])[:120]
        item["dur"] = track_duration_sec(info)
        src, headers = lavalink_playback(track)
        if not headers.get("Authorization"):
            raise RuntimeError("Lavalink did not return a stream URL")
        item["_pipe_http"] = True
        return src, headers

    def open_output(self):
        # try the chosen cable first, then the others (WASAPI can refuse a stream its mix format doesn't match)
        tried, last = [], None
        for dev in [self.device] + [d for d in find_cables() if d != self.device]:
            try:
                out = sd.OutputStream(device=dev, samplerate=SR, channels=CH, dtype="float32", blocksize=BLOCK, latency="low")
                if dev != self.device:
                    print(f"Music output moved to device {dev} ({sd.query_devices(dev)['name']})")
                    self.device = dev
                return out
            except Exception as e:
                tried.append(dev)
                last = e
        raise RuntimeError(f"Couldn't open CABLE Input ({short(last)})")

    def _pump_http(self, src, headers):
        try:
            req = urllib.request.Request(src, headers=headers or {})
            with urllib.request.urlopen(req, timeout=60) as resp:
                while not self.skip.is_set():
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    if self.proc.stdin:
                        self.proc.stdin.write(chunk)
        except Exception as e:
            print(f"[music] stream: {e}")
        finally:
            if self.proc.stdin:
                try:
                    self.proc.stdin.close()
                except Exception:
                    pass

    def play(self, item):
        src, headers = self.resolve(item)
        if self.skip.is_set():
            return
        # Pick the audio stream, resample to 48 kHz stereo PCM once (no loop / no replay)
        out_fmt = ["-map", "0:a:0?", "-vn", "-af", "aresample=48000", "-f", "f32le", "-ac", str(CH), "-ar", str(SR), "pipe:1"]
        if not item.get("_pipe_http"):
            raise RuntimeError("Playback is Lavalink-only")
        cmd = ["ffmpeg", "-nostdin", "-loglevel", "error", "-stream_loop", "0", "-i", "pipe:0", *out_fmt]
        self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, creationflags=NO_WINDOW)
        threading.Thread(target=self._pump_http, args=(src, headers), daemon=True).start()
        step = BLOCK * CH * 4
        LEAD = 0.25  # some drivers (DirectSound) accept seconds of audio without blocking, so pace writes to real time
        try:
            with self.open_output() as out:
                t0 = time.monotonic()
                while not self.skip.is_set():
                    if self.paused:
                        p0 = time.monotonic()
                        while self.paused and not self.skip.is_set():
                            time.sleep(0.05)
                        t0 += time.monotonic() - p0
                        continue
                    ahead = self.frames / SR - (time.monotonic() - t0)
                    if ahead > LEAD:
                        time.sleep(ahead - LEAD)
                    buf = self.proc.stdout.read(step)
                    if not buf:
                        break
                    buf = buf[: len(buf) - len(buf) % (CH * 4)]
                    out.write((np.frombuffer(buf, dtype=np.float32) * self.volume).reshape(-1, CH))
                    if self.frames == 0:
                        self.error = ""
                    self.frames += len(buf) // (CH * 4)
                tail = self.frames / SR - (time.monotonic() - t0)  # let the last buffered audio play out
                if tail > 0 and not self.skip.is_set():
                    time.sleep(min(tail, 1.0))
        finally:
            self.proc.kill()
            err = self.proc.stderr.read().decode(errors="replace")
            self.proc.wait()
            if self.frames == 0 and not self.skip.is_set():
                raise RuntimeError(err or "Couldn't play that link")

    def loop(self):
        while True:
            with self.lock:
                item = self.queue.pop(0) if self.queue else None
                if not item and self.problem() == "" and self.auto and not self.auto_hold:
                    item = self.next_auto()
                self.now, self.frames = item, 0
                self.skip.clear()
            if not item:
                self.wake.wait(1)
                self.wake.clear()
                continue
            try:
                p = self.problem()
                if p:
                    raise RuntimeError(p)
                self.play(item)
            except Exception as e:
                self.error = short(e)
                print(f"[music] {item['url']}: {e}")
                time.sleep(3 if item.get("auto") else 0.5)  # don't hammer YouTube if every autoplay song fails
            with self.lock:
                self.now = None


player = Player()


def load_key():
    for name in KEY_FILES:
        try:
            with open(os.path.join(WORKSPACE, name), encoding="utf-8") as f:
                k = json.load(f).get("key")
                if isinstance(k, str) and len(k) >= 16:
                    return k
        except Exception:
            pass
    return secrets.token_urlsafe(24)


def write_key(key):
    os.makedirs(WORKSPACE, exist_ok=True)
    for name in KEY_FILES:
        with open(os.path.join(WORKSPACE, name), "w", encoding="utf-8") as f:
            json.dump({"url": URL, "key": key}, f)


def load_state():
    st = {"mode": "follow", "follow_id": 0, "dist": 4, "action": "", "action_seq": 0, "place": 0, "job": ""}
    try:
        with open(STATE_FILE, encoding="utf-8") as f:
            saved = json.load(f)
        for k in ("mode", "follow_id", "dist", "place", "job", "action_seq"):
            if k in saved:
                st[k] = saved[k]
    except Exception:
        pass
    return st


def save_state():
    try:
        with open(STATE_FILE, "w", encoding="utf-8") as f:
            json.dump(cmd, f)
    except Exception:
        pass


KEY = load_key()
cmd = load_state()
alt = {}    # last beat from the alt
main = {}   # last beat from the main (if a hub script reports it)

PAGE = """<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Pulse Server</title><style>
:root{color-scheme:dark}body{font:14px system-ui,sans-serif;background:#0e0e11;color:#eaeaf0;max-width:520px;margin:24px auto;padding:0 16px}
.card{background:#18181d;border:1px solid #2a2a33;border-radius:10px;padding:14px;margin:12px 0}
h1{font-size:18px}.dim{color:#8a8a96}.ok{color:#60cc92}.warn{color:#e8ae56}
button{background:#14141a;color:#eaeaf0;border:1px solid #3a3a48;border-radius:6px;padding:8px 12px;margin:4px 4px 0 0;cursor:pointer}
button:hover{background:#34589a}input{background:#14141a;color:#eaeaf0;border:1px solid #3a3a48;border-radius:6px;padding:7px;width:100%;box-sizing:border-box;margin-top:4px}
td{padding:2px 10px 2px 0;vertical-align:top}</style></head><body>
<h1>Pulse Server <span class="ok">online</span></h1>
<div class="card"><b>Alt</b><table id="alt"></table></div>
<div class="card"><b>Music</b> <span class="dim">(plays into CABLE Input, the alt's mic)</span>
<div id="np" class="dim">Nothing playing</div>
<input id="murl" placeholder="Paste a YouTube, SoundCloud or MP3 link" onkeydown="if(event.key==='Enter')addSong()"><button onclick="addSong()">Play</button>
<button onclick="music({op:'pause'})">Pause</button><button onclick="music({op:'skip'})">Skip</button><button onclick="music({op:'stop'})">Stop</button>
<button onclick="vol(-0.1)">Vol -</button><button onclick="vol(0.1)">Vol +</button></div>
<div class="card"><b>Main to follow</b>
<div class="dim">Your main's Roblox user ID (the number in your profile URL).</div>
<input id="fid" inputmode="numeric" placeholder="e.g. 123456789"><button onclick="setMain()">Set main</button>
<div style="margin-top:10px"><button onclick="send({mode:'follow'})">Follow</button><button onclick="send({mode:'stay'})">Stay</button></div></div>
<div class="card"><b>Join my server</b>
<div class="dim">Paste the server's JobId (or use the one your main reported) and the PlaceId.</div>
<input id="place" placeholder="PlaceId"><input id="job" placeholder="JobId"><button onclick="join()">Send alt to this server</button></div>
<script>
const KEY=%KEY%;
async function api(p,b){const r=await fetch(p,{method:b?'POST':'GET',headers:{'X-API-Key':KEY,'Content-Type':'application/json'},body:b?JSON.stringify(b):undefined});return r.json()}
function send(b){api('/control',b).then(load)}
function setMain(){const v=parseInt(document.getElementById('fid').value,10);if(v>0)send({follow_id:v})}
function join(){const p=parseInt(document.getElementById('place').value,10),j=document.getElementById('job').value.trim();if(p>0&&j)send({action:'join',place:p,job:j})}
let mvol=0.6;
async function music(b){const r=await fetch('/music',{method:'POST',headers:{'X-API-Key':KEY,'Content-Type':'application/json'},body:JSON.stringify(b)});const d=await r.json();if(!d.ok)alert(d.error);load()}
function addSong(){const e=document.getElementById('murl');if(e.value.trim()){music({op:'add',url:e.value.trim(),by:'web'});e.value=''}}
function vol(d){music({op:'volume',value:Math.max(0,Math.min(1,mvol+d))})}
function mtime(s){s=Math.floor(s||0);return Math.floor(s/60)+':'+String(s%60).padStart(2,'0')}
function esc(s){return String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}
let filled=false;
async function load(){const s=await api('/status');const a=s.alt||{};const rows=[
['Status',s.alt_online?'<span class=ok>linked</span>':'<span class=warn>not linked (run pulse_alt.lua on the alt)</span>'],
['Account',esc(a.display||'-')+' <span class=dim>@'+esc(a.name||'-')+'</span>'],['Doing',esc(a.state||'-')],
['Sees main',a.sees_target?'yes':'no'],['Mode',esc(s.cmd.mode)],['Following ID',s.cmd.follow_id||'none set']];
const m=s.music||{};mvol=m.volume??mvol;const n=m.now;
document.getElementById('np').innerHTML=(n?(m.paused?'Paused: ':'Now: ')+esc(n.title)+' <span class=dim>'+mtime(n.pos)+(n.dur?' / '+mtime(n.dur):'')+'</span>':'Nothing playing')
+' <span class=dim>| '+(m.count||0)+' queued | vol '+Math.round(mvol*100)+'%</span>'+(m.error?'<br><span class=warn>'+esc(m.error)+'</span>':'');
document.getElementById('alt').innerHTML=rows.map(r=>'<tr><td class=dim>'+r[0]+'</td><td>'+r[1]+'</td></tr>').join('');
if(!filled){filled=true;if(s.cmd.follow_id)document.getElementById('fid').value=s.cmd.follow_id;
const pl=(s.main&&s.main.place)||a.place||'';if(pl)document.getElementById('place').value=pl;if(s.main&&s.main.job)document.getElementById('job').value=s.main.job}}
load();setInterval(load,1500);
</script></body></html>"""


def num(v, default=0):
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


class Handler(BaseHTTPRequestHandler):
    server_version = "PulseServer/1"

    def log_message(self, *a):
        pass

    def reply(self, code, obj, ctype="application/json"):
        body = obj.encode() if isinstance(obj, str) else json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def authed(self):
        if self.headers.get("X-API-Key") == KEY:
            return True
        self.reply(401, {"ok": False, "error": "bad key"})
        return False

    def body(self):
        n = num(self.headers.get("Content-Length"))
        if n <= 0 or n > 65536:
            return {}
        try:
            d = json.loads(self.rfile.read(n) or b"{}")
            return d if isinstance(d, dict) else {}
        except Exception:
            return {}

    def status(self):
        with lock:
            out = {"ok": True, "cmd": dict(cmd), "alt": dict(alt), "main": dict(main),
                   "alt_online": bool(alt) and time.time() - alt.get("t", 0) < ALT_TIMEOUT}
        out["music"] = player.status()
        return out

    def do_GET(self):
        if self.path in ("/", "/index.html"):
            return self.reply(200, PAGE.replace("%KEY%", json.dumps(KEY)), "text/html; charset=utf-8")
        if self.path == "/health":
            return self.reply(200, {"ok": True})
        if self.path == "/status":
            if self.authed():
                self.reply(200, self.status())
            return
        self.reply(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        if not self.authed():
            return
        b = self.body()
        if self.path == "/alt/beat":
            with lock:
                alt.clear()
                alt.update({k: b.get(k) for k in ("user_id", "name", "display", "place", "job", "x", "y", "z", "state", "target", "sees_target")})
                alt["t"] = time.time()
                out = {"ok": True, "cmd": dict(cmd)}
            return self.reply(200, out)
        if self.path == "/main/beat":  # optional: a main-side script reporting where you are
            with lock:
                uid = num(b.get("user_id"))
                if cmd["follow_id"] and uid != cmd["follow_id"]:  # hub run on the wrong account (often the alt): don't let it pose as the main
                    return self.reply(200, {"ok": True, "not_main": True, "main_id": cmd["follow_id"]})
                main.update({"user_id": uid, "place": num(b.get("place")), "job": str(b.get("job") or ""), "t": time.time()})
                if main["user_id"] > 0 and not cmd["follow_id"]:
                    cmd["follow_id"] = main["user_id"]
                    save_state()
            return self.reply(200, {"ok": True})
        if self.path == "/control":
            with lock:
                if b.get("mode") in ("follow", "stay"):
                    cmd["mode"] = b["mode"]
                if num(b.get("follow_id")) > 0:
                    cmd["follow_id"] = num(b.get("follow_id"))
                if b.get("dist") is not None:
                    cmd["dist"] = max(2, min(20, num(b.get("dist"), 4)))
                if b.get("action") == "join":
                    place, job = num(b.get("place") or main.get("place")), str(b.get("job") or main.get("job") or "")
                    if place <= 0 or not job:
                        return self.reply(400, {"ok": False, "error": "need place and job"})
                    cmd.update({"action": "join", "place": place, "job": job, "action_seq": cmd["action_seq"] + 1})
                save_state()
            return self.reply(200, self.status())
        if self.path == "/music":  # {op: add|skip|stop|pause|volume, url, value, by}
            op = b.get("op")
            err = player.add(b.get("url"), b.get("by")) if op == "add" else player.command(op, b.get("value"))
            if err:
                return self.reply(400, {"ok": False, "error": err})
            return self.reply(200, self.status())
        self.reply(404, {"ok": False, "error": "not found"})


if __name__ == "__main__":
    try:
        srv = ThreadingHTTPServer((HOST, PORT), Handler)
    except OSError as e:
        sys.exit(f"Port {PORT} is busy ({e}). Is the server already running?")
    write_key(KEY)
    print(f"Pulse server online at {URL}")
    print(f"Key written to {WORKSPACE}")
    if lavalink_enabled():
        print(f"Music: Lavalink only @ {LAVALINK['host']}:{LAVALINK['port']} (ytmsearch + /youtube/stream → CABLE)")
    else:
        print("ERROR: lavalink.json required for music. Copy lavalink.example.json and configure it.")
    print("Open the URL above in a browser to pick your main and send the alt to your server. Ctrl+C to stop.")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
