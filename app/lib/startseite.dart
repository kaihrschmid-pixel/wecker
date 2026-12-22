/// Startseite: alles, was man einstellen kann, auf einen Blick.
library;

import 'package:material_ui/material_ui.dart';

import 'geraet.dart';
import 'koppeln.dart';
import 'modell.dart';
import 'steuerung.dart';

const _tage = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const _tageLang = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];

String uhr(int h, int m) => '$h:${'$m'.padLeft(2, '0')}';

class Startseite extends StatelessWidget {
  final Steuerung s;
  const Startseite(this.s, {super.key});

  String _naechster() {
    final z = s.z, jetzt = DateTime.now();
    final n = z.plan.naechste(jetzt, 1).firstOrNull;
    if (n == null) return z.plan.an ? 'Kein Wochentag gewählt' : 'Wecker ist aus';
    final d = n.difference(jetzt) + const Duration(minutes: 1);
    final in_ = d.inHours >= 24 ? '${_tageLang[n.weekday - 1]}, ${uhr(n.hour, n.minute)}' : 'in ${d.inHours} Std. ${d.inMinutes % 60} Min.';
    return 'Nächster Alarm: $in_';
  }

  @override
  Widget build(BuildContext context) {
    final z = s.z, p = z.plan, t = Theme.of(context), zu = s.gesperrt;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                for (final h in s.hinweise)
                  Card(
                    color: t.colorScheme.errorContainer,
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber_rounded),
                      title: Text(h.text),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await s.geraet.hinweisOeffnen(h.id);
                        await s.hinweisePruefen();
                      },
                    ),
                  ),
                if (zu)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.lock_clock),
                      title: Text('Gleich ist Weckzeit'),
                      subtitle: Text('Eine Stunde vorher lässt sich nichts mehr ändern. So kann dich dein müdes Ich nicht austricksen.'),
                    ),
                  ),
                AbsorbPointer(
                  absorbing: zu,
                  child: Opacity(
                    opacity: zu ? .5 : 1,
                    child: Column(children: [_zeit(context, p), _aufwachen(context, p), _geraete(context), _dieses(context)]),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.alarm_on),
                  label: Text(z.probe != 0 ? 'Probealarm um ${_probeUhr()} (abbrechen)' : 'Probealarm in 15 Sekunden'),
                  onPressed: () async {
                    if (z.probe != 0) return s.probeBeenden();
                    await s.probe(const Duration(seconds: 15));
                    if (context.mounted && Geraet.istHandy) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sperr jetzt den Bildschirm, dann siehst du, wie es morgens ist.')));
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _probeUhr() {
    final t = DateTime.fromMillisecondsSinceEpoch(s.z.probe);
    return '${uhr(t.hour, t.minute)}:${'${t.second}'.padLeft(2, '0')}';
  }

  Widget _zeit(BuildContext context, Plan p) {
    final t = Theme.of(context);
    return _Karte([
      Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final neu = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: p.stunde, minute: p.minute),
                  helpText: 'Weckzeit',
                  cancelText: 'Abbrechen',
                  confirmText: 'Fertig',
                  hourLabelText: 'Stunde',
                  minuteLabelText: 'Minute',
                  builder: (c, kind) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: kind!),
                );
                if (neu != null) await s.planen(s.z.plan.mit(stunde: neu.hour, minute: neu.minute, an: true));
              },
              child: Text(
                uhr(p.stunde, p.minute),
                style: t.textTheme.displayLarge?.copyWith(fontWeight: FontWeight.w600, color: p.an ? null : t.disabledColor),
              ),
            ),
          ),
          Semantics(
            label: 'Wecker an',
            child: Switch(
              value: p.an,
              onChanged: (v) => s.planen(p.mit(an: v)),
            ),
          ),
        ],
      ),
      Text(_naechster(), style: t.textTheme.bodyLarge),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 1; i <= 7; i++)
            Semantics(
              label: _tageLang[i - 1],
              selected: p.tage.contains(i),
              button: true,
              excludeSemantics: true,
              child: InkResponse(
                onTap: () => s.planen(p.mit(tage: p.tage.contains(i) ? ({...p.tage}..remove(i)) : {...p.tage, i})),
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: p.tage.contains(i) ? t.colorScheme.primary : t.colorScheme.surfaceContainerHighest,
                  foregroundColor: p.tage.contains(i) ? t.colorScheme.onPrimary : t.colorScheme.onSurfaceVariant,
                  child: Text(_tage[i - 1], style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _aufwachen(BuildContext context, Plan p) => _Karte(titel: 'So wirst du wach', [
    _Wahl('Aufgabe', aufgabenArten, p.aufgabe, (v) => s.planen(p.mit(aufgabe: v))),
    const SizedBox(height: 12),
    SizedBox(
      width: double.infinity,
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 1, label: Text('Leicht')),
          ButtonSegment(value: 2, label: Text('Mittel')),
          ButtonSegment(value: 3, label: Text('Schwer')),
        ],
        selected: {p.stufe},
        showSelectedIcon: false,
        onSelectionChanged: (v) => s.planen(p.mit(stufe: v.first)),
      ),
    ),
    const SizedBox(height: 16),
    Row(
      children: [
        Expanded(child: _Wahl('Melodie', klaenge, p.klang, (v) => s.planen(p.mit(klang: v)))),
        IconButton(tooltip: 'Anhören', icon: const Icon(Icons.play_circle_outline), onPressed: () => s.anhoeren(p.klang)),
      ],
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Aufstehen und Code scannen'),
      subtitle: Text(
        s.z.hatStation || s.z.rolle == Rolle.station
            ? 'Nach der Aufgabe musst du mit dem Handy zur Weckstation laufen.'
            : 'Wirkt, sobald ein zweites Gerät als Weckstation gekoppelt ist.',
      ),
      value: p.scan,
      onChanged: (v) => s.planen(p.mit(scan: v)),
    ),
    _TextZeile('Dein Name für die Begrüßung', p.name, (v) => s.planen(s.z.plan.mit(name: v))),
  ]);

  Widget _geraete(BuildContext context) {
    final z = s.z;
    return _Karte(titel: 'Meine Geräte', [
      if (z.partner.isEmpty)
        Text(
          z.code.isEmpty
              ? 'Koppel dein Handy mit Mac, iPad oder PC. Dann gilt die Weckzeit überall.'
              : 'Noch kein anderes Gerät gefunden. Beide müssen im selben WLAN sein und die App offen haben.',
        )
      else
        for (final p in z.partner.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(p.rolle == Rolle.station ? Icons.kitchen_outlined : Icons.bed_outlined),
            title: Text(p.name),
            subtitle: Text('${p.rolle == Rolle.station ? 'Weckstation' : 'Am Bett'}, ${_gesehen(p.gesehen)}'),
          ),
      const SizedBox(height: 12),
      FilledButton.tonalIcon(
        icon: const Icon(Icons.add_link),
        label: const Text('Gerät koppeln'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Koppeln(s))),
      ),
    ]);
  }

  String _gesehen(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 2) return 'verbunden';
    if (d.inMinutes < 60) return 'zuletzt vor ${d.inMinutes} Min.';
    if (d.inHours < 24) return 'zuletzt vor ${d.inHours} Std.';
    return 'zuletzt vor ${d.inDays} ${d.inDays == 1 ? 'Tag' : 'Tagen'}';
  }

  Widget _dieses(BuildContext context) {
    final z = s.z;
    return _Karte(titel: 'Dieses Gerät', [
      _TextZeile('Name', z.geraet, (v) => s.geraetAendern(name: v.isEmpty ? z.geraet : v)),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<Rolle>(
          segments: const [
            ButtonSegment(value: Rolle.bett, icon: Icon(Icons.bed_outlined), label: Text('Am Bett')),
            ButtonSegment(value: Rolle.station, icon: Icon(Icons.kitchen_outlined), label: Text('Weckstation')),
          ],
          selected: {z.rolle},
          showSelectedIcon: false,
          onSelectionChanged: (v) => s.geraetAendern(rolle: v.first),
        ),
      ),
      const SizedBox(height: 8),
      if (z.rolle == Rolle.station) ...[
        const Text('Steht in einem anderen Raum, zeigt morgens einen Code und klingelt, bis du da bist.'),
        const SizedBox(height: 12),
        _Wahl(
          'Klingelt',
          {
            for (final m in {0, 2, 5, 10, 15, z.versatz}.toList()..sort()) '$m': m == 0 ? 'zur Weckzeit' : '$m Minuten nach der Weckzeit',
          },
          '${z.versatz}',
          (v) => s.geraetAendern(versatz: int.parse(v)),
        ),
        if (Geraet.istHandy)
          const Padding(padding: EdgeInsets.only(top: 12), child: Text('Lass das Gerät nachts am Ladekabel und die App geöffnet, dann bleibt der Bildschirm an.')),
      ] else
        const Text('Klingelt zur Weckzeit, bis du die Aufgabe gelöst hast.'),
      if (Geraet.istRechner) _Autostart(s.geraet),
      if (Geraet.istRechner)
        const Text('Der Rechner muss nachts am Netzteil hängen, ein Laptop außerdem aufgeklappt sein. Das Fenster darfst du schließen, der Wecker läuft weiter.'),
    ]);
  }
}

