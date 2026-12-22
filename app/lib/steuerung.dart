/// Verbindet Zustand, Abgleich, Ton und Gerät. Ein Takt pro Sekunde entscheidet, was gerade passiert.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'abgleich.dart';
import 'geraet.dart';
import 'modell.dart';

class Steuerung extends ChangeNotifier with WidgetsBindingObserver {
  final Zustand z;
  final SharedPreferences _speicher;
  final List<String> sprueche;
  final bool leise;
  final geraet = Geraet();
  late final Abgleich abgleich = Abgleich(zustand: () => z, geaendert: _vonAussen);

  Lage lage;
  List<Hinweis> hinweise = [];
  String? ip;

  /// Gesetzt, solange der Bildschirm „Guten Morgen“ steht.
  DateTime? begruessung;

  /// Wie viele Systemwecker gestellt sind (nur Handy und Tablet).
  int? systemwecker;

  /// Schon die erste Anzeige kennt einen laufenden Alarm, damit nicht kurz die Startseite aufblitzt.
  Steuerung._(this.z, this._speicher, this.sprueche, this.leise) : lage = z.lage(DateTime.now());

  static Future<Steuerung> laden(List<String> sprueche, {bool leise = false}) async {
    final p = await SharedPreferences.getInstance();
    Zustand? z;
    try {
      z = Zustand.fromJson(jsonDecode(p.getString('zustand') ?? '') as Map<String, dynamic>);
    } catch (_) {}
    final v = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    final tablet = Geraet.istHandy && v != null && v.physicalSize.shortestSide / v.devicePixelRatio >= 600;
    final station = Geraet.istRechner || tablet;
    z ??= Zustand(
      id: neueId(),
      geraet: Geraet.istRechner ? Platform.localHostname.split('.').first : (Platform.isIOS ? (tablet ? 'iPad' : 'iPhone') : (tablet ? 'Tablet' : 'Handy')),
      rolle: station ? Rolle.station : Rolle.bett,
      versatz: station ? 5 : 0,
    );
    final s = Steuerung._(z, p, sprueche, leise);
    await s.sichern();
    return s;
  }

