"""Selbsttest der drei Ausschalt-Aufgaben (qr, text, beide), ohne Bildschirm und Ton.

Aufruf: python3 python/selbsttest.py
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent


def get(u):
    try:
        r = urllib.request.urlopen(u, timeout=5)
        return r.status, r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


def run(mode: str, cfg: Path) -> None:
    (cfg / "wecker").mkdir(parents=True, exist_ok=True)
    (cfg / "wecker" / "config.json").write_text(json.dumps({"aufgabe": mode}), encoding="utf-8")
    env = dict(os.environ, XDG_CONFIG_HOME=str(cfg), APPDATA=str(cfg), HOME=str(cfg))
    p = subprocess.Popen([sys.executable, str(HERE / "wecker.py"), "--test", "--no-screen", "--mute"],
                         env=env, stdout=subprocess.PIPE, text=True)
    try:
        st = next(m.group(1) for line in p.stdout if (m := re.search(r"Station: (\S+)", line)))
        base = st.split("/k/")[0]
        time.sleep(0.5)
        s = json.loads(get(st + "/status")[1])
        assert s["s"] == "ring" and s["a"] == mode, s
        if mode == "text":
            assert s["u"] == "" and s["t"], s
            j = json.loads(get(st + "/tippen?t=Ich%20bin")[1])
            assert not j["ok"] and ("Zeichen" in j["fehler"] or "Anfang" in j["fehler"]), j
            assert get(st + "/qr.png")[0] == 404
            # Leerraum und typografische Zeichen zählen nicht als Fehler
            j = json.loads(get(st + "/tippen?" + urllib.parse.urlencode({"t": "  " + s["t"].replace(" ", "  ") + " "}))[1])
            assert j["ok"], j
        else:
            tok = s["u"].rsplit("/", 1)[1]
            assert get(f"{base}/aus/falsch?json=1")[0] == 404
            c, b = get(f"{base}/aus/{tok}?json=1")
            j = json.loads(b)
            if mode == "beide":
                assert c == 200 and not j["ok"] and j["spruch"], j
                c, b = get(f"{base}/aus/{tok}")
                assert "Tippe diesen Satz" in b
                c, b = get(f"{base}/aus/{tok}?" + urllib.parse.urlencode({"t": j["spruch"][:12] + "#"}))
                assert "Die ersten 12 Zeichen stimmen" in b, b
                c, b = get(f"{base}/aus/{tok}?" + urllib.parse.urlencode({"t": j["spruch"]}))
                assert c == 200 and "Guten Morgen" in b, b
            else:
                assert j == {"ok": True}, j
        time.sleep(0.3)
        assert json.loads(get(st + "/status")[1])["s"] == "idle"
        print(f"{mode}: ok")
    finally:
        p.kill()
        p.wait()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        for m in ("qr", "text", "beide"):
            run(m, Path(d))
