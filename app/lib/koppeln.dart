/// Geräte koppeln: Code zeigen, scannen oder abtippen. Dazu der Scanner, den auch das Ausschalten nutzt.
library;

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'geraet.dart';
import 'modell.dart';
import 'steuerung.dart';

class QrBild extends StatelessWidget {
  final String text;
  final double groesse;
  const QrBild(this.text, {this.groesse = 240, super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
    child: QrImageView(data: text, size: groesse, padding: EdgeInsets.zero, semanticsLabel: 'QR-Code'),
  );
}

/// Kamera-Seite. Gibt den ersten Text zurück, den [passt] annimmt.
class Scanner extends StatefulWidget {
  final String titel;
  final bool Function(String) passt;
  const Scanner(this.titel, this.passt, {super.key});

  static Future<String?> oeffnen(BuildContext c, String titel, bool Function(String) passt) =>
      Navigator.of(c).push(MaterialPageRoute<String>(builder: (_) => Scanner(titel, passt)));

  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  bool _fertig = false, _falsch = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.titel)),
    body: Stack(
      alignment: Alignment.bottomCenter,
      children: [
        MobileScanner(
          onDetect: (f) {
            for (final b in f.barcodes) {
              final t = b.rawValue;
              if (t == null || _fertig) continue;
              if (widget.passt(t)) {
                _fertig = true;
                Navigator.of(context).pop(t);
                return;
              }
              if (!_falsch) setState(() => _falsch = true);
            }
          },
          errorBuilder: (c, e) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                e.errorCode == MobileScannerErrorCode.permissionDenied
                    ? 'Der Wecker darf die Kamera nicht benutzen. Erlaube es in den Einstellungen des Geräts.'
                    : 'Die Kamera lässt sich nicht öffnen.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        if (_falsch)
          const Card(
            margin: EdgeInsets.all(24),
            child: Padding(padding: EdgeInsets.all(16), child: Text('Das ist nicht der richtige Code.')),
          ),
      ],
    ),
  );
}

class Koppeln extends StatefulWidget {
  final Steuerung s;
  const Koppeln(this.s, {super.key});
  @override
  State<Koppeln> createState() => _KoppelnState();
}

class _KoppelnState extends State<Koppeln> {
  final _c = TextEditingController();
  String _meldung = '';
  bool _sucht = false;
  Steuerung get s => widget.s;

  Future<void> _beitreten(String text) async {
    final k = koppelnAus(text);
    if (k == null) return setState(() => _meldung = 'Der Code hat zwölf Zeichen, zum Beispiel ABCD-2345-WXYZ.');
    setState(() {
      _sucht = true;
      _meldung = 'Suche im WLAN …';
    });
    final n = await s.beitreten(k.$1, k.$2);
    if (!mounted) return;
    setState(() {
      _sucht = false;
      _meldung = n > 0 ? 'Gekoppelt! Die Weckzeit gilt jetzt auf allen Geräten.' : 'Kein Gerät mit diesem Code gefunden. Sind beide im selben WLAN, und ist die App dort offen?';
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gerät koppeln')),
    body: ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final t = Theme.of(context).textTheme, z = s.z;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text('Öffne die App auf beiden Geräten im selben WLAN. Auf einem zeigst du den Code, mit dem anderen scannst du ihn oder tippst ihn ab.'),
                const SizedBox(height: 24),
                Text('Code auf diesem Gerät zeigen', style: t.titleMedium),
                const SizedBox(height: 12),
                if (z.code.isEmpty)
                  FilledButton(onPressed: s.gruppeAnlegen, child: const Text('Code zeigen'))
                else ...[
                  Center(child: QrBild(koppelCode(z.code, s.ip), groesse: 220)),
                  const SizedBox(height: 12),
                  Center(
                    child: SelectableText(codeLesbar(z.code), style: t.headlineSmall?.copyWith(fontFamily: 'monospace', letterSpacing: 1)),
                  ),
                  if (z.partner.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text('Verbunden mit ${z.partner.values.map((p) => p.name).join(', ')}', textAlign: TextAlign.center),
                    ),
                ],
                const Divider(height: 48),
                Text('Code eines anderen Geräts eingeben', style: t.titleMedium),
                const SizedBox(height: 12),
                if (Geraet.kannScannen) ...[
                  FilledButton.icon(
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Code scannen'),
                    onPressed: _sucht
                        ? null
                        : () async {
                            final r = await Scanner.oeffnen(context, 'Kopplungscode scannen', (x) => koppelnAus(x) != null);
                            if (r != null) await _beitreten(r);
                          },
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _c,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Code abtippen',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(tooltip: 'Koppeln', icon: const Icon(Icons.arrow_forward), onPressed: _sucht ? null : () => _beitreten(_c.text)),
                  ),
                  onSubmitted: _sucht ? null : _beitreten,
                ),
                const SizedBox(height: 12),
                if (_sucht) const LinearProgressIndicator(),
                Text(_meldung),
                if (z.code.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: TextButton(onPressed: s.gesperrt ? null : s.entkoppeln, child: const Text('Dieses Gerät entkoppeln')),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
