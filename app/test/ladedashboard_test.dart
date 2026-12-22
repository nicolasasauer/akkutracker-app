import 'package:akku_auswertung/logging/dienst.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/ui/gestaltung.dart';
import 'package:akku_auswertung/ui/ladedashboard_seite.dart';
import 'package:akku_auswertung/zustand/app_daten.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Das Dashboard zeigt eine laufende Ladung aus den Sekundenwerten, ohne
/// auf gespeicherte Punkte zu warten.
void main() {
  testWidgets('baut sich aus Sekundenwerten auf', (tester) async {
    final beginn = DateTime.now().subtract(const Duration(minutes: 3));
    final live = LiveDaten()
      ..zustand = DienstZustand(
        laeuft: true,
        ladungId: 5,
        ladungBeginn: beginn,
        ladungVerbindung: Verbindung.kabellos,
        ladeart: 1,
        aktuellePunkte: 6,
        letzteLadungPunkte: 0,
        ruhePunkte: 0,
        letzterFehler: null,
      )
      ..werte = const Akkuwerte(
        temperaturC: 33.4,
        stromA: 1.8,
        ladestandProzent: 55,
        spannungV: 4.1,
        verbindung: Verbindung.kabellos,
      )
      ..feinLadung = 5
      ..fein = [
        for (var s = 0; s < 180; s++)
          Messpunkt(
            zeit: beginn.add(Duration(seconds: s)),
            temp: 31 + s / 100,
            strom: 1.8,
            soc: 50 + (s ~/ 36).toDouble(),
            spannung: 4.1,
            typ: 0,
          ),
      ];

    await tester.binding.setSurfaceSize(const Size(420, 2400));
    await tester.pumpWidget(
      MaterialApp(
        theme: themeBauen(Brightness.light, akzentfarben['Petrol']!),
        home: AppScope(
          daten: AppDaten(),
          live: live,
          child: const LadedashboardSeite(ladungId: 5),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Laufende Ladung'), findsOneWidget);
    expect(find.text('33,4 °C'), findsOneWidget);
    expect(find.text('Geladen'), findsOneWidget);
    expect(find.text('+4 %'), findsOneWidget);
    expect(find.text('Akkutemperatur'), findsOneWidget);
    expect(find.text('Ladeleistung'), findsOneWidget);
    // Energie: 1,8 A · 4,1 V über knapp 3 min ≈ 0,4 Wh
    expect(find.text('0,4 Wh'), findsOneWidget);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });
}
