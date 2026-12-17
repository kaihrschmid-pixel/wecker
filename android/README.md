# Android-App: Wecker am Bett

Der Handy-Wecker zur Fassung auf Mac, PC oder Tablet. Er klingelt am Bett und geht nur aus, wenn du einen QR-Code scannst:

- **den Code der Weckstation** (Mac, PC oder Tablet in der Küche). Die App ruft dann den Link der Station auf, sodass auch Mac und Tablet verstummen. Handy und Station müssen im selben WLAN sein.
- **oder deinen Ausdruck**, als Notlösung ohne WLAN. Den Code zeigt die App unter „Ausdruck-Code zeigen“. Screenshot machen, ausdrucken und in die Küche hängen.

In der App lässt sich unter „Ausschalten durch“ wählen: nur scannen, nur einen motivierenden Spruch abtippen, oder erst scannen und dann den Spruch abtippen. Verlangt die Weckstation selbst einen Spruch (`"aufgabe": "beide"`), zeigt die App nach dem Scan deren Satz, und Station und Handy verstummen zusammen. Die Sätze stehen in `app/src/main/res/raw/sprueche.txt` (Kopie von `sprueche.txt` im Hauptordner).

Damit man nicht schummelt:
- Die Alarm-Lautstärke wird alle 2 Sekunden wieder auf Maximum gestellt, die Musik steigt in 2 Minuten von leise auf laut.
- Die Zurück-Taste tut nichts. Öffnet man die App, landet man wieder auf dem Alarm.
- Startet man das Handy neu, klingelt es danach weiter.
- Nach einer Stunde hört es von selbst auf, damit der Akku nicht leerläuft.

## Zusammenspiel mit der Station

Stell die Station so ein, dass ihr QR-Code schon da ist, wenn das Handy klingelt. Beispiel: Handy 05:30, Station `"time": "05:35"` und `"vorlauf": 5`. Dann zeigt die Station ab 05:30 still den Code, und erst um 05:35 klingelt sie selbst, falls du bis dahin nicht gescannt hast.

## Installieren

Die App wird bei jeder Änderung automatisch auf GitHub gebaut. Die neueste Fassung gibt es unter **Releases › Android-App (neueste Fassung)** als `wecker.apk`. Auf dem Handy herunterladen, öffnen und das Installieren aus dieser Quelle erlauben.

Beim ersten Start fragt die App nach Kamera und Benachrichtigungen. Rote Hinweise in der App führen direkt zu weiteren Einstellungen (Vollbild-Alarm, exakte Alarme). Bei manchen Herstellern (Xiaomi, Huawei, Samsung) hilft es zusätzlich, die Akku-Optimierung für den Wecker auszuschalten.

Selbst bauen: `cd android && ./gradlew assembleDebug` (braucht das Android SDK).
