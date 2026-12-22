/// Weckplan, Geräteeinstellungen und die reine Zeitlogik (ohne Oberfläche und Plattform, damit testbar).
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// So lange klingelt ein Alarm höchstens.
const klingeldauer = Duration(hours: 1);

/// Abstand der Nachweck-Alarme: Wer den Systemalarm wegdrückt, ohne die Aufgabe zu lösen, wird wieder geweckt.
const nachweckAbstand = Duration(minutes: 2);

/// Ruhe auf dem Handy, während man nach der Aufgabe zur Weckstation läuft.
const gehzeit = Duration(minutes: 3);

/// Ab dieser Zeit vor dem Wecken lässt sich nichts mehr verstellen.
const sperrzeit = Duration(hours: 1);

/// Vertippt? Direkt nach einer Änderung darf man trotz Sperrzeit noch korrigieren.
const korrekturzeit = Duration(minutes: 10);

const aufgabenArten = {'zufall': 'Überraschung', 'spruch': 'Spruch abtippen', 'rechnen': 'Kopfrechnen', 'muster': 'Muster merken', 'zahlen': 'Zahlen suchen'};
const klaenge = {
  'zufall': 'Überraschung',
  'morgenstimmung': 'Morgenstimmung',
  'ode_an_die_freude': 'Ode an die Freude',
  'fruehling': 'Der Frühling',
  'cancan': 'Cancan',
  'wilhelm_tell': 'Wilhelm Tell',
};

/// Der gemeinsame Weckplan. Gilt auf allen gekoppelten Geräten; die neueste Änderung gewinnt.
class Plan {
  final bool an, scan;
  final int stunde, minute, stufe;
  final Set<int> tage; // 1 = Montag … 7 = Sonntag
  final String aufgabe, klang, name;
  final int stand; // Zeitpunkt der letzten Änderung (ms)

  const Plan({
    this.an = false,
    this.stunde = 6,
    this.minute = 30,
    this.tage = const {1, 2, 3, 4, 5},
    this.aufgabe = 'zufall',
    this.stufe = 2,
    this.klang = 'zufall',
    this.scan = true,
    this.name = '',
    this.stand = 0,
  });

  Plan mit({bool? an, int? stunde, int? minute, Set<int>? tage, String? aufgabe, int? stufe, String? klang, bool? scan, String? name, int? stand}) => Plan(
    an: an ?? this.an,
    stunde: stunde ?? this.stunde,
    minute: minute ?? this.minute,
    tage: tage ?? this.tage,
    aufgabe: aufgabe ?? this.aufgabe,
    stufe: stufe ?? this.stufe,
    klang: klang ?? this.klang,
    scan: scan ?? this.scan,
    name: name ?? this.name,
    stand: stand ?? this.stand,
  );

  Map<String, dynamic> toJson() => {
    'an': an, 'stunde': stunde, 'minute': minute, 'tage': tage.toList()..sort(), //
    'aufgabe': aufgabe, 'stufe': stufe, 'klang': klang, 'scan': scan, 'name': name, 'stand': stand,
  };

  factory Plan.fromJson(Map<String, dynamic> j) {
    const d = Plan();
    return Plan(
      an: j['an'] == true,
      stunde: _zahl(j['stunde'], d.stunde).clamp(0, 23),
      minute: _zahl(j['minute'], d.minute).clamp(0, 59),
      tage: {
        for (final t in (j['tage'] as List? ?? d.tage.toList()))
          if (t is int && t >= 1 && t <= 7) t,
      },
      aufgabe: aufgabenArten.containsKey(j['aufgabe']) ? j['aufgabe'] as String : d.aufgabe,
      stufe: _zahl(j['stufe'], d.stufe).clamp(1, 3),
      klang: klaenge.containsKey(j['klang']) ? j['klang'] as String : d.klang,
      scan: j['scan'] != false,
      name: '${j['name'] ?? ''}',
      stand: _zahl(j['stand'], 0),
    );
  }

  DateTime _am(DateTime tag) => DateTime(tag.year, tag.month, tag.day, stunde, minute);

  bool _gilt(DateTime t) => an && tage.contains(t.weekday) && t.millisecondsSinceEpoch > stand;

