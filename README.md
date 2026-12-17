# Wecker

Ein Mac-Wecker, den man nicht einfach im Halbschlaf wegdrückt. Er klingelt in einem anderen Raum, und ausschalten lässt er sich nur, indem man mit dem Handy einen QR-Code auf dem Bildschirm scannt. Man muss also aufstehen und hingehen.

*A macOS alarm clock you can only turn off by walking over and scanning a QR code with your phone.*

## Die Idee

1. Der Handy-Wecker klingelt wie gewohnt am Bett.
2. Ein paar Minuten später (`vorlauf`) zeigt der Mac schon still einen QR-Code. Wer jetzt scannt, hat Ruhe.
3. Wer nicht scannt, bekommt zur Weckzeit den Mac-Alarm: Vollbild, Lautsprecher auf Maximum, nicht wegzuklicken.

Hinter dem QR-Code steckt ein Link mit einem Einmal-Code, der jeden Morgen neu erzeugt wird. Ein abfotografierter Code von gestern funktioniert also nicht.

Weitere Details:
- Spielt immer über die eingebauten Lautsprecher, auch wenn Kopfhörer oder Bluetooth verbunden sind. Die Lautstärke steigt in 2 Minuten von 20 % auf 100 % und wird danach zurückgesetzt.
- Hintergrund: ein animierter Sonnenaufgang, jeden Tag mit anderen Bergen.
- Weckton: eine eigene Synthese von Griegs „Morgenstimmung“ (gemeinfrei). Eigene Töne gehen auch, siehe unten.
- Klingelt nach einem Absturz oder Neustart weiter. Ohne WLAN erscheint nach 3 Minuten ein Notfallcode zum Abtippen.

> **Windows oder Linux?** Im Ordner [`python`](python) liegt eine plattformunabhängige Fassung mit denselben Einstellungen.
>
> **Android-Handy am Bett?** Im Ordner [`android`](android) liegt eine App, die nur per Scan des Stations-Codes oder eines Ausdrucks ausgeht.

## Voraussetzungen

- macOS mit den Xcode Command Line Tools (`xcode-select --install`)
- Handy und Mac im selben WLAN
- Der Mac muss morgens aufgeklappt am Netzteil hängen. Mit zugeklapptem Deckel im Akkubetrieb wacht macOS nur stumm auf, und der Alarm fällt aus.

## Installation

```sh
git clone https://github.com/kaihrschmid-pixel/wecker.git
cd wecker
./install.sh
```

Damit der Mac auch aus dem Ruhezustand aufwacht (Uhrzeit ein paar Minuten vor deinem Vorlauf):

```sh
sudo pmset repeat wakeorpoweron MTWRFSU 06:20:00
```

## Einstellungen

`~/Library/Application Support/Wecker/config.json` (Änderungen wirken sofort):

| Feld | Bedeutung |
|---|---|
| `time` | Weckzeit, z. B. `"06:30"` |
| `days` | Wochentage, 1 = Montag … 7 = Sonntag |
| `vorlauf` | Minuten vor `time`, in denen der QR-Code schon still angezeigt wird (0 bis 60) |
| `name` | Optional, für die Begrüßung nach dem Scan |
| `port` | Optional, fester Port für die iPad-Station (Standard 8737) |
| `aufgabe` | Wie der Alarm ausgeht: `"qr"` (Standard, QR-Code scannen), `"text"` (einen motivierenden Spruch am Mac oder an der iPad-Station genau abtippen) oder `"beide"` (scannen, dann den Spruch am Handy abtippen) |

Eigener Weckton: `sound.m4a`, `sound.mp3` oder `sound.wav` neben die `config.json` legen.

### Spruch abtippen

Mit `"aufgabe": "text"` oder `"beide"` erscheint jeden Morgen ein anderer motivierender Satz, der genau abgetippt werden muss. Groß- und Kleinschreibung und Satzzeichen zählen, doppelte Leerzeichen und typografische Anführungszeichen der Handy-Autokorrektur nicht. Bei einem Fehler zeigt der Wecker, wie viele Zeichen von vorne schon stimmen. Einfügen per Zwischenablage ist gesperrt.

Die Sätze stehen in [`sprueche.txt`](sprueche.txt), einer pro Zeile. Eigene Sätze: eine `sprueche.txt` neben die `config.json` legen.


## iPad als Weckstation (optional)

Ein altes iPad kann als zweite Station dienen, z. B. in der Küche an der Kaffeemaschine. Es zeigt eine große Uhr, zur Weckzeit denselben QR-Code wie der Mac und klingelt mit. Gescannt wird wie gewohnt mit dem Handy, egal ob am Mac oder am iPad. Der Mac bleibt das Gehirn und muss dafür im selben WLAN laufen, darf aber auch in einem anderen Raum stehen.

1. Adresse der Station auf dem Mac anzeigen:
   `~/Applications/Wecker.app/Contents/MacOS/Wecker --station-url`
2. Die Adresse auf dem iPad in Safari öffnen und „Station starten“ antippen. Erst nach diesem Tippen darf das iPad Ton abspielen.
3. Damit die Seite die Nacht übersteht:
   - iPad ans Ladekabel, unter *Einstellungen › Anzeige & Helligkeit › Automatische Sperre* „Nie“ wählen.
   - Lautstärke am iPad hochdrehen; die Seite kann sie nicht selbst steuern.
   - Am besten mit *Geführter Zugriff* (Bedienungshilfen) sperren, dann bleibt die Seite im Vordergrund.

Die Adresse enthält einen geheimen Schlüssel (`station-key` neben der `config.json`), damit nicht jedes Gerät im WLAN den Code abrufen kann. Wer schummeln will, könnte sie aber aufs Handy holen – also lieber nicht dort speichern. Löschst du die Datei, entsteht beim nächsten Start ein neuer Schlüssel.

## Nützliche Befehle

- Probe-Alarm (laut, endet nach 60 s): `~/Applications/Wecker.app/Contents/MacOS/Wecker --test --autoend 60`
- Leise im Fenster testen: `… --test --mute --window --autoend 30`
- Neu bauen: `./build.sh`, danach `launchctl kickstart -k gui/$(id -u)/local.wecker`
- Log: `~/Library/Logs/Wecker.log`
- Deinstallieren: `launchctl bootout gui/$(id -u)/local.wecker`, dann `~/Library/LaunchAgents/local.wecker.plist` und `~/Applications/Wecker.app` löschen. Aufwachzeit zurücknehmen: `sudo pmset repeat cancel`

## Weckton selbst erzeugen

`morgenstimmung.py` synthetisiert die Melodie als WAV (braucht `numpy`), `pegel.py` gleicht leise Stellen an:

```sh
python3 morgenstimmung.py
python3 pegel.py morgenstimmung.wav laut.wav
afconvert -f m4af -d aac laut.wav morgenstimmung.m4a
```

## Lizenz

MIT, siehe [LICENSE](LICENSE).
