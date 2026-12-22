/// Vollbild beim Wecken: Aufgabe, Weg zur Weckstation, Scan und Begrüßung.
library;

import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'aufgaben.dart';
import 'geraet.dart';
import 'koppeln.dart';
import 'modell.dart';
import 'startseite.dart' show uhr;
import 'steuerung.dart';

const _tinte = Color(0xFF2B1A00);

/// Jeden Morgen ein anderer Himmel, dunkle Schrift bleibt immer gut lesbar.
const _himmel = [
  [Color(0xFFFFE08A), Color(0xFFFFB56B)],
  [Color(0xFFFFD1DC), Color(0xFFFFC27A)],
  [Color(0xFFBFE3FF), Color(0xFFFFE3A3)],
  [Color(0xFFE3D4FF), Color(0xFFFFCBA4)],
  [Color(0xFFC9F2DC), Color(0xFFFFE58F)],
];

class Weckseite extends StatelessWidget {
  final Steuerung s;
  const Weckseite(this.s, {super.key});

  @override
  Widget build(BuildContext context) {
    final l = s.lage, z = s.z, jetzt = DateTime.now();
    final farben = l.phase == Phase.still ? const [Color(0xFFF6E7C8), Color(0xFFEBD3A6)] : _himmel[jetzt.day % _himmel.length];
    return Theme(
      data: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFB35900)), useMaterial3: true),
      child: PopScope(
        canPop: false,
        child: Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: farben),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: DefaultTextStyle.merge(
                      style: const TextStyle(color: _tinte, fontSize: 20, height: 1.35),
                      textAlign: TextAlign.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(uhr(jetzt.hour, jetzt.minute), style: const TextStyle(fontSize: 76, fontWeight: FontWeight.w700, height: 1.1)),
                          const SizedBox(height: 12),
                          ..._inhalt(context, l, z),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _inhalt(BuildContext context, Lage l, Zustand z) {
    if (!l.aktiv) return [_Begruessung(s)];
    final station = z.rolle == Rolle.station && z.code.isNotEmpty && z.plan.scan && z.probe == 0;
    final seite = ValueKey('${l.weckzeit}');
    switch (l.phase) {
      case Phase.still || Phase.aufgabe when station:
        final bis = l.bis;
        return [
          Text(
            bis != null
                ? 'Jetzt mit dem Handy scannen, dann bleibt es still. Sonst klingelt es um ${uhr(bis.hour, bis.minute)}.'
                : 'Mit dem Handy in der Wecker-App scannen, dann ist Ruhe.',
          ),
          const SizedBox(height: 20),
          QrBild(stationsCode(z.code, z.id, l.weckzeit!), groesse: min(MediaQuery.sizeOf(context).shortestSide * .55, 420)),
          const SizedBox(height: 20),
          // Wer hier steht, ist schon aufgestanden. Ohne Handy gibt es dafür doppelt so viele Aufgaben.
          _OhneHandy(s, key: seite, text: 'Kein Handy zur Hand? Dann löse hier doppelt so viele Aufgaben.'),
        ];
      case Phase.still:
        return [Text('Löse die Aufgabe jetzt, dann bleibt es still. Sonst klingelt es um ${uhr(l.bis!.hour, l.bis!.minute)}.'), const SizedBox(height: 16), Raetsel(s, key: seite)];
      case Phase.gehen || Phase.scannen:
        final rest = l.bis?.difference(DateTime.now()).inSeconds ?? 0;
        return [
          Text(
            l.phase == Phase.gehen
                ? 'Gut gemacht! Jetzt aufstehen und den Code der Weckstation scannen. Noch ${rest ~/ 60}:${'${rest % 60}'.padLeft(2, '0')} Ruhe.'
                : 'Steh auf und scanne den Code der Weckstation.',
          ),
          const SizedBox(height: 24),
          if (Geraet.kannScannen)
            FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20), textStyle: const TextStyle(fontSize: 22)),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Code scannen'),
              onPressed: () async {
                final r = await Scanner.oeffnen(context, 'Weckstation scannen', (t) => stationsCodeOk(t, z.code, l.weckzeit!));
                if (r != null) await s.gescannt(r);
              },
            ),
          const SizedBox(height: 24),
          if (l.phase == Phase.scannen || !Geraet.kannScannen) _OhneHandy(s, key: seite, text: 'Weckstation aus oder defekt? Dann löse doppelt so viele Aufgaben.'),
        ];
      default:
        return [Raetsel(s, key: seite), if (z.probe != 0) TextButton(onPressed: s.probeBeenden, child: const Text('Probealarm abbrechen'))];
    }
  }
}