  /// Die nächsten [anzahl] Weckzeiten strikt nach [nach].
  List<DateTime> naechste(DateTime nach, int anzahl) {
    final r = <DateTime>[];
    if (!an || tage.isEmpty) return r;
    for (var d = 0; r.length < anzahl && d < 7 * (anzahl + 1); d++) {
      final t = _am(DateTime(nach.year, nach.month, nach.day + d));
      if (t.isAfter(nach) && _gilt(t)) r.add(t);
    }
    return r;
  }

  /// Die Weckzeit, die [jetzt] gerade läuft (höchstens [fenster] her), auch über Mitternacht hinweg.
  DateTime? laufende(DateTime jetzt, Duration fenster) {
    for (final d in [0, 1]) {
      final t = _am(DateTime(jetzt.year, jetzt.month, jetzt.day - d));
      if (_gilt(t) && !t.isAfter(jetzt) && jetzt.difference(t) < fenster) return t;
    }
    return null;
  }

  /// Eine Stunde vor dem Wecken und währenddessen bleibt der Plan, wie er ist. [geloest]: letzte erledigte Weckzeit.
  bool gesperrt(DateTime jetzt, String geloest, Duration fenster) {
    final l = laufende(jetzt, fenster);
    if (l != null && !istGeloest(l, geloest)) return true;
    final n = naechste(jetzt, 1).firstOrNull;
    if (n == null || n.difference(jetzt) > sperrzeit) return false;
    return jetzt.millisecondsSinceEpoch - stand > korrekturzeit.inMilliseconds;
  }
}

int _zahl(Object? v, int sonst) => v is num ? v.toInt() : sonst;

/// Schlüssel einer Weckzeit, alphabetisch sortierbar.
String schluessel(DateTime t) {
  String z(int n, [int l = 2]) => '$n'.padLeft(l, '0');
  return '${z(t.year, 4)}-${z(t.month)}-${z(t.day)}T${z(t.hour)}:${z(t.minute)}';
}

bool istGeloest(DateTime t, String geloest) => schluessel(t).compareTo(geloest) <= 0;

enum Rolle { bett, station }

/// Ein anderes Gerät derselben Gruppe.
class Partner {
  final String id, name, ip;
  final Rolle rolle;
  final int gesehen; // ms
  const Partner(this.id, this.name, this.rolle, this.ip, this.gesehen);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'rolle': rolle.name, 'ip': ip, 'gesehen': gesehen};
  factory Partner.fromJson(Map<String, dynamic> j) =>
      Partner('${j['id']}', '${j['name']}', j['rolle'] == 'station' ? Rolle.station : Rolle.bett, '${j['ip']}', _zahl(j['gesehen'], 0));
}

enum Phase {
  ruhe,

  /// Weckstation: das Handy klingelt schon, hier ist es noch still.
  still,

  /// Klingelt, die Aufgabe steht an.
  aufgabe,

  /// Aufgabe gelöst, Ruhe auf dem Weg zur Weckstation.
  gehen,

  /// Klingelt wieder, bis der Code der Weckstation gescannt ist.
  scannen,
}

class Lage {
  final Phase phase;
  final DateTime? weckzeit; // gemeinsame Weckzeit
  final DateTime? bis; // Ende der stillen Phase
  const Lage(this.phase, [this.weckzeit, this.bis]);
  bool get klingelt => phase == Phase.aufgabe || phase == Phase.scannen;
  bool get aktiv => phase != Phase.ruhe;
}

/// Alles, was ein Gerät über sich und die Gruppe weiß.
class Zustand {
  Plan plan;
  String id, geraet;
  Rolle rolle;
  int versatz; // Minuten nach der Weckzeit, erst dann klingelt dieses Gerät
  String code; // gemeinsamer Schlüssel der Gruppe, leer = nicht gekoppelt
  String geloest; // letzte erledigte Weckzeit
  String bettErledigt; // Aufgabe auf diesem Gerät gelöst, Scan steht noch aus
  int gehenSeit; // ms
  int probe; // ms, 0 = kein Probealarm
  Map<String, Partner> partner;

