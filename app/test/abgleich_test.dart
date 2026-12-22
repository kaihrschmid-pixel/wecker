import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wecker/abgleich.dart';
import 'package:wecker/modell.dart';

void main() {
  final t = DateTime(2026, 12, 22, 5, 30);
  final code = neuerCode();

  Future<Abgleich> geraet(Zustand z, String ip, {int port = 0}) async {
    final a = Abgleich(zustand: () => z, geaendert: (_) {}, jetzt: () => t.add(const Duration(minutes: 1)), port: port, adresse: InternetAddress(ip));
    expect(await a.starten(), isTrue);
    addTearDown(a.stoppen);
    return a;
  }

  test('Handy löst, Mac verstummt; Plan wandert mit', () async {
    const plan = Plan(an: true, stunde: 5, minute: 30, stand: 5);
    final handy = Zustand(id: 'a', code: code, plan: plan, geraet: 'iPhone', geloest: schluessel(t));
    final mac = Zustand(id: 'b', code: code, rolle: Rolle.station, versatz: 5, geraet: 'Mac');
    final m = await geraet(mac, '127.0.0.1');
    final h = Abgleich(zustand: () => handy, geaendert: (_) {});
    expect(await h.mit('127.0.0.1', anPort: m.lauschtAuf), isTrue);
    expect(mac.plan.toJson(), plan.toJson());
    expect(istGeloest(t, mac.geloest), isTrue);
    expect(mac.partner['a']!.name, 'iPhone');
    expect(handy.partner['b']!.rolle, Rolle.station);
    expect(handy.mussScannen, isTrue);
  });

  test('fremde Gruppe wird abgewiesen', () async {
    final mac = Zustand(id: 'b', code: code);
    final m = await geraet(mac, '127.0.0.1');
    final fremd = Zustand(id: 'c', code: neuerCode(), geloest: schluessel(t));
    expect(await Abgleich(zustand: () => fremd, geaendert: (_) {}).mit('127.0.0.1', anPort: m.lauschtAuf), isFalse);
    expect(mac.geloest, '');
    expect(mac.partner, isEmpty);
  });

  test('Suche findet Geräte im Netz', () async {
    // Ganz 127.0.0.0/8 zeigt unter Linux auf diesen Rechner: zwei „Geräte“ mit eigener Adresse
    final mac = Zustand(id: 'b', code: code), ipad = Zustand(id: 'c', code: code, rolle: Rolle.station), handy = Zustand(id: 'a', code: code);
    final m = await geraet(mac, '127.0.7.20');
    await geraet(ipad, '127.0.7.200', port: m.lauschtAuf);
    final h = Abgleich(zustand: () => handy, geaendert: (_) {}, port: m.lauschtAuf);
    expect(await h.suchen(eigene: ['127.0.7.5']), 2);
    expect(handy.partner.keys, containsAll(['b', 'c']));
  }, skip: !Platform.isLinux);
}
