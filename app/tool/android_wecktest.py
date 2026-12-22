"""Spielt im Android-Emulator nach, ob es bei geschlossener App klingelt und die Aufgabe auf dem Bildschirm landet.

Aufruf mit laufendem Emulator: python3 tool/android_wecktest.py wecker.apk bilder
"""
import re
import subprocess
import sys
import time
from pathlib import Path

PAKET = "io.github.kaihrschmidpixel.wecker"
apk, bilder = sys.argv[1], Path(sys.argv[2])
bilder.mkdir(exist_ok=True)


def adb(*a):
    return subprocess.run(["adb", *a], capture_output=True, timeout=90).stdout


def bild(name):
    (bilder / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p"))


def oberflaeche():
    adb("shell", "uiautomator", "dump", "/sdcard/u.xml")
    return adb("shell", "cat", "/sdcard/u.xml").decode(errors="replace")


def finde(text, sekunden=30, wischen=False):
    ende = time.time() + sekunden
    while time.time() < ende:
        for k in re.findall(r"<node [^>]*>", oberflaeche()):
            m = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', k)
            if text in k and m:
                x1, y1, x2, y2 = map(int, m.groups())
                if y2 > y1:
                    return (x1 + x2) // 2, (y1 + y2) // 2
        if wischen:
            adb("shell", "input", "swipe", str(breite // 2), str(hoehe * 7 // 10), str(breite // 2), str(hoehe * 3 // 10), "300")
        time.sleep(1)
    return None


def klingelt():
    return b"Klingeldienst" in adb("shell", "dumpsys", "activity", "services", PAKET)


def pruefe(ok, was):
    print(("ok: " if ok else "FEHLER: ") + was, flush=True)
    if not ok:
        bild("fehler")
        print(oberflaeche()[:6000])
        print(adb("logcat", "-d", "-t", "300").decode(errors="replace"))
        sys.exit(1)


breite, hoehe = map(int, re.findall(rb"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1])
# Der Emulator ist langsam: „Launcher reagiert nicht“ soll die App nicht verdecken
adb("shell", "settings", "put", "global", "hide_error_dialogs", "1")
adb("shell", "am", "broadcast", "-a", "android.intent.action.CLOSE_SYSTEM_DIALOGS")
adb("install", "-r", "-g", apk)
adb("shell", "am", "start", "-n", f"{PAKET}/.MainActivity")
pruefe(finde("Wecker an", 90), "Startseite erscheint")
bild("1-startseite")
p = finde("Probealarm in", 40, wischen=True)
pruefe(p, "Knopf für den Probealarm")
bild("2-einstellungen")
adb("shell", "input", "tap", *map(str, p))
time.sleep(2)
adb("shell", "input", "keyevent", "KEYCODE_HOME")
adb("shell", "am", "kill", PAKET)  # Prozess weg, wie wenn das System aufräumt
adb("shell", "input", "keyevent", "KEYCODE_SLEEP")
pruefe(not klingelt(), "vorher ist Ruhe")
ende = time.time() + 40
while time.time() < ende and not klingelt():
    time.sleep(1)
pruefe(klingelt(), "klingelt bei beendeter App und schwarzem Bildschirm")
pruefe(finde("Probealarm abbrechen", 60), "Aufgabe erscheint von selbst über dem Sperrbildschirm")
bild("3-aufgabe")
adb("shell", "input", "keyevent", "KEYCODE_HOME")
time.sleep(3)
pruefe(klingelt(), "klingelt nach dem Verlassen der App weiter")
adb("shell", "am", "start", "-n", f"{PAKET}/.MainActivity")
p = finde("Probealarm abbrechen", 30)
pruefe(p, "Aufgabe steht weiter an")
adb("shell", "input", "tap", *map(str, p))
time.sleep(4)
pruefe(not klingelt(), "nach dem Ende ist Ruhe")
bild("4-ruhe")
