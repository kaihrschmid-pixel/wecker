/// Abgleich der gekoppelten Geräte im WLAN. Jedes Gerät ist gleichberechtigt: kleiner HTTP-Server plus Anfragen an die anderen.
/// Es gibt keinen Server im Internet. Nachrichten sind mit dem Gruppencode unterschrieben.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'modell.dart';

const weckerPort = 8747;

class Abgleich {
  final Zustand Function() zustand;
  final DateTime Function() jetzt;

  /// Wird aufgerufen, wenn sich durch ein anderes Gerät etwas geändert hat.
  final void Function(bool wichtig) geaendert;
  final int port;

  /// Eigene Adresse, auf der gelauscht wird (nur für Tests eingeschränkt).
  final Object adresse;

  Abgleich({required this.zustand, required this.geaendert, this.jetzt = DateTime.now, this.port = weckerPort, Object? adresse}) : adresse = adresse ?? InternetAddress.anyIPv4;

  HttpServer? _server;
  final _client = HttpClient()..connectionTimeout = const Duration(milliseconds: 900);
  bool _sucht = false;

  int get lauschtAuf => _server?.port ?? 0;

  Future<bool> starten() async {
    if (_server != null) return true;
    try {
      final s = await HttpServer.bind(adresse, port);
      _server = s;
      s.listen(_anfrage, onError: (_) {}, onDone: () => _server = null);
      return true;
    } on SocketException {
      return false;
    }
  }

  Future<void> stoppen() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  String _nachricht() {
    final z = zustand();
    return jsonEncode({
      'von': {'id': z.id, 'name': z.geraet, 'rolle': z.rolle.name},
      'plan': z.plan.toJson(),
      'geloest': z.geloest,
    });
  }

  Future<void> _anfrage(HttpRequest r) async {
    final a = r.response;
    try {
      if (r.method == 'GET' && r.uri.path == '/wer') {
        a.write('wecker ${zustand().id}');
      } else if (r.method == 'POST' && r.uri.path == '/abgleich' && r.contentLength < 20000) {
        final text = await utf8.decodeStream(r.take(200)).timeout(const Duration(seconds: 5));
        final code = zustand().code;
        if (text.length < 20000 && _annehmen(text, r.headers.value('x-wecker') ?? '', r.connectionInfo?.remoteAddress.address)) {
          final antwort = _nachricht();
          a.headers
            ..contentType = ContentType.json
            ..set('x-wecker', unterschrift(code, antwort));
          a.write(antwort);
        } else {
          a.statusCode = HttpStatus.forbidden;
        }
      } else {
        a.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      a.statusCode = HttpStatus.badRequest;
    }
    try {
      await a.close();
    } catch (_) {}
  }

  /// Prüft Unterschrift und übernimmt den Inhalt. False bei fremder Gruppe.
  bool _annehmen(String text, String sig, String? ip) {
    final z = zustand();
    if (z.code.isEmpty || !gleich(sig, unterschrift(z.code, text))) return false;
    final j = jsonDecode(text) as Map<String, dynamic>;
    final von = (j['von'] as Map).cast<String, dynamic>();
    final id = '${von['id']}';
    if (id == z.id) return true;
    final alt = z.partner[id];
    final p = Partner(id, '${von['name']}', von['rolle'] == 'station' ? Rolle.station : Rolle.bett, ip ?? alt?.ip ?? '', jetzt().millisecondsSinceEpoch);
    z.partner[id] = p;
    final partnerNeu = alt == null || alt.name != p.name || alt.rolle != p.rolle || alt.ip != p.ip;
    final inhaltNeu = z.uebernehmen(Plan.fromJson((j['plan'] as Map).cast()), '${j['geloest'] ?? ''}', jetzt());
    geaendert(partnerNeu || inhaltNeu);
    return true;
  }

  /// Gleicht mit einem Gerät ab. True, wenn es zur Gruppe gehört und geantwortet hat.
  Future<bool> mit(String ip, {int? anPort}) async {
    final code = zustand().code;
    if (code.isEmpty || ip.isEmpty) return false;
    try {
      final text = _nachricht();
      final r = await _client.postUrl(Uri(scheme: 'http', host: ip, port: anPort ?? port, path: '/abgleich'));
      final bytes = utf8.encode(text);
      r.headers
        ..contentType = ContentType.json
        ..set('x-wecker', unterschrift(code, text));
      r.contentLength = bytes.length;
      r.add(bytes);
      final a = await r.close().timeout(const Duration(seconds: 3));
      final antwort = await utf8.decodeStream(a).timeout(const Duration(seconds: 3));
      return a.statusCode == 200 && _annehmen(antwort, a.headers.value('x-wecker') ?? '', ip);
    } catch (_) {
      return false;
    }
  }

  /// Alle bekannten Geräte fragen. Liefert, wie viele geantwortet haben.
  Future<int> alle() async {
    final ips = {for (final p in zustand().partner.values) p.ip}..remove('');
    final r = await Future.wait(ips.map(mit));
    return r.where((x) => x).length;
  }

  /// Heimnetz nach Geräten der Gruppe absuchen, z. B. nach dem Koppeln oder wenn der Router neue Adressen vergeben hat.
  Future<int> suchen({String? zuerst, List<String>? eigene}) async {
    if (_sucht || zustand().code.isEmpty) return 0;
    _sucht = true;
    var gefunden = 0;
    try {
      if (zuerst != null && await mit(zuerst)) gefunden++;
      for (final ip in eigene ?? await eigeneAdressen()) {
        final netz = ip.substring(0, ip.lastIndexOf('.'));
        final ziele = [for (var i = 1; i < 255; i++) '$netz.$i']..remove(ip);
        for (var i = 0; i < ziele.length; i += 32) {
          final r = await Future.wait(ziele.skip(i).take(32).map((z) async => await _offen(z) && await mit(z)));
          gefunden += r.where((x) => x).length;
        }
      }
    } finally {
      _sucht = false;
    }
    return gefunden;
  }

  Future<bool> _offen(String ip) async {
    try {
      (await Socket.connect(ip, port, timeout: const Duration(milliseconds: 600))).destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Läuft auf diesem Rechner schon eine zweite Instanz mit derselben Kennung?
  Future<bool> laeuftSchon() async {
    try {
      final r = await _client.getUrl(Uri(scheme: 'http', host: '127.0.0.1', port: port, path: '/wer'));
      final a = await r.close().timeout(const Duration(seconds: 2));
      return await utf8.decodeStream(a) == 'wecker ${zustand().id}';
    } catch (_) {
      return false;
    }
  }
}

/// Private IPv4-Adressen dieses Geräts (WLAN/LAN zuerst).
Future<List<String>> eigeneAdressen() async {
  try {
    final alle = [
      for (final n in await NetworkInterface.list(type: InternetAddressType.IPv4))
        if (!RegExp(r'^(utun|tun|tap|docker|veth|br-|pdp_ip|rmnet|vmnet|vEthernet)').hasMatch(n.name))
          for (final a in n.addresses)
            if (RegExp(r'^(192\.168|10|172\.(1[6-9]|2\d|3[01]))\.').hasMatch(a.address)) a.address,
    ];
    return alle..sort((a, b) => (b.startsWith('192.168') ? 1 : 0) - (a.startsWith('192.168') ? 1 : 0));
  } catch (_) {
    return [];
  }
}