  Zustand({
    this.plan = const Plan(),
    required this.id,
    this.geraet = 'Gerät',
    this.rolle = Rolle.bett,
    this.versatz = 0,
    this.code = '',
    this.geloest = '',
    this.bettErledigt = '',
    this.gehenSeit = 0,
    this.probe = 0,
    Map<String, Partner>? partner,
  }) : partner = partner ?? {};

  Map<String, dynamic> toJson() => {
    'plan': plan.toJson(), 'id': id, 'geraet': geraet, 'rolle': rolle.name, 'versatz': versatz, 'code': code, //
    'geloest': geloest, 'bettErledigt': bettErledigt, 'gehenSeit': gehenSeit, 'probe': probe,
    'partner': [for (final p in partner.values) p.toJson()],
  };

  factory Zustand.fromJson(Map<String, dynamic> j) => Zustand(
    plan: Plan.fromJson((j['plan'] as Map? ?? {}).cast()),
    id: '${j['id']}',
    geraet: '${j['geraet'] ?? 'Gerät'}',
    rolle: j['rolle'] == 'station' ? Rolle.station : Rolle.bett,
    versatz: _zahl(j['versatz'], 0).clamp(0, 30),
    code: '${j['code'] ?? ''}',
    geloest: '${j['geloest'] ?? ''}',
    bettErledigt: '${j['bettErledigt'] ?? ''}',
    gehenSeit: _zahl(j['gehenSeit'], 0),
    probe: _zahl(j['probe'], 0),
    partner: {for (final p in (j['partner'] as List? ?? [])) '${(p as Map)['id']}': Partner.fromJson(p.cast())},
  );

  Duration get _versatz => Duration(minutes: rolle == Rolle.station ? versatz : 0);
  Duration get fenster => klingeldauer + _versatz;
  bool get hatStation => partner.values.any((p) => p.rolle == Rolle.station);

  /// Muss man nach der Aufgabe noch zur Station laufen?
  bool get mussScannen => plan.scan && rolle == Rolle.bett && hatStation;

  bool gesperrt(DateTime jetzt) => plan.gesperrt(jetzt, geloest, fenster);

  Lage lage(DateTime jetzt) {
    if (probe != 0) {
      final p = DateTime.fromMillisecondsSinceEpoch(probe);
      if (!jetzt.isBefore(p) && jetzt.difference(p) < klingeldauer) return Lage(Phase.aufgabe, p);
    }
    final t = plan.laufende(jetzt, fenster);
    if (t == null || istGeloest(t, geloest)) return const Lage(Phase.ruhe);
    final ab = t.add(_versatz);
    if (jetzt.isBefore(ab)) return Lage(Phase.still, t, ab);
    if (rolle == Rolle.bett && bettErledigt == schluessel(t) && mussScannen) {
      final bis = DateTime.fromMillisecondsSinceEpoch(gehenSeit).add(gehzeit);
      return jetzt.isBefore(bis) ? Lage(Phase.gehen, t, bis) : Lage(Phase.scannen, t);
    }
    return Lage(Phase.aufgabe, t);
  }

  /// Zeiten, zu denen das Betriebssystem wecken soll, auch wenn die App beendet ist. Früheste zuerst.
  List<DateTime> systemalarme(DateTime jetzt) {
    final r = <DateTime>{};
    void reihe(DateTime ab, int anzahl, DateTime nach) {
      for (var i = 0; i < anzahl; i++) {
        final t = ab.add(nachweckAbstand * i);
        if (t.isAfter(nach)) r.add(t);
      }
    }

    final l = lage(jetzt);
    final voll = klingeldauer.inMinutes ~/ nachweckAbstand.inMinutes;
    // Läuft gerade ein Alarm, übernimmt die geöffnete App. Verlässt man sie, weckt das System kurz darauf wieder.
    final kurz = jetzt.add(const Duration(seconds: 45));
    switch (l.phase) {
      case Phase.aufgabe || Phase.scannen:
        reihe(probe != 0 ? l.weckzeit! : l.weckzeit!.add(_versatz), voll, kurz);
      case Phase.gehen || Phase.still:
        reihe(l.bis!, l.weckzeit!.add(fenster).difference(l.bis!).inMinutes ~/ nachweckAbstand.inMinutes, jetzt);
      case Phase.ruhe:
        break;
    }
    if (probe > jetzt.millisecondsSinceEpoch) reihe(DateTime.fromMillisecondsSinceEpoch(probe), 5, jetzt);
    final kommende = plan.naechste(jetzt, 7);
    for (final (i, t) in kommende.indexed) {
      if (istGeloest(t, geloest)) continue;
      // Für die nächsten zwei Morgen samt Nachwecken, danach nur die Weckzeit selbst als Sicherheitsnetz
      reihe(t.add(_versatz), i < 2 ? 11 : 1, jetzt);
    }
    return r.toList()..sort();
  }

