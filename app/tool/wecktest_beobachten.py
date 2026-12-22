"""Beobachtet den iPhone-Simulator von außen: Klingelt es bei beendeter App, und zwei Minuten später von selbst wieder?

Als Klingeln zählt der Alarm auf dem Bildschirm oder ein Absturz des Startbildschirms genau beim Start des Wecktons
(Fehler des iOS-26.5-Simulators in Apples ToneLibrary). Aufruf: wecktest_beobachten.py <Simulator-ID> <Bilderordner>
"""
import json
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

from PIL import Image

DAUER, ABSTAND = 420, 90  # Sekunden: so lange beobachten, so weit müssen zwei Alarme auseinanderliegen
BERICHTE = Path.home() / "Library/Logs/DiagnosticReports"


def alarm_sichtbar(datei: Path) -> bool:
    """Links oben steht beim Alarm das große orange Weckersymbol."""
    b = Image.open(datei).convert("RGB")
    w, h = b.size
    punkte = list(b.crop((int(w * .055), int(h * .06), int(w * .165), int(h * .135))).resize((40, 60)).getdata())
    return sum(r > 200 and 90 < g < 190 and bl < 90 for r, g, bl in punkte) / len(punkte) > .2


def weckton_abstuerze(ab: float) -> dict:
    """Zeitpunkte, zu denen der Startbildschirm beim Start eines Wecktons abgestürzt ist."""
    r = {}
    for f in BERICHTE.glob("SpringBoard-*.ips"):
        try:
            text = f.read_text()
            j = json.loads(text.split("\n", 1)[1])
            t = datetime.strptime(j["captureTime"], "%Y-%m-%d %H:%M:%S.%f %z").timestamp()
        except (OSError, ValueError, KeyError, IndexError):
            continue  # Bericht wird vielleicht gerade noch geschrieben
        if t >= ab and "TLAlertQueuePlayerController _startPlayback" in text:
            r[f.name] = t
    return r


def pause(zeiten: list) -> float:
    """Längste Ruhe zwischen zwei Anzeichen. Ein Alarm, der nur stehen bleibt, zählt so nicht doppelt."""
    return max((b - a for a, b in zip(zeiten, zeiten[1:])), default=0)


def main() -> None:
    geraet, ziel = sys.argv[1], Path(sys.argv[2])
    start, gesehen, n = time.time(), [], 0
    while True:
        jetzt = time.time()
        bild = ziel / "schirm.png"
        ok = subprocess.run(["xcrun", "simctl", "io", geraet, "screenshot", str(bild)], capture_output=True).returncode == 0
        if ok and alarm_sichtbar(bild):
            print(f"{jetzt - start:5.0f} s  Alarm auf dem Bildschirm", flush=True)
            if not any(jetzt - t < ABSTAND for _, t in gesehen):
                n += 1
                bild.rename(ziel / f"alarm-{n}.png")
            gesehen.append(("Bildschirm", jetzt))
        zeiten = sorted([t for _, t in gesehen] + list(weckton_abstuerze(start).values()))
        if pause(zeiten) >= ABSTAND:
            break
        if jetzt - start > DAUER:
            break
        time.sleep(1)
    for name, t in weckton_abstuerze(start).items():
        print(f"{t - start:5.0f} s  Weckton gestartet, Startbildschirm abgestürzt ({name})")
    (ziel / "schirm.png").rename(ziel / "zuletzt.png") if (ziel / "schirm.png").exists() else None
    if not zeiten:
        sys.exit("FEHLER: Bei beendeter App hat es nicht geklingelt.")
    if pause(zeiten) < ABSTAND:
        sys.exit("FEHLER: Es hat nur einmal geklingelt, das Nachwecken fehlt.")
    print(f"ok: klingelt bei beendeter App, und nach {pause(zeiten):.0f} s Ruhe wieder")


if __name__ == "__main__":
    main()
