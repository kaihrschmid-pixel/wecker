/// Die Denkaufgaben. Erzeugung und Prüfung ohne Oberfläche.
library;

import 'dart:math';

sealed class Aufgabe {
  String get auftrag;
}

class SpruchAufgabe extends Aufgabe {
  final String spruch;
  SpruchAufgabe(this.spruch);
  @override
  String get auftrag => 'Tippe diesen Satz genau ab:';
}

class RechenAufgabe extends Aufgabe {
  final String text;
  final int ergebnis;
  RechenAufgabe(this.text, this.ergebnis);
  @override
  String get auftrag => 'Rechne im Kopf:';
}

class MusterAufgabe extends Aufgabe {
  final List<int> folge; // Felder 0–8
  MusterAufgabe(this.folge);
  @override
  String get auftrag => 'Merke dir die Reihenfolge und tippe sie nach:';
}

class ZahlenAufgabe extends Aufgabe {
  final List<int> zahlen; // gemischt
  ZahlenAufgabe(this.zahlen);
  @override
  String get auftrag => 'Tippe die Zahlen der Reihe nach an, von klein nach groß:';
}

const ersatzSpruch = 'Ich stehe jetzt auf, weil mein Tag mir gehört.';

/// Wie viele Aufgaben nacheinander zu lösen sind.
int anzahlAufgaben(String art, int stufe) => art == 'spruch' ? (stufe == 3 ? 2 : 1) : stufe + 1;

String waehleArt(String art, Random z) => art != 'zufall' ? art : const ['spruch', 'rechnen', 'muster', 'zahlen'][z.nextInt(4)];

Aufgabe neueAufgabe(String art, int stufe, List<String> sprueche, Random z) {
  switch (art) {
    case 'rechnen':
      return _rechnen(stufe, z);
    case 'muster':
      final f = <int>[];
      while (f.length < 3 + stufe) {
        final n = z.nextInt(9);
        if (f.isEmpty || f.last != n) f.add(n); // nie zweimal dasselbe Feld hintereinander
      }
      return MusterAufgabe(f);
    case 'zahlen':
      final alle = List.generate(stufe == 1 ? 30 : 99, (i) => i + 1)..shuffle(z);
      return ZahlenAufgabe(alle.take(const [6, 9, 12][stufe - 1]).toList());
    default:
      return SpruchAufgabe(sprueche.isEmpty ? ersatzSpruch : sprueche[z.nextInt(sprueche.length)]);
  }
}

RechenAufgabe _rechnen(int stufe, Random z) {
  int zw(int a, int b) => a + z.nextInt(b - a + 1);
  if (stufe == 1) {
    final a = zw(12, 49), b = zw(6, 39);
    return z.nextBool() || a <= b ? RechenAufgabe('$a + $b', a + b) : RechenAufgabe('$a − $b', a - b);
  }
  if (stufe == 2) {
    final a = zw(3, 9), b = zw(4, 9), c = zw(11, 39);
    return z.nextBool() || a * b <= c ? RechenAufgabe('$a × $b + $c', a * b + c) : RechenAufgabe('$a × $b − $c', a * b - c);
  }
  final a = zw(12, 19), b = zw(6, 9), c = zw(13, 69);
  return z.nextBool() ? RechenAufgabe('$a × $b + $c', a * b + c) : RechenAufgabe('$a × $b − $c', a * b - c);
}

/// Tippfehler zählen, Autokorrektur nicht: typografische Zeichen und Leerraum vereinheitlichen.
String normal(String s) {
  s = s.replaceAll(RegExp('[’‘‚`´]'), "'").replaceAll(RegExp('[„“”«»]'), '"').replaceAll(RegExp('[–—]'), '-').replaceAll('…', '...');
  // Zerlegte Umlaute (a + Trema) zusammensetzen
  const u = {'a\u0308': 'ä', 'o\u0308': 'ö', 'u\u0308': 'ü', 'A\u0308': 'Ä', 'O\u0308': 'Ö', 'U\u0308': 'Ü'};
  u.forEach((k, v) => s = s.replaceAll(k, v));
  return s.trim().split(RegExp(r'\s+')).join(' ');
}

bool spruchOk(String soll, String ist) => soll.isNotEmpty && normal(soll) == normal(ist);

String spruchFehler(String soll, String ist) {
  final a = normal(soll), b = normal(ist);
  var n = 0;
  while (n < a.length && n < b.length && a[n] == b[n]) {
    n++;
  }
  return n == 0 ? 'Noch nicht ganz. Schon der Anfang weicht ab.' : 'Noch nicht ganz. Die ersten $n Zeichen stimmen.';
}

/// Kleine Überraschung nach dem Aufwachen.
const ueberraschungen = [
  'Mini-Mission: Trink jetzt ein großes Glas Wasser.',
  'Mini-Mission: Zehn Kniebeugen, bevor der Kaffee fertig ist.',
  'Mini-Mission: Fenster auf und fünfmal tief durchatmen.',
  'Mini-Mission: Putz dir die Zähne mit der anderen Hand.',
  'Mini-Mission: Steh 30 Sekunden auf einem Bein, dann auf dem anderen.',
  'Mini-Mission: Tanz bis zum Ende deines Lieblingslieds.',
  'Mini-Mission: Schreib drei Dinge auf, auf die du dich heute freust.',
  'Mini-Mission: Schick jemandem eine nette Nachricht.',
  'Mini-Mission: Wasch dir das Gesicht mit kaltem Wasser.',
  'Mini-Mission: Zähl von 100 in Siebenerschritten rückwärts.',
  'Mini-Mission: Buchstabiere deinen Namen laut rückwärts.',
  'Mini-Mission: Mach dein Bett in unter einer Minute.',
  'Denkfrage: Welche Sache würde den heutigen Tag zu einem guten machen?',
  'Denkfrage: Nenne fünf Tiere, die mit K anfangen.',
  'Denkfrage: Was hast du gestern gelernt?',
  'Denkfrage: Welche Hauptstadt fällt dir zu jedem Buchstaben von „MORGEN“ ein?',
  'Schon gewusst? Honig hält sich gut verschlossen über Jahre.',
  'Schon gewusst? Kraken haben drei Herzen.',
  'Schon gewusst? Ein Tag auf der Venus dauert länger als ein Venusjahr.',
  'Schon gewusst? Botanisch gesehen sind Bananen Beeren, Erdbeeren aber nicht.',
  'Schon gewusst? Licht braucht von der Sonne zu dir gut acht Minuten.',
  'Schon gewusst? Wombats machen würfelförmigen Kot.',
  'Schon gewusst? Griegs „Morgenstimmung“ spielt im Theaterstück in der Wüste.',
  'Schon gewusst? Der Eiffelturm wird im Sommer einige Zentimeter höher.',
];
