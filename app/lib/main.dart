import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'startseite.dart';
import 'steuerung.dart';
import 'weckseite.dart';

const sonne = Color(0xFFFFB02E);

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final sprueche = [
    for (final z in (await rootBundle.loadString('assets/sprueche.txt')).split('\n'))
      if (z.trim().isNotEmpty) z.trim(),
  ];
  // --leise: ohne Ton und Lautstärke (zum Testen), --versteckt: vom Autostart aufgerufen
  final s = await Steuerung.laden(sprueche, leise: args.contains('--leise'));
  runApp(WeckerApp(s));
  await s.starten(versteckt: args.contains('--versteckt'));
}

class WeckerApp extends StatelessWidget {
  final Steuerung s;
  const WeckerApp(this.s, {super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData thema(Brightness h) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: sonne, brightness: h),
      useMaterial3: true,
    );
    return MaterialApp(
      title: 'Wecker',
      debugShowCheckedModeBanner: false,
      theme: thema(Brightness.light),
      darkTheme: thema(Brightness.dark),
      home: ListenableBuilder(listenable: s, builder: (context, _) => s.lage.aktiv || s.begruessung != null ? Weckseite(s) : Startseite(s)),
      // Beim Klingeln offene Dialoge und Unterseiten schließen, sonst verdecken sie die Aufgabe
      navigatorObservers: [_Aufraeumer(s)],
    );
  }
}

class _Aufraeumer extends NavigatorObserver {
  final Steuerung s;
  bool _aktiv = false;
  _Aufraeumer(this.s) {
    s.addListener(() {
      if (s.lage.aktiv && !_aktiv) navigator?.popUntil((r) => r.isFirst);
      _aktiv = s.lage.aktiv;
    });
  }
}
