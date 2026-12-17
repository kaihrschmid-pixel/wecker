#!/usr/bin/env python3
"""Wecker für Windows, Linux und macOS.

Ein kleiner Dienst, der zur Weckzeit einen QR-Code im Vollbild zeigt und klingelt.
Aus geht er nur, wenn man den Code mit dem Handy scannt.

Aufruf:
  wecker.py                  normaler Betrieb (per Autostart)
  wecker.py --test           sofort Alarm (Probe), mit --autoend 60 endet er nach 60 s
  wecker.py --test --silent  Probe der stillen Scan-Phase
  wecker.py --station-url    Adresse für ein Tablet als zusätzliche Station ausgeben
"""
import datetime as dt
import http.server
import io
import json
import os
import platform
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

try:
    import segno
except ImportError:
    sys.exit("Bitte zuerst installieren: python3 -m pip install segno")

HERE = Path(__file__).resolve().parent
SYSTEM = platform.system()  # "Windows", "Darwin", "Linux"
ARGS = sys.argv[1:]
TEST = "--test" in ARGS


def config_dir() -> Path:
    if SYSTEM == "Windows":
        d = Path(os.environ.get("APPDATA", Path.home())) / "Wecker"
    elif SYSTEM == "Darwin":
        d = Path.home() / "Library/Application Support/Wecker"
    else:
        d = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "wecker"
    d.mkdir(parents=True, exist_ok=True)
    return d


DIR = config_dir()
LOG = DIR / "wecker.log"


