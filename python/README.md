# Wecker für Windows, Linux und Mac (Python)

Dieselbe Idee wie die Mac-App, aber plattformunabhängig: ein kleiner Python-Dienst, der zur Weckzeit ein Vollbild-Fenster mit QR-Code öffnet und klingelt. Aus geht er nur per Handy-Scan. Jedes Tablet im WLAN kann zusätzlich als Station dienen (iPad, Android, alter Laptop).

Was gleich ist wie bei der Mac-App: `config.json` mit `time`, `days`, `vorlauf`, `name`, `port`, `aufgabe` (QR-Code, Spruch abtippen oder beides, siehe Haupt-README), die stille Scan-Phase, ein täglich neuer Code, Weiterklingeln nach Absturz und der Notfallcode ohne WLAN.

Was anders ist:
- Statt des animierten Sonnenaufgangs zeigt das Fenster eine ruhige Uhr, die zur Weckzeit gelb wird.
- Das Weckfenster ist ein Browser im Kiosk-Modus (Chrome, Edge, Brave oder Chromium). Edge ist auf jedem Windows schon da. Schließt man das Fenster, öffnet der Wecker es nach einer Sekunde wieder.
- Die Lautstärke wird beim Klingeln auf 100 % gestellt, die Musik selbst steigt in 2 Minuten von leise auf laut. Ausgegeben wird über das Standard-Ausgabegerät, nicht zwingend über die eingebauten Lautsprecher.

## Einrichten

Voraussetzung: Python 3.9 oder neuer und `python3 -m pip install segno`.

**Windows:** Python von python.org installieren (Haken bei „Add python.exe to PATH“), dann im Ordner `python`:
```powershell
powershell -ExecutionPolicy Bypass -File install-windows.ps1 -Aufwachen 06:24
```
Das legt zwei Aufgaben in der Aufgabenplanung an: „Wecker“ startet beim Anmelden, „Wecker aufwecken“ holt den Rechner morgens aus dem Energiesparmodus. Dafür muss in den Energieoptionen „Zeitgeber zur Aktivierung zulassen“ eingeschaltet sein. Konfiguration: `%APPDATA%\Wecker\config.json`.

**Linux:** `wecker.service` nach `~/.config/systemd/user/` kopieren, Pfad anpassen, `systemctl --user enable --now wecker`. Konfiguration: `~/.config/wecker/config.json`. Chromium aus manchen Distributionen kann kein AAC: dann eine `sound.mp3` neben die Konfiguration legen. Aufwachen aus dem Ruhezustand: `sudo rtcwake -m no -t $(date -d 'tomorrow 06:24' +%s)` (z. B. per Cronjob).

**Mac:** Am besten die Swift-App im Hauptordner nehmen, sie kann mehr (Notfall-Sperren, eingebaute Lautsprecher). Python läuft aber auch: `python3 wecker.py`.

## Befehle

- Probe-Alarm (endet nach 60 s): `python3 wecker.py --test --autoend 60`
- Probe der stillen Phase: `python3 wecker.py --test --silent`
- Im Fenster statt Vollbild: zusätzlich `--window`
- Adresse für ein Tablet als Station: `python3 wecker.py --station-url`
- Selbsttest der Ausschalt-Aufgaben (ohne Bildschirm und Ton): `python3 selbsttest.py`
- Log: `wecker.log` neben der Konfiguration