  Future<void> starten({bool versteckt = false}) async {
    WidgetsBinding.instance.addObserver(this);
    await geraet.starten(versteckt: versteckt);
    geraet.beiAlarm = _aufgewacht;
    await _netz();
    if (Geraet.istRechner && abgleich.lauschtAuf == 0 && await abgleich.laeuftSchon()) exit(0); // läuft schon
    if (Geraet.istHandy) {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(category: AVAudioSessionCategory.playback, options: const {}),
        ),
      );
    }
    Timer.periodic(const Duration(seconds: 1), (_) => takt());
    await _aufgewacht();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _aufgewacht();
  }

  bool get _vorn => WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused && WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden;

  Future<void> _aufgewacht() async {
    await takt();
    await _bildschirm();
    unawaited(_abgleichen(suchen: true));
    await hinweisePruefen();
    await _stellen(erzwingen: true);
  }

  Future<void> hinweisePruefen() async {
    hinweise = await geraet.hinweise();
    notifyListeners();
  }

  // Netz

  Future<void> _netz() async {
    ip = (await eigeneAdressen()).firstOrNull;
    if (z.code.isNotEmpty) await abgleich.starten();
  }

  DateTime _letzterAbgleich = DateTime(2000), _letzteSuche = DateTime(2000);
  bool _gleichtAb = false;

  Future<void> _abgleichen({bool suchen = false}) async {
    if (z.code.isEmpty || _gleichtAb) return;
    _gleichtAb = true;
    try {
      _letzterAbgleich = DateTime.now();
      await _netz();
      final da = await abgleich.alle();
      // Nicht alle erreicht: vielleicht hat der Router neue Adressen vergeben
      if ((da < z.partner.length || z.partner.isEmpty) && suchen && DateTime.now().difference(_letzteSuche).inMinutes >= 5) {
        _letzteSuche = DateTime.now();
        await abgleich.suchen();
      }
    } finally {
      _gleichtAb = false;
    }
  }

  void _vonAussen(bool wichtig) {
    if (wichtig) {
      sichern();
      takt();
      _stellen();
    }
    notifyListeners();
  }

  /// Eigenen Kopplungscode anlegen, den andere Geräte scannen oder abtippen.
  Future<void> gruppeAnlegen() async {
    if (z.code.isEmpty) z.code = neuerCode();
    await sichern();
    await _netz();
    notifyListeners();
  }

  /// Einer Gruppe beitreten. Der Plan der Gruppe gilt dann auch hier. Liefert die Zahl gefundener Geräte.
  Future<int> beitreten(String code, String? zuerst) async {
    if (z.gesperrt(DateTime.now())) return 0;
    z
      ..code = code
      ..partner = {}
      ..plan = z.plan.mit(stand: 0);
    await sichern();
    await _netz();
    final n = await abgleich.suchen(zuerst: zuerst);
    notifyListeners();
    return z.partner.isEmpty ? n : z.partner.length;
  }

  Future<void> entkoppeln() async {
    if (z.gesperrt(DateTime.now())) return;
    z
      ..code = ''
      ..partner = {};
    await abgleich.stoppen();
    await sichern();
    notifyListeners();
  }

  // Einstellungen

  bool get gesperrt => z.gesperrt(DateTime.now());

  Future<void> planen(Plan p) async {
    if (gesperrt) return;
    z.plan = p.mit(stand: DateTime.now().millisecondsSinceEpoch);
    await _nachAenderung();
  }

  Future<void> geraetAendern({String? name, Rolle? rolle, int? versatz}) async {
    if (gesperrt) return;
    z
      ..geraet = name ?? z.geraet
      ..rolle = rolle ?? z.rolle
      ..versatz = versatz ?? z.versatz;
    await _nachAenderung();
  }

  Future<void> _nachAenderung() async {
    notifyListeners();
    await sichern();
    unawaited(_abgleichen());
    await _bildschirm();
    await _stellen();
    await takt();
  }

  Future<void> probe(Duration in_) async {
    z.probe = DateTime.now().add(in_).millisecondsSinceEpoch;
    await _nachAenderung();
  }

  Future<void> probeBeenden() async {
    z.probe = 0;
    await _nachAenderung();
  }

  // Alarm

  /// Aufgabe auf diesem Gerät gelöst.
  Future<void> aufgabeGeloest() async {
    final jetzt = DateTime.now(), l = z.lage(jetzt);
    if (l.weckzeit == null) return;
    if (z.probe != 0 && l.phase == Phase.aufgabe) {
      z.probe = 0;
      begruessung = jetzt;
    } else if (z.mussScannen && l.phase == Phase.aufgabe) {
      z
        ..bettErledigt = schluessel(l.weckzeit!)
        ..gehenSeit = jetzt.millisecondsSinceEpoch;
    } else {
      _fertig(l.weckzeit!);
    }
    await _nachAenderung();
  }

  /// Gescannter Text. True, wenn es der heutige Code einer Station dieser Gruppe ist.
  Future<bool> gescannt(String text) async {
    final t = z.lage(DateTime.now()).weckzeit;
    if (t == null || !stationsCodeOk(text, z.code, t)) return false;
    _fertig(t);
    await _nachAenderung();
    unawaited(_abgleichen(suchen: true));
    return true;
  }

  void _fertig(DateTime t) {
    z.erledigt(t);
    begruessung = DateTime.now();
  }

  void begruessungSchliessen() {
    begruessung = null;
    notifyListeners();
  }

  final _spieler = AudioPlayer();
  bool _spielt = false;
  DateTime? _spieltSeit;
  bool _imTakt = false, _ersterTakt = true;

  Future<void> takt() async {
    if (_imTakt) return;
    _imTakt = true;
    try {
      final jetzt = DateTime.now();
      final neu = z.lage(jetzt);
      if (z.probe != 0 && jetzt.millisecondsSinceEpoch - z.probe > klingeldauer.inMilliseconds) z.probe = 0;
      final wechsel = _ersterTakt || neu.phase != lage.phase || neu.weckzeit != lage.weckzeit;
      _ersterTakt = false;
      if (wechsel && lage.aktiv && !neu.aktiv && lage.weckzeit != null && istGeloest(lage.weckzeit!, z.geloest)) {
        begruessung ??= jetzt; // auch, wenn ein anderes Gerät ausgeschaltet hat
      }
      lage = neu;
      if (neu.aktiv) begruessung = null;
      if (begruessung != null && jetzt.difference(begruessung!).inMinutes >= 15) begruessung = null;

      await geraet.klingeln(neu, leise: leise);
      await _ton(neu);
      if (wechsel) {
        await _bildschirm();
        await _stellen();
      } else if (neu.aktiv && jetzt.second % 15 == 0) {
        await _stellen();
      }
      await _wach(jetzt);
      final pause = neu.aktiv ? const Duration(seconds: 4) : const Duration(minutes: 1);
      if ((_vorn || Geraet.istRechner) && jetzt.difference(_letzterAbgleich) > pause) unawaited(_abgleichen(suchen: true));
      notifyListeners();
    } finally {
      _imTakt = false;
    }
  }

  /// Rechner ab 12 Stunden vorher nicht einschlafen lassen.
  Future<void> _wach(DateTime jetzt) async {
    if (!Geraet.istRechner) return;
    final n = z.plan.naechste(jetzt, 1).firstOrNull;
    await geraet.wachHalten(lage.aktiv || (n != null && n.difference(jetzt).inHours < 12));
  }

  /// Bildschirm an lassen, solange ein Alarm läuft, und auf Tablets, die als Weckstation dienen, dauerhaft.
  Future<void> _bildschirm() async {
    try {
      await WakelockPlus.toggle(enable: lage.aktiv || (z.rolle == Rolle.station && Geraet.istHandy));
    } catch (_) {}
  }

  Future<void> _ton(Lage l) async {
    if (Geraet.klingeltSelbst || leise) return;
    try {
      if (l.klingelt) {
        if (!_spielt) {
          _spielt = true;
          _spieltSeit = DateTime.now();
          await _spieler.setReleaseMode(ReleaseMode.loop);
          await _spieler.setVolume(.2);
          await _spieler.play(AssetSource('klang/${klangFuer(z.plan, l.weckzeit!)}.wav'));
        } else {
          // in zwei Minuten von 20 % auf 100 %
          await _spieler.setVolume(min(1, .2 + .8 * DateTime.now().difference(_spieltSeit!).inSeconds / 120));
          if (_spieler.state != PlayerState.playing) await _spieler.resume();
        }
      } else if (_spielt) {
        _spielt = false;
        await _spieler.stop();
      }
    } catch (e) {
      debugPrint('Ton: $e');
      _spielt = false; // im nächsten Takt neu versuchen
    }
  }

  final _hoerprobe = AudioPlayer();
  Future<void> anhoeren(String klang) async {
    try {
      await _hoerprobe.play(AssetSource('klang/${klang == 'zufall' ? klangFuer(z.plan, DateTime.now()) : klang}.wav'), volume: .5);
      Timer(const Duration(seconds: 6), _hoerprobe.stop);
    } catch (e) {
      debugPrint('Hörprobe: $e');
    }
  }

  String _gestellt = '';

  /// Systemwecker nachziehen. Im Hintergrund nicht, sonst würde die App ihren eigenen Alarm immer weiter hinausschieben.
  Future<void> _stellen({bool erzwingen = false}) async {
    if (!Geraet.istHandy || !_vorn) return;
    final jetzt = DateTime.now();
    final zeiten = z.systemalarme(jetzt);
    final klang = klangFuer(z.plan, zeiten.firstOrNull ?? jetzt);
    final sig = '$klang ${z.plan.name} ${zeiten.map((t) => t.millisecondsSinceEpoch ~/ 1000).join(',')}';
    if (!erzwingen && sig == _gestellt) return;
    _gestellt = sig;
    systemwecker = await geraet.planen(zeiten, klang, 'Guten Morgen${z.plan.name.isEmpty ? '' : ', ${z.plan.name}'}!');
    notifyListeners();
  }

  Future<void> sichern() => _speicher.setString('zustand', jsonEncode(z.toJson()));
}
