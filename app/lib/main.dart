import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'ui/gestaltung.dart';
import 'ui/hauptseite.dart';
import 'zustand/app_daten.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final darstellung = Darstellung()..laden();
  runApp(AkkuApp(darstellung: darstellung));
}

/// Zeichnet Akkutemperatur und Ladestrom auf und wertet sie aus.
///
/// Die Analyse ist eine Portierung von `auswertung.py` aus dem
/// uebergeordneten Projektordner; ein Golden-Test haelt beide Seiten auf
/// denselben Zahlen.
class AkkuApp extends StatefulWidget {
  final Darstellung darstellung;
  const AkkuApp({super.key, required this.darstellung});

  @override
  State<AkkuApp> createState() => _AkkuAppState();
}

class _AkkuAppState extends State<AkkuApp> {
  final _daten = AppDaten();
  final _live = LiveDaten();

  @override
  void dispose() {
    _daten.dispose();
    _live.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.darstellung;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) => MaterialApp(
        title: 'Akku-Auswertung',
        debugShowCheckedModeBanner: false,
        theme: themeBauen(Brightness.light, d.seed),
        darkTheme: themeBauen(Brightness.dark, d.seed),
        themeMode: d.modus,
        // Deutsch auch in Systembausteinen wie dem Datumsdialog.
        locale: const Locale('de', 'DE'),
        supportedLocales: const [Locale('de', 'DE')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, kind) =>
            AppScope(daten: _daten, live: _live, child: kind!),
        home: HauptSeite(darstellung: d),
      ),
    );
  }
}