class _Karte extends StatelessWidget {
  final String? titel;
  final List<Widget> kinder;
  const _Karte(this.kinder, {this.titel});
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titel != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(titel!, style: Theme.of(context).textTheme.titleLarge),
            ),
          ...kinder,
        ],
      ),
    ),
  );
}

class _Wahl extends StatelessWidget {
  final String titel, wert;
  final Map<String, String> werte;
  final ValueChanged<String> neu;
  const _Wahl(this.titel, this.werte, this.wert, this.neu);
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    key: ValueKey('$titel $wert'),
    initialValue: wert,
    isExpanded: true,
    decoration: InputDecoration(labelText: titel, border: const OutlineInputBorder()),
    items: [for (final e in werte.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
    onChanged: (v) => v == null ? null : neu(v),
  );
}

/// Textfeld, das beim Verlassen speichert.
class _TextZeile extends StatefulWidget {
  final String titel, wert;
  final ValueChanged<String> neu;
  const _TextZeile(this.titel, this.wert, this.neu);
  @override
  State<_TextZeile> createState() => _TextZeileState();
}

class _TextZeileState extends State<_TextZeile> {
  late final _c = TextEditingController(text: widget.wert);
  final _f = FocusNode();

  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (!_f.hasFocus) _sichern();
    });
  }

  void _sichern() {
    final v = _c.text.trim();
    if (v != widget.wert) widget.neu(v);
  }

  @override
  void didUpdateWidget(_TextZeile alt) {
    super.didUpdateWidget(alt);
    if (alt.wert != widget.wert && !_f.hasFocus) _c.text = widget.wert;
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    focusNode: _f,
    maxLength: 30,
    decoration: InputDecoration(labelText: widget.titel, border: const OutlineInputBorder(), counterText: ''),
    onSubmitted: (_) => _sichern(),
    onTapOutside: (_) => _f.unfocus(),
  );
}

class _Autostart extends StatefulWidget {
  final Geraet g;
  const _Autostart(this.g);
  @override
  State<_Autostart> createState() => _AutostartState();
}

class _AutostartState extends State<_Autostart> {
  bool? _an;
  @override
  void initState() {
    super.initState();
    _lesen();
  }

  Future<void> _lesen() async {
    final a = await widget.g.autostart();
    if (mounted) setState(() => _an = a);
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('Beim Anmelden automatisch starten'),
    value: _an ?? false,
    onChanged: _an == null
        ? null
        : (v) async {
            await widget.g.autostartSetzen(v);
            await _lesen();
          },
  );
}
