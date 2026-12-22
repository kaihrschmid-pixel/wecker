/// Alles Plattformabhängige: Systemwecker auf Handy und Tablet, Vollbild und Lautstärke am Rechner.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'modell.dart';

/// Was dem Gerät noch fehlt, um zuverlässig zu wecken.
class Hinweis {
  final String id, text;
  const Hinweis(this.id, this.text);
}

class Geraet with WindowListener {
  static final istRechner = Platform.isMacOS || Platform.isWindows || Platform.isLinux;
  static final istHandy = Platform.isIOS || Platform.isAndroid;
  static final kannScannen = istHandy || Platform.isMacOS;

  static const _kanal = MethodChannel('wecker/geraet');

  /// Wird gerufen, wenn das Betriebssystem die App wegen eines Alarms geöffnet hat.
  void Function()? beiAlarm;

  bool _klingelt = false;
  bool _wach = false;
  Process? _wachProzess;
  DateTime _letzteLautstaerke = DateTime(2000), _letztesVollbild = DateTime(2000);
  String? _alteLautstaerke;

  Future<void> starten({required bool versteckt}) async {
    _kanal.setMethodCallHandler((c) async {
      if (c.method == 'alarm') beiAlarm?.call();
    });
    if (!istRechner) return;
    await windowManager.ensureInitialized();
    await windowManager.setTitle('Wecker');
    await windowManager.setMinimumSize(const Size(380, 560));
    await windowManager.setSize(const Size(460, 860));
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    if (versteckt) await windowManager.minimize();
  }

  /// Schließen heißt am Rechner nur: weg vom Bildschirm. Sonst würde er morgens nicht klingeln.
  @override
  void onWindowClose() {
    if (!_klingelt) windowManager.minimize();
  }

  /// Systemwecker stellen (iPhone, iPad, Android). Liefert, wie viele angenommen wurden, oder null ohne Systemwecker.
  Future<int?> planen(List<DateTime> zeiten, String klang, String titel) async {
    if (!istHandy) return null;
    return _ruf<int>('planen', {
      'zeiten': [for (final z in zeiten) z.millisecondsSinceEpoch],
      'klang': klang,
      'titel': titel,
    });
  }

  /// Android klingelt über einen eigenen Dienst weiter, auch wenn die App geschlossen wird.
  static final klingeltSelbst = Platform.isAndroid;

  Future<List<Hinweis>> hinweise() async {
    if (!istHandy) return [];
    final r = await _ruf<List<Object?>>('hinweise') ?? [];
    return [for (final h in r.cast<Map<Object?, Object?>>()) Hinweis('${h['id']}', '${h['text']}')];
  }

  Future<void> hinweisOeffnen(String id) => _ruf<void>('oeffnen', {'id': id});