class _OhneHandy extends StatefulWidget {
  final Steuerung s;
  final String text;
  const _OhneHandy(this.s, {required this.text, super.key});
  @override
  State<_OhneHandy> createState() => _OhneHandyState();
}

class _OhneHandyState extends State<_OhneHandy> {
  bool _auf = false;
  @override
  Widget build(BuildContext context) => _auf
      ? Raetsel(widget.s, faktor: 2)
      : TextButton(
          onPressed: () => setState(() => _auf = true),
          child: Text(widget.text, textAlign: TextAlign.center),
        );
}

/// Eine Reihe Denkaufgaben. Erst wenn alle gelöst sind, ist Ruhe.
class Raetsel extends StatefulWidget {
  final Steuerung s;
  final int faktor;
  const Raetsel(this.s, {this.faktor = 1, super.key});
  @override
  State<Raetsel> createState() => _RaetselState();
}

class _RaetselState extends State<Raetsel> {
  final _z = Random();
  late final String _art = waehleArt(widget.s.z.plan.aufgabe, _z);
  late final int _stufe = widget.s.z.plan.stufe;
  late final int _anzahl = anzahlAufgaben(_art, _stufe) * widget.faktor;
  late Aufgabe _a = _neu();
  int _geschafft = 0;
  String _fehler = '';

  Aufgabe _neu() => neueAufgabe(_art, _stufe, widget.s.sprueche, _z);

  void _richtig() {
    if (_geschafft + 1 >= _anzahl) {
      unawaited(widget.s.aufgabeGeloest());
      return;
    }
    setState(() {
      _geschafft++;
      _fehler = '';
      _a = _neu();
    });
  }

  void _falsch(String text, {bool neu = true}) => setState(() {
    _fehler = text;
    if (neu) _a = _neu();
  });

  @override
  Widget build(BuildContext context) {
    final a = _a;
    return Column(
      children: [
        Text(a.auftrag),
        if (_anzahl > 1) Text('Aufgabe ${_geschafft + 1} von $_anzahl', style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 16),
        switch (a) {
          SpruchAufgabe() => _Tippen(
            key: ObjectKey(a),
            vorgabe: a.spruch,
            zeilen: 3,
            pruefen: (t) => spruchOk(a.spruch, t) ? _richtig() : _falsch(spruchFehler(a.spruch, t), neu: false),
          ),
          RechenAufgabe() => _Tippen(
            key: ObjectKey(a),
            vorgabe: '${a.text} = ?',
            zahl: true,
            pruefen: (t) => int.tryParse(t.trim()) == a.ergebnis ? _richtig() : _falsch('Leider falsch. Hier ist eine neue Aufgabe.'),
          ),
          MusterAufgabe() => _Muster(a.folge, _richtig, () => _falsch('Das war nicht die Reihenfolge. Hier kommt eine neue.'), key: ObjectKey(a)),
          ZahlenAufgabe() => _Zahlen(a.zahlen, _richtig, () => _falsch('Da war eine kleinere Zahl. Neue Runde!'), key: ObjectKey(a)),
        },
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            _fehler,
            style: const TextStyle(color: Color(0xFF9B1C0E), fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ),
      ],
    );
  }
}

class _Tippen extends StatefulWidget {
  final String vorgabe;
  final bool zahl;
  final int zeilen;
  final void Function(String) pruefen;
  const _Tippen({required this.vorgabe, required this.pruefen, this.zahl = false, this.zeilen = 1, super.key});
  @override
  State<_Tippen> createState() => _TippenState();
}

class _TippenState extends State<_Tippen> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        widget.vorgabe,
        style: TextStyle(fontSize: widget.zahl ? 44 : 27, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _c,
        autofocus: true,
        maxLines: widget.zeilen,
        minLines: 1,
        textAlign: widget.zahl ? TextAlign.center : TextAlign.start,
        style: TextStyle(fontSize: widget.zahl ? 32 : 22, color: _tinte),
        keyboardType: widget.zahl ? TextInputType.number : TextInputType.text,
        textInputAction: TextInputAction.done,
        // Abtippen, nicht einfügen
        enableInteractiveSelection: false,
        contextMenuBuilder: null,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.white,
          hintText: widget.zahl ? 'Ergebnis' : 'Hier abtippen',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onSubmitted: widget.pruefen,
        onEditingComplete: () {}, // Tastatur offen lassen
      ),
      const SizedBox(height: 16),
      FilledButton(
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 18), textStyle: const TextStyle(fontSize: 20)),
        onPressed: () => widget.pruefen(_c.text),
        child: const Text('Fertig'),
      ),
    ],
  );
}

