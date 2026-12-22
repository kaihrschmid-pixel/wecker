import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:wecker/aufgaben.dart';
import 'package:wecker/modell.dart';

void main() {
  // Dienstag, 22.12.2026, 5:30
  final t = DateTime(2026, 12, 22, 5, 30);
  Duration m(num x) => Duration(seconds: (x * 60).round());
  Plan plan({int stand = 1, bool scan = true}) => Plan(an: true, stunde: 5, minute: 30, tage: const {1, 2, 3, 4, 5}, stand: stand, scan: scan);
  Zustand handy({bool station = true}) => Zustand(id: 'a' * 16, plan: plan(), code: 'C' * 12, partner: station ? {'b': const Partner('b', 'Mac', Rolle.station, '', 0)} : {});
  Zustand mac() => Zustand(id: 'b' * 16, plan: plan(), code: 'C' * 12, rolle: Rolle.station, versatz: 5);

  test('nächste Weckzeiten überspringen das Wochenende', () {
    final n = plan().naechste(DateTime(2026, 12, 25, 6), 2);
    expect(n, [DateTime(2026, 12, 28, 5, 30), DateTime(2026, 12, 29, 5, 30)]);
    expect(plan().mit(tage: {}).naechste(t, 3), isEmpty);
    expect(plan().mit(an: false).naechste(t, 3), isEmpty);
    expect(plan().mit(tage: {1}).naechste(t, 7).length, 7);
  });

  test('Handy: Aufgabe, gehen, scannen, Ruhe', () {
    final h = handy();
    expect(h.lage(t.subtract(m(1))).phase, Phase.ruhe);
    expect(h.lage(t).phase, Phase.aufgabe);
    h.bettErledigt = schluessel(t);
    h.gehenSeit = t.add(m(2)).millisecondsSinceEpoch;
    expect(h.lage(t.add(m(3))).phase, Phase.gehen);
    expect(h.lage(t.add(m(5.1))).phase, Phase.scannen);
    h.erledigt(t);
    expect(h.lage(t.add(m(6))).phase, Phase.ruhe);
    expect(h.lage(t.add(const Duration(days: 1))).phase, Phase.aufgabe);
  });

  test('Station: erst still, dann laut, nach einer Stunde Schluss', () {
    final s = mac();
    expect(s.lage(t.add(m(1))).phase, Phase.still);
    expect(s.lage(t.add(m(5))).phase, Phase.aufgabe);
    expect(s.lage(t.add(m(64))).phase, Phase.aufgabe);
    expect(s.lage(t.add(m(65))).phase, Phase.ruhe);
  });

  test('Alarm kurz vor Mitternacht läuft über den Tageswechsel', () {
    final z = handy()..plan = plan().mit(stunde: 23, minute: 50);
    expect(z.lage(DateTime(2026, 12, 23, 0, 10)).phase, Phase.aufgabe);
  });

  test('Sperrzeit: kein Verstellen kurz vorher und währenddessen', () {
    final z = handy();
    expect(z.gesperrt(t.subtract(m(61))), isFalse);
    expect(z.gesperrt(t.subtract(m(59))), isTrue);
    expect(z.gesperrt(t.add(m(3))), isTrue);
    // auch nicht über ein anderes Gerät
    expect(z.uebernehmen(plan(stand: t.millisecondsSinceEpoch).mit(an: false), '', t.add(m(3))), isFalse);
    expect(z.plan.an, isTrue);
    z.erledigt(t);
    expect(z.gesperrt(t.add(m(4))), isFalse);
    // gerade erst gestellt: noch korrigierbar
    z.plan = plan(stand: t.subtract(m(25)).millisecondsSinceEpoch);
    z.geloest = '';
    expect(z.gesperrt(t.subtract(m(20))), isFalse);
    expect(z.gesperrt(t.subtract(m(14))), isTrue);
  });

  test('eine Weckzeit vor der letzten Änderung klingelt nicht nachträglich', () {
    final z = handy()..plan = plan(stand: t.add(m(1)).millisecondsSinceEpoch);
    expect(z.lage(t.add(m(2))).phase, Phase.ruhe);
  });

  test('Systemalarme: Nachwecken bis zur Lösung', () {
    final z = handy();
    final vorher = z.systemalarme(t.subtract(m(60)));
    expect(vorher.first, t);
    expect(vorher.where((x) => x.day == 22).length, 11);
    expect(vorher.length, 11 * 2 + 5);
    final waehrend = z.systemalarme(t.add(m(0.5)));
    expect(waehrend.first, t.add(m(2)));
    expect(z.systemalarme(t.add(m(1.5))).first, t.add(m(4)), reason: 'gleich fälliger Alarm rückt weiter, solange die App offen ist');
    z.erledigt(t);
    expect(z.systemalarme(t.add(m(1))).first, t.add(const Duration(days: 1)));
  });

  test('Systemalarme beim Gehen setzen erst nach der Gehzeit ein', () {
    final z = handy()
      ..bettErledigt = schluessel(t)
      ..gehenSeit = t.add(m(1)).millisecondsSinceEpoch;
    expect(z.systemalarme(t.add(m(1))).first, t.add(m(4)));
  });

  test('Abgleich: erledigt wandert mit, aber nicht in die Zukunft', () {
    final s = mac();
    expect(s.uebernehmen(plan(), schluessel(t), t.add(m(1))), isTrue);
    expect(s.lage(t.add(m(6))).phase, Phase.ruhe);
    expect(s.uebernehmen(plan(), '2099-01-01T00:00', t.add(m(1))), isFalse);
  });

  test('Probealarm', () {
    final z = Zustand(id: 'x')..probe = t.millisecondsSinceEpoch;
    expect(z.lage(t.subtract(m(1))).phase, Phase.ruhe);
    expect(z.lage(t.add(m(1))).phase, Phase.aufgabe);
    expect(z.systemalarme(t.subtract(m(1))).length, 5);
  });

  test('Stationscode gilt nur für diese Weckzeit und Gruppe', () {
    final c = neuerCode();
    final q = stationsCode(c, 'b' * 16, t);
    expect(stationsCodeOk(q, c, t), isTrue);
    expect(stationsCodeOk(q, c, t.add(const Duration(days: 1))), isFalse);
    expect(stationsCodeOk(q, neuerCode(), t), isFalse);
    expect(stationsCodeOk('irgendwas', c, t), isFalse);
  });

  test('Kopplungscode', () {
    final c = neuerCode();
    expect(koppelnAus(koppelCode(c, '192.168.0.5')), (c, '192.168.0.5'));
    expect(koppelnAus(codeLesbar(c).toLowerCase()), (c, null));
    expect(koppelnAus('https://example.org'), isNull);
  });

  test('Zustand übersteht Speichern und Laden', () {
    final h = handy()..plan = plan().mit(klang: 'cancan', name: 'Kai', scan: false);
    expect(Zustand.fromJson(h.toJson()).toJson(), h.toJson());
    expect(Plan.fromJson({'aufgabe': 'quatsch', 'stunde': 99}).aufgabe, 'zufall');
  });

  test('Aufgaben sind lösbar', () {
    final z = Random(1);
    for (var stufe = 1; stufe <= 3; stufe++) {
      for (var i = 0; i < 500; i++) {
        final r = neueAufgabe('rechnen', stufe, [], z) as RechenAufgabe;
        expect(r.ergebnis, greaterThan(0), reason: r.text);
        final n = (neueAufgabe('zahlen', stufe, [], z) as ZahlenAufgabe).zahlen;
        expect(n.toSet().length, n.length);
        final f = (neueAufgabe('muster', stufe, [], z) as MusterAufgabe).folge;
        expect(f.length, 3 + stufe);
      }
    }
  });

  test('Spruch: Autokorrektur zählt nicht als Fehler', () {
    expect(spruchOk('Er sagt "ja" - los...', ' Er  sagt „ja“ – los… '), isTrue);
    expect(spruchOk('gehört', 'geho\u0308rt'), isTrue);
    expect(spruchOk('Hallo Du', 'hallo Du'), isFalse);
    expect(spruchFehler('Hallo Du', 'Hallo di'), contains('ersten 6'));
  });
}