  Future<T?> _ruf<T>(String name, [Object? arg]) async {
    try {
      return await _kanal.invokeMethod<T>(name, arg);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Beim Klingeln: Fenster nach vorn und im Vollbild halten, Lautstärke hoch.
  /// Der Rechner zeigt den Code schon in der stillen Phase, das Handy lässt seinen Dienst nur beim Klingeln laufen.
  Future<void> klingeln(Lage lage, {required bool leise}) async {
    final an = lage.klingelt || (istRechner && lage.phase == Phase.still);
    final neu = an != _klingelt;
    _klingelt = an;
    if (Platform.isAndroid) {
      if (an) await _ruf<void>('klingeln');
      if (!an) await _ruf<void>('ruhe'); // in jedem Takt: der Dienst kann ohne die App losgeklingelt haben
      return;
    }
    if (!istRechner) return;
    if (neu && Platform.isMacOS) await _ruf<void>('klingelt', an);
    if (an) {
      if (await windowManager.isMinimized()) await windowManager.restore();
      if (neu) {
        // Schlafenden Bildschirm einschalten (Windows macht das über die Wachsperre selbst)
        if (Platform.isMacOS) unawaited(_befehl('/usr/bin/caffeinate', ['-u', '-t', '5']));
        if (Platform.isLinux) unawaited(_befehl('xset', ['dpms', 'force', 'on']));
        await windowManager.show();
        await windowManager.setAlwaysOnTop(true);
      }
      // Nicht mitten in die Vollbild-Animation des Mac hineinfunken
      if (DateTime.now().difference(_letztesVollbild).inSeconds >= 3 && !await windowManager.isFullScreen()) {
        _letztesVollbild = DateTime.now();
        await windowManager.setFullScreen(true);
      }
      if (neu || !await windowManager.isFocused()) await windowManager.focus();
      if (!leise && lage.klingelt && DateTime.now().difference(_letzteLautstaerke).inSeconds > 10) {
        _letzteLautstaerke = DateTime.now();
        unawaited(_laut());
      }
    } else if (neu) {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setFullScreen(false);
      unawaited(_lautstaerkeZurueck());
    }
  }

  Future<ProcessResult?> _befehl(String p, List<String> a) async {
    try {
      return await Process.run(p, a).timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  Future<void> _laut() async {
    if (Platform.isMacOS) {
      final alt = await _befehl('osascript', ['-e', 'output volume of (get volume settings)']);
      _alteLautstaerke ??= '${alt?.stdout}'.trim();
      await _befehl('osascript', ['-e', 'set volume output volume 100 without output muted']);
    } else if (Platform.isLinux) {
      final alt = await _befehl('pactl', ['get-sink-volume', '@DEFAULT_SINK@']);
      _alteLautstaerke ??= RegExp(r'(\d+)%').firstMatch('${alt?.stdout}')?[1];
      await _befehl('pactl', ['set-sink-mute', '@DEFAULT_SINK@', '0']);
      await _befehl('pactl', ['set-sink-volume', '@DEFAULT_SINK@', '100%']);
    } else {
      // 50-mal „Lauter“ ergibt 100 % und hebt die Stummschaltung auf
      await _befehl('powershell', ['-NoProfile', '-Command', r'$s=New-Object -ComObject WScript.Shell;1..50|%{$s.SendKeys([char]175)}']);
    }
  }

  Future<void> _lautstaerkeZurueck() async {
    final alt = int.tryParse(_alteLautstaerke ?? '');
    _alteLautstaerke = null;
    if (alt == null) return;
    if (Platform.isMacOS) await _befehl('osascript', ['-e', 'set volume output volume $alt']);
    if (Platform.isLinux) await _befehl('pactl', ['set-sink-volume', '@DEFAULT_SINK@', '$alt%']);
  }

  /// Rechner (nicht den Bildschirm) wach halten, damit er zur Weckzeit noch läuft.
  Future<void> wachHalten(bool an) async {
    if (!istRechner || an == _wach) return;
    _wach = an;
    _wachProzess?.kill();
    _wachProzess = null;
    if (!an) return;
    try {
      if (Platform.isMacOS) {
        _wachProzess = await Process.start('/usr/bin/caffeinate', ['-is', '-w', '$pid']);
      } else if (Platform.isLinux) {
        _wachProzess = await Process.start('systemd-inhibit', ['--what=sleep:idle', '--who=Wecker', '--why=Alarm', 'tail', '--pid=$pid', '-f', '/dev/null']);
      } else {
        // ES_CONTINUOUS | ES_SYSTEM_REQUIRED, endet mit der App
        final skript =
            r"$k=Add-Type -PassThru -Name W -Namespace K -MemberDefinition '[DllImport("
            "kernel32.dll"
            ")]public static extern uint SetThreadExecutionState(uint f);';"
            '\$null=\$k::SetThreadExecutionState(2147483649);Wait-Process -Id $pid';
        final b = <int>[];
        for (final c in skript.replaceAll('""', '"').codeUnits) {
          b.addAll([c & 0xff, c >> 8]);
        }
        _wachProzess = await Process.start('powershell', ['-NoProfile', '-WindowStyle', 'Hidden', '-EncodedCommand', base64Encode(b)]);
      }
      unawaited(_wachProzess!.stdout.drain<void>());
      unawaited(_wachProzess!.stderr.drain<void>());
    } catch (_) {
      _wachProzess = null;
    }
  }

  // Autostart am Rechner

  static const _kennung = 'io.github.kaihrschmidpixel.wecker';
  File? get _autostartDatei {
    final h = Platform.environment['HOME'] ?? '';
    if (Platform.isMacOS) return File('$h/Library/LaunchAgents/$_kennung.plist');
    if (Platform.isLinux) return File('${Platform.environment['XDG_CONFIG_HOME'] ?? '$h/.config'}/autostart/$_kennung.desktop');
    return null;
  }

  static const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  Future<bool> autostart() async {
    if (Platform.isWindows) return (await _befehl('reg', ['query', _runKey, '/v', 'Wecker']))?.exitCode == 0;
    return await _autostartDatei?.exists() ?? false;
  }

  Future<void> autostartSetzen(bool an) async {
    final exe = Platform.resolvedExecutable;
    if (Platform.isWindows) {
      await _befehl('reg', an ? ['add', _runKey, '/v', 'Wecker', '/d', '"$exe" --versteckt', '/f'] : ['delete', _runKey, '/v', 'Wecker', '/f']);
      return;
    }
    final d = _autostartDatei;
    if (d == null) return;
    if (!an) {
      if (await d.exists()) await d.delete();
      return;
    }
    await d.parent.create(recursive: true);
    await d.writeAsString(
      Platform.isMacOS
          // Startet bei der Anmeldung und nach einem Absturz neu, aber nicht nach normalem Beenden
          ? '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>Label</key><string>$_kennung</string>'
                '<key>ProgramArguments</key><array><string>${const HtmlEscape().convert(exe)}</string><string>--versteckt</string></array>'
                '<key>RunAtLoad</key><true/><key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict></dict></plist>\n'
          : '[Desktop Entry]\nType=Application\nName=Wecker\nExec="$exe" --versteckt\nX-GNOME-Autostart-enabled=true\n',
    );
  }
}