class _Kachel extends StatelessWidget {
  final Color farbe;
  final String? text;
  final String label;
  final VoidCallback? tippen;
  const _Kachel(this.farbe, this.label, this.tippen, {this.text});
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    excludeSemantics: true,
    child: Material(
      color: farbe,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: tippen,
        child: Center(
          child: Text(
            text ?? '',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: _tinte),
          ),
        ),
      ),
    ),
  );
}

Widget _gitter(List<Widget> k) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 340),
  child: GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, children: k),
);

class _Muster extends StatefulWidget {
  final List<int> folge;
  final VoidCallback richtig, falsch;
  const _Muster(this.folge, this.richtig, this.falsch, {super.key});
  @override
  State<_Muster> createState() => _MusterState();
}

class _MusterState extends State<_Muster> {
  int? _hell;
  bool _zeigt = true;
  int _pos = 0;

  @override
  void initState() {
    super.initState();
    _zeigen();
  }

  Future<void> _zeigen() async {
    setState(() {
      _zeigt = true;
      _pos = 0;
    });
    await Future<void>.delayed(const Duration(milliseconds: 900));
    for (final f in widget.folge) {
      if (!mounted) return;
      setState(() => _hell = f);
      await Future<void>.delayed(const Duration(milliseconds: 550));
      if (!mounted) return;
      setState(() => _hell = null);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (mounted) setState(() => _zeigt = false);
  }

  void _tippen(int i) {
    if (i != widget.folge[_pos]) return widget.falsch();
    setState(() {
      _pos++;
      _hell = i;
    });
    Timer(const Duration(milliseconds: 180), () {
      if (mounted && _hell == i) setState(() => _hell = null);
    });
    if (_pos == widget.folge.length) widget.richtig();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _gitter([for (var i = 0; i < 9; i++) _Kachel(_hell == i ? const Color(0xFFD9480F) : Colors.white70, 'Feld ${i + 1}', _zeigt ? null : () => _tippen(i))]),
      const SizedBox(height: 8),
      _zeigt ? const Text('Schau genau hin …') : TextButton(onPressed: _zeigen, child: const Text('Noch einmal zeigen')),
    ],
  );
}

class _Zahlen extends StatefulWidget {
  final List<int> zahlen;
  final VoidCallback richtig, falsch;
  const _Zahlen(this.zahlen, this.richtig, this.falsch, {super.key});
  @override
  State<_Zahlen> createState() => _ZahlenState();
}

class _ZahlenState extends State<_Zahlen> {
  final _weg = <int>{};

  void _tippen(int n) {
    if (widget.zahlen.any((x) => x < n && !_weg.contains(x))) return widget.falsch();
    setState(() => _weg.add(n));
    if (_weg.length == widget.zahlen.length) widget.richtig();
  }

  @override
  Widget build(BuildContext context) => _gitter([for (final n in widget.zahlen) _weg.contains(n) ? const SizedBox() : _Kachel(Colors.white70, '$n', () => _tippen(n), text: '$n')]);
}

class _Begruessung extends StatefulWidget {
  final Steuerung s;
  const _Begruessung(this.s);
  @override
  State<_Begruessung> createState() => _BegruessungState();
}

class _BegruessungState extends State<_Begruessung> {
  final _u = ueberraschungen[Random().nextInt(ueberraschungen.length)];
  @override
  Widget build(BuildContext context) {
    final n = widget.s.z.plan.name;
    return Column(
      children: [
        Text('Guten Morgen${n.isEmpty ? '' : ', $n'}! ☀️', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
        const SizedBox(height: 24),
        Text(_u, style: const TextStyle(fontSize: 24)),
        const SizedBox(height: 32),
        FilledButton(onPressed: widget.s.begruessungSchliessen, child: const Text('Los geht’s')),
      ],
    );
  }
}
