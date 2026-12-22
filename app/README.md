# Wecker-App

Eine App für iPhone, iPad, Mac, Android, Windows und Linux. Alle Geräte teilen sich eine Weckzeit, und der Alarm geht erst aus, wenn du eine Denkaufgabe gelöst hast.

## So läuft ein Morgen

1. **Am Bett:** Das Handy klingelt zur Weckzeit. Du löst eine Aufgabe: Spruch abtippen, Kopfrechnen, Muster merken oder Zahlen suchen.
2. **Aufstehen:** Dann hast du drei Minuten, um zur Weckstation zu laufen (Mac, iPad oder PC in einem anderen Raum) und dort den Code zu scannen.
3. **Geschafft:** Alle Geräte sind still, und du bekommst eine kleine Überraschung. Bist du zu langsam, klingelt das Handy wieder, und nach ein paar Minuten auch die Station.

Ohne zweites Gerät reicht die Aufgabe am Handy.

## Gegen das Austricksen

- Wegdrücken hilft nicht: Bis die Aufgabe gelöst ist, klingelt es alle zwei Minuten neu (höchstens eine Stunde lang), auch wenn die App beendet ist.
- Eine Stunde vor der Weckzeit lässt sich nichts mehr verstellen, auch nicht über ein anderes Gerät.
- Der Code der Weckstation gilt nur für diesen einen Morgen. Ein altes Foto nützt nichts.
- Aufgaben, Melodie und Himmel wechseln.

Ganz verhindern lässt es sich nicht: App löschen oder Gerät ausschalten kann keine App verbieten.

## Einrichten

1. App auf beiden Geräten öffnen, beide im selben WLAN.
2. Auf dem Mac, iPad oder PC „Gerät koppeln“ und „Code zeigen“, mit dem Handy scannen.
3. Weckzeit einstellen, egal auf welchem Gerät. Sie gilt überall.
4. „Probealarm“ drücken und den Bildschirm sperren.

| Gerät | Voraussetzung | Klingelt bei geschlossener App |
|---|---|---|
| iPhone, iPad | iOS oder iPadOS 26 | ja, über Apples AlarmKit, auch bei Stumm und Fokus |
| Android | ab Android 8 | ja |
| Mac, Windows, Linux | am Netzteil, Laptop aufgeklappt, angemeldet | Fenster darf zu sein, die App muss laufen (Autostart in der App einschaltbar) |

Die Geräte sprechen direkt im WLAN miteinander (Port 8747), signiert mit dem Kopplungscode. Es gibt keinen Server im Internet und kein Konto.

## Installieren

Fertige Dateien hängen an jedem Lauf von [„Wecker-App (alle Plattformen)“](https://github.com/kaihrschmid-pixel/wecker/actions/workflows/app.yml) unter „Artifacts“.

- **Mac:** `wecker-mac` entpacken und in „Programme“ ziehen. Die App ist nicht von Apple beglaubigt, daher beim ersten Start unter *Systemeinstellungen › Datenschutz & Sicherheit* „Trotzdem öffnen“ wählen.
- **Android:** `wecker.apk` auf dem Handy öffnen.
- **Windows, Linux:** entpacken und `wecker` starten. Linux braucht GStreamer für den Ton.
- **iPhone, iPad:** geht nur über einen Mac mit Xcode 26 oder neuer. iPhone anschließen, dann:

  ```sh
  cd app
  open ios/Runner.xcworkspace   # unter „Signing & Capabilities“ das eigene Team wählen
  flutter run --release
  ```

  Mit einer kostenlosen Apple-ID läuft die App danach 7 Tage und muss dann neu aufgespielt werden. Mit dem Apple-Entwicklerprogramm (99 $ im Jahr) entfällt das.

## Entwickeln

[Flutter](https://docs.flutter.dev/get-started/install) 3.50. `flutter test` prüft Wecklogik, Aufgaben und Abgleich. `flutter run -- --leise` startet am Rechner ohne Ton.

- `lib/modell.dart`: Weckplan und Zeitlogik
- `lib/abgleich.dart`: Abgleich im WLAN
- `lib/geraet.dart` mit `ios/Runner/AppDelegate.swift` und `android/…/Klingeldienst.kt`: Anbindung ans Betriebssystem
- `tool/klaenge.py`: erzeugt die Wecktöne (gemeinfreie Melodien)
- `tool/*_wecktest.*`: spielen den Alarm in der CI im iPhone-Simulator und Android-Emulator nach