  /// Plan und Fortschritt eines anderen Geräts übernehmen. Liefert true, wenn sich etwas geändert hat.
  bool uebernehmen(Plan fremd, String fremdGeloest, DateTime jetzt) {
    var neu = false;
    if (fremdGeloest.compareTo(geloest) > 0 && _plausibel(fremdGeloest, jetzt)) {
      geloest = fremdGeloest;
      neu = true;
    }
    if (fremd.stand > plan.stand && !gesperrt(jetzt)) {
      plan = fremd;
      neu = true;
    }
    return neu;
  }

  /// Ein Gerät mit falscher Uhr darf nicht kommende Alarme für erledigt erklären.
  static bool _plausibel(String s, DateTime jetzt) => s.compareTo(schluessel(jetzt.add(const Duration(minutes: 5)))) <= 0;

  void erledigt(DateTime weckzeit) {
    final s = schluessel(weckzeit);
    if (s.compareTo(geloest) > 0) geloest = s;
  }
}

/// Für alle Geräte gleiche Tages-Zufallswahl, damit überall dieselbe Melodie läuft.
String klangFuer(Plan p, DateTime t) {
  if (p.klang != 'zufall') return p.klang;
  final alle = klaenge.keys.skip(1).toList();
  return alle[Random(DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/ 86400000).nextInt(alle.length)];
}

// Kopplung und Stationscode

const _zeichen = '23456789ABCDEFGHJKMNPQRSTVWXYZ'; // ohne leicht verwechselbare

String neuerCode() {
  final z = Random.secure();
  return List.generate(12, (_) => _zeichen[z.nextInt(_zeichen.length)]).join();
}

String neueId() {
  final z = Random.secure();
  return List.generate(8, (_) => z.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

String codeLesbar(String c) => [for (var i = 0; i < c.length; i += 4) c.substring(i, min(i + 4, c.length))].join('-');

/// Eingabe des Kopplungscodes aufräumen. Null, wenn sie keiner sein kann.
String? codeAus(String s) {
  final c = s.toUpperCase().replaceAll(RegExp(r'[\s\-–]'), '');
  return c.length == 12 && c.split('').every(_zeichen.contains) ? c : null;
}

String unterschrift(String code, String text) => Hmac(sha256, utf8.encode(code)).convert(utf8.encode(text)).toString();

/// Vergleich ohne Zeitunterschied.
bool gleich(String a, String b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return d == 0;
}

/// QR-Code der Weckstation: gilt nur für diese eine Weckzeit und lässt sich ohne Netz prüfen.
String stationsCode(String code, String stationId, DateTime weckzeit) {
  final k = schluessel(weckzeit);
  return 'wecker:aus:$stationId:$k:${unterschrift(code, 'aus|$stationId|$k').substring(0, 32)}';
}

bool stationsCodeOk(String text, String code, DateTime weckzeit) {
  final m = RegExp(r'^wecker:aus:([0-9a-f]{16}):').firstMatch(text);
  return m != null && code.isNotEmpty && gleich(text, stationsCode(code, m[1]!, weckzeit));
}

String koppelCode(String code, String? ip) => 'wecker:koppeln:$code:${ip ?? ''}';

(String, String?)? koppelnAus(String text) {
  final m = RegExp(r'^wecker:koppeln:([^:]+):([0-9.]*)$').firstMatch(text.trim());
  final c = codeAus(m?[1] ?? text);
  return c == null ? null : (c, (m?[2] ?? '').isEmpty ? null : m![2]);
}