def log(s: str) -> None:
    line = f"{dt.datetime.now():%Y-%m-%d %H:%M:%S} {s}"
    print(line, flush=True)
    try:
        with LOG.open("a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass


def arg_value(name: str):
    if name in ARGS and ARGS.index(name) + 1 < len(ARGS):
        return ARGS[ARGS.index(name) + 1]
    return None


# MARK: Konfiguration und Zustand
DEFAULTS = {"time": "06:30", "days": [1, 2, 3, 4, 5], "vorlauf": 0, "name": None, "port": 8737,
            "browser": None, "lautstaerke": True}


def load_json(name: str, default: dict) -> dict:
    try:
        data = json.loads((DIR / name).read_text(encoding="utf-8"))
        return {**default, **data} if isinstance(data, dict) else dict(default)
    except FileNotFoundError:
        return dict(default)
    except (OSError, ValueError):
        log(f"{name} ungültig, nutze Standard")
        return dict(default)


def config() -> dict:
    return load_json("config.json", DEFAULTS)


def save_state(day: str, started: bool, stopped: bool) -> None:
    tmp = DIR / "state.json.tmp"
    tmp.write_text(json.dumps({"day": day, "started": started, "stopped": stopped}), encoding="utf-8")
    os.replace(tmp, DIR / "state.json")


def alarm_time(c: dict, now: dt.datetime) -> dt.datetime:
    try:
        h, m = (int(x) for x in str(c["time"]).split(":"))
        return now.replace(hour=h, minute=m, second=0, microsecond=0)
    except (ValueError, TypeError):
        return now.replace(hour=6, minute=30, second=0, microsecond=0)


def day_key(d: dt.datetime) -> str:
    return d.strftime("%Y-%m-%d")


def station_key() -> str:
    f = DIR / "station-key"
    try:
        k = f.read_text(encoding="utf-8").strip()
        if len(k) >= 8:
            return k
    except OSError:
        pass
    k = secrets.token_hex(6)
    f.write_text(k, encoding="utf-8")
    return k


def local_ip():
    """IP im WLAN/LAN, ohne dass ein Paket verschickt wird. None ohne Netz."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        return None if ip.startswith(("127.", "169.254.", "0.")) else ip
    except OSError:
        return None
    finally:
        s.close()


def sound_file():
    for ext in ("m4a", "mp3", "wav", "ogg"):
        p = DIR / f"sound.{ext}"
        if p.exists():
            return p
    for p in (HERE / "morgenstimmung.m4a", HERE.parent / "morgenstimmung.m4a"):
        if p.exists():
            return p
    return None


# MARK: Betriebssystem: Lautstärke, Schlaf verhindern, Browser
def set_max_volume() -> None:
    try:
        if SYSTEM == "Darwin":
            subprocess.run(["osascript", "-e", "set volume output volume 100 without output muted"], timeout=5)
        elif SYSTEM == "Linux":
            if shutil.which("pactl"):
                subprocess.run(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "0"], timeout=5)
                subprocess.run(["pactl", "set-sink-volume", "@DEFAULT_SINK@", "100%"], timeout=5)
            elif shutil.which("amixer"):
                subprocess.run(["amixer", "-q", "set", "Master", "100%", "unmute"], timeout=5)
        elif SYSTEM == "Windows":
            # 50x "Lauter" = 100 %; Stummschaltung hebt Windows dabei mit auf
            import ctypes
            for _ in range(50):
                ctypes.windll.user32.keybd_event(0xAF, 0, 0, 0)
                ctypes.windll.user32.keybd_event(0xAF, 0, 2, 0)
    except Exception as e:  # Lautstärke ist nett, aber kein Grund abzustürzen
        log(f"Lautstärke: {e}")


class Awake:
    """Hält den Rechner wach, solange der Alarm läuft oder bald fällig ist."""

    def __init__(self):
        self.on = False
        self.proc = None

    def set(self, on: bool) -> None:
        if on == self.on:
            return
        self.on = on
        try:
            if SYSTEM == "Windows":
                import ctypes
                # ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
                ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | (0x3 if on else 0))
            elif on:
                cmd = None
                if SYSTEM == "Darwin":
                    cmd = ["caffeinate", "-dis", "-w", str(os.getpid())]
                elif shutil.which("systemd-inhibit"):
                    cmd = ["systemd-inhibit", "--what=sleep:idle", "--who=Wecker", "--why=Alarm",
                           "sleep", "infinity"]
                if cmd:
                    self.proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            elif self.proc:
                self.proc.terminate()
                self.proc = None
        except Exception as e:
            log(f"Wachhalten: {e}")


def find_browser(c: dict):
    """Chrome, Edge, Brave oder Chromium. Die erlauben Ton ohne vorheriges Tippen."""
    if c.get("browser"):
        return c["browser"]
    if SYSTEM == "Windows":
        roots = [os.environ.get(k, "") for k in ("PROGRAMFILES", "PROGRAMFILES(X86)", "LOCALAPPDATA")]
        rel = [r"Microsoft\Edge\Application\msedge.exe", r"Google\Chrome\Application\chrome.exe",
               r"BraveSoftware\Brave-Browser\Application\brave.exe"]
        cands = [str(Path(r) / x) for r in roots if r for x in rel]
    elif SYSTEM == "Darwin":
        cands = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                 "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
                 "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
                 "/Applications/Chromium.app/Contents/MacOS/Chromium"]
    else:
        cands = [shutil.which(x) or "" for x in
                 ("google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "microsoft-edge", "brave-browser")]
    return next((p for p in cands if p and Path(p).exists()), None)


class Screen:
    """Eigenes Browserfenster im Vollbild (Kiosk). Wird neu gestartet, wenn man es schließt."""

    def __init__(self):
        self.proc = None
        self.warned = False

    def ensure(self, url: str) -> None:
        if self.proc and self.proc.poll() is None:
            return
        b = find_browser(config())
        if not b:
            if not self.warned:
                log("Kein Chrome/Edge/Chromium gefunden; Alarm nur auf den Stationen. 'browser' in config.json setzen.")
                self.warned = True
            return
        if self.proc:
            log("Weckfenster wurde geschlossen, öffne es neu")
        profile = DIR / "browser-profil"  # eigenes Profil, damit es ein eigener Prozess bleibt
        windowed = "--window" in ARGS
        cmd = [b, f"--user-data-dir={profile}", "--autoplay-policy=no-user-gesture-required",
               "--no-first-run", "--no-default-browser-check", "--disable-session-crashed-bubble",
               "--disable-features=Translate", "--disable-pinch", "--overscroll-history-navigation=0",
               f"--app={url}" if windowed else "--kiosk", *([] if windowed else [url])]
        try:
            self.proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError as e:
            log(f"Browser-Start fehlgeschlagen: {e}")

    def close(self) -> None:
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        self.proc = None


# MARK: Wecker
class Wecker:
    def __init__(self):
        self.lock = threading.RLock()
        self.ringing = False
        self.silent_until = None
        self.token = ""
        self.no_net_since = None
        self.last_tick = dt.datetime.now()
        self.key = station_key()
        self.awake = Awake()
        self.screen = Screen()
        self.port = None

    # Zustand für die Stationen
    def scan_url(self) -> str:
        ip = local_ip()
        return f"http://{ip}:{self.port}/aus/{self.token}" if ip and self.ringing else ""

    def status(self) -> dict:
        with self.lock:
            state = "idle" if not self.ringing else ("silent" if self.silent_until else "ring")
            notfall = ""
            if self.ringing and self.no_net_since and time.time() - self.no_net_since > 180:
                notfall = self.token  # sonst wäre der Wecker ohne WLAN unstoppbar
            return {"s": state, "u": self.scan_url(), "n": notfall,
                    "until": self.silent_until.strftime("%H:%M") if self.silent_until else "",
                    "name": config().get("name") or ""}

    def start(self, silent_until=None) -> None:
        with self.lock:
            self.ringing, self.silent_until = True, silent_until
            self.token = secrets.token_hex(16)
            log("Stille Scan-Phase" if silent_until else "Alarm startet")
            self.awake.set(True)
            if not silent_until:
                self.begin_sound()
        self.show()

    def begin_sound(self) -> None:
        if config().get("lautstaerke", True) and "--mute" not in ARGS:
            set_max_volume()

    def show(self) -> None:
        if "--no-screen" not in ARGS:
            self.screen.ensure(f"http://127.0.0.1:{self.port}/k/{self.key}?local=1")

    def stop(self, why: str) -> None:
        with self.lock:
            if not self.ringing:
                return
            self.ringing, self.silent_until, self.token = False, None, ""
            log(f"Alarm aus: {why}")
            if not TEST:
                save_state(day_key(dt.datetime.now()), True, True)
        # Begrüßung kurz stehen lassen, dann Fenster schließen
        threading.Timer(8, self.screen.close).start()
        if TEST:
            threading.Timer(9, lambda: os._exit(0)).start()

    def check_token(self, t: str) -> bool:
        with self.lock:
            return self.ringing and bool(self.token) and secrets.compare_digest(t, self.token)

    def tick(self) -> None:
        now = dt.datetime.now()
        gap = (now - self.last_tick).total_seconds()
        self.last_tick = now
        with self.lock:
            if self.ringing:
                self.no_net_since = None if local_ip() else (self.no_net_since or time.time())
        if self.ringing and self.silent_until and now >= self.silent_until:  # nicht rechtzeitig gescannt
            with self.lock:
                self.silent_until = None
                if not TEST:
                    save_state(day_key(now), True, False)
                log("Alarm startet")
                self.begin_sound()
        if TEST:
            if self.ringing:
                self.show()
            return
        c = config()
        today = alarm_time(c, now)
        lead = max(0, min(60, int(c.get("vorlauf") or 0))) * 60
        days = c.get("days") or []
        if self.ringing and gap > 600 and now >= today + dt.timedelta(minutes=30):
            self.stop("verpasst, Rechner hat geschlafen")
        if self.ringing:
            self.show()
            return
        s = load_json("state.json", {"day": "", "started": False, "stopped": False})
        mine = s["day"] == day_key(now)
        is_day = now.isoweekday() in days
        due = is_day and today <= now < today + dt.timedelta(minutes=30)
        resume = mine and s["started"] and not s["stopped"] and now < today + dt.timedelta(hours=1)  # nach Absturz weiter
        if (due and not (mine and s["stopped"])) or resume:
            save_state(day_key(now), True, False)
            self.start()
        elif lead and is_day and today - dt.timedelta(seconds=lead) <= now < today and not (mine and s["stopped"]):
            self.start(silent_until=today)
        else:
            nxt = today if now < today else today + dt.timedelta(days=1)
            self.awake.set(nxt.isoweekday() in days and (nxt - now).total_seconds() < 300 + lead)


# MARK: Webserver: Scan-Link und Stationen
STATION_HTML = (HERE / "station.html").read_text(encoding="utf-8")


def page(msg: str) -> bytes:
    return ("<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>"
            "<body style='font:700 34px -apple-system,Segoe UI,sans-serif;text-align:center;"
            f"padding:35vh 20px;background:#ffd35c'>{msg}").encode()


def make_handler(w: Wecker):
    st = f"/k/{w.key}"
    types = {".mp3": "audio/mpeg", ".wav": "audio/wav", ".ogg": "audio/ogg"}

    class H(http.server.BaseHTTPRequestHandler):
        def send(self, code: int, ctype: str, body: bytes) -> None:
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            path = self.path.split("?", 1)[0]
            html = "text/html; charset=utf-8"
            if path.startswith("/aus/"):
                ok = w.check_token(path[5:])
                name = config().get("name")
                self.send(200 if ok else 404, html,
                          page(f"Guten Morgen{', ' + name if name else ''}! ☀️" if ok else "Dieser Code ist ungültig."))
                if ok:
                    w.stop("QR-Code gescannt")
            elif path == st:
                self.send(200, html, STATION_HTML.replace("%KEY%", w.key).encode())
            elif path == st + "/status":
                self.send(200, "application/json", json.dumps(w.status()).encode())
            elif path == st + "/qr.png" and (u := w.scan_url()):
                buf = io.BytesIO()
                segno.make(u, error="m").save(buf, kind="png", scale=12, border=2)
                self.send(200, "image/png", buf.getvalue())
            elif path == st + "/sound" and (f := sound_file()):
                self.send(200, types.get(f.suffix, "audio/mp4"), f.read_bytes())
            else:
                self.send(404, html, page("Nicht gefunden."))

        def log_message(self, *a):
            pass

    return H


def main() -> None:
    w = Wecker()
    port = int(config().get("port") or 8737)
    if "--station-url" in ARGS:
        print(f"http://{local_ip() or '<IP-dieses-Rechners>'}:{port}/k/{w.key}")
        return
    if TEST:  # Probe auf freiem Port, damit sie neben dem laufenden Wecker geht
        port = 0
    server = http.server.ThreadingHTTPServer(("0.0.0.0", port), make_handler(w))
    w.port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    log(f"bereit, Port {w.port}, Konfiguration: {DIR}")
    if TEST:
        log(f"Station: http://127.0.0.1:{w.port}/k/{w.key}")
        w.start(silent_until=dt.datetime.now() + dt.timedelta(seconds=60) if "--silent" in ARGS else None)
        if (s := arg_value("--autoend")):
            threading.Timer(float(s), lambda: w.stop("Auto-Ende")).start()
    while True:
        try:
            w.tick()
        except Exception as e:
            log(f"Fehler: {e!r}")
        time.sleep(1)


if __name__ == "__main__":
    main()
