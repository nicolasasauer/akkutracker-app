import 'dart:io';

import 'package:akku_auswertung/analyse/auswerten.dart';
import 'package:akku_auswertung/analyse/kapazitaet.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/ui/gestaltung.dart';
import 'package:akku_auswertung/ui/kapazitaet_karte.dart';
import 'package:akku_auswertung/ui/nennkapazitaet_dialog.dart';
import 'package:akku_auswertung/zustand/app_daten.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Konstante Ladung eines Akkus mit bekannter Kapazitaet, alle 30 s ein Punkt.
/// Der Ladestand wird wie auf dem Geraet auf ganze Prozent abgeschnitten.
Session ladung({
  required DateTime beginn,
  double mah = 3000,
  double strom = 1.5,
  double von = 20.4,
  double bis = 70,
  int? lueckeBeiPunkt,
  int lueckeS = 600,
}) {
  final punkte = <Messpunkt>[];
  var s = 0;
  for (var i = 0; ; i++) {
    if (i == lueckeBeiPunkt) s += lueckeS;
    final soc = von + strom * 1000 * s / 3600 / mah * 100;
    if (soc > bis) break;
    punkte.add(
      Messpunkt(
        zeit: beginn.add(Duration(seconds: s)),
        temp: 30,
        strom: strom,
        soc: soc.floorToDouble(),
        typ: 1,
      ),
    );
    s += 30;
  }
  return Session(typ: 1, punkte: punkte, tMin: const []);
}

void main() {
  final tag = DateTime(2026, 1, 5, 20);

  group('schaetzeKapazitaet', () {
    test('findet die bekannte Kapazitaet trotz ganzer Prozent', () {
      for (final mah in [3000.0, 5000.0, 8400.0]) {
        final k = schaetzeKapazitaet([ladung(beginn: tag, mah: mah)]);
        expect(k.messungen.single.mah, closeTo(mah, mah * 0.02));
      }
    });

    test('kleiner Hub zaehlt nicht', () {
      final k = schaetzeKapazitaet([ladung(beginn: tag, bis: 45)]);
      expect(k.messungen, isEmpty);
      expect(k.aktuellMah, isNull);
    });

    test('ueber eine Luecke wird nicht integriert', () {
      // Beide Haelften bleiben unter 30 Prozentpunkten.
      final k = schaetzeKapazitaet([ladung(beginn: tag, lueckeBeiPunkt: 55)]);
      expect(k.messungen, isEmpty);
    });

    test('aktueller Wert erst ab fuenf Ladungen', () {
      List<Session> n(int anzahl) => [
        for (var i = 0; i < anzahl; i++)
          ladung(beginn: tag.add(Duration(days: i))),
      ];
      expect(schaetzeKapazitaet(n(4)).aktuellMah, isNull);
      expect(schaetzeKapazitaet(n(5)).aktuellMah, closeTo(3000, 60));
    });

    test('nur die juengsten 20 bilden den Wert, Monate den Verlauf', () {
      final k = schaetzeKapazitaet([
        // Absichtlich verkehrt herum eingereiht.
        for (var i = 0; i < 20; i++)
          ladung(beginn: DateTime(2026, 2, 1 + i), mah: 3000),
        for (var i = 0; i < 25; i++)
          ladung(beginn: DateTime(2026, 1, 1 + i), mah: 4000),
        ladung(beginn: DateTime(2025, 12, 1), mah: 4000),
      ]);
      expect(k.verwendet, 20);
      expect(k.aktuellMah, closeTo(3000, 60));
      // Der Dezember hat nur eine Ladung und bekommt keinen Punkt.
      expect([for (final m in k.monate) m.monat.month], [1, 2]);
      expect(k.monate.first.median, closeTo(4000, 80));
    });

    test('SOH nur mit Nennkapazitaet', () {
      const k = Kapazitaet(messungen: [], monate: [], aktuellMah: 3120);
      expect(k.sohProzent(3900), closeTo(80, 1e-9));
      expect(k.sohProzent(null), isNull);
      expect(Kapazitaet.leer.sohProzent(3900), isNull);
    });

    test('Aufzeichnungen im Projektordner ergeben stabile Werte', () {
      final k = auswerten({
        for (final d in Directory('..').listSync().whereType<File>())
          if (d.uri.pathSegments.last.startsWith('ChargingLog_'))
            d.uri.pathSegments.last: d.readAsStringSync(),
      }).kapazitaet;
      // Gilt fuer die Demodaten wie fuer eigene Aufzeichnungen: Kein Monat
      // liegt mehr als zehn Prozent neben dem aktuellen Wert.
      expect(k.messungen.length, greaterThan(100));
      for (final m in k.monate) {
        expect(m.median, closeTo(k.aktuellMah!, k.aktuellMah! * 0.1));
      }
    });
  });

  group('Oberflaeche', () {
    Widget app(Widget kind) => MaterialApp(
      theme: themeBauen(Brightness.light, akzentfarben['Petrol']!),
      home: Scaffold(body: SingleChildScrollView(child: kind)),
    );
    final voll = schaetzeKapazitaet([
      for (var m = 1; m <= 4; m++)
        for (var i = 0; i < 6; i++) ladung(beginn: DateTime(2026, m, 1 + i)),
    ]);

    testWidgets('ohne Nennkapazitaet kein SOH, sondern der Knopf', (t) async {
      var getippt = false;
      await t.pumpWidget(
        app(
          KapazitaetKarte(
            kapazitaet: voll,
            nennMah: null,
            aufNennkapazitaet: () => getippt = true,
          ),
        ),
      );
      expect(find.textContaining('(SOH)'), findsNothing);
      await t.tap(find.textContaining('Nennkapazität eintragen'));
      expect(getippt, isTrue);
      expect(find.text('Monatsmedian'), findsOneWidget);
    });

    testWidgets('mit Nennkapazitaet steht der SOH da', (t) async {
      await t.pumpWidget(
        app(
          KapazitaetKarte(
            kapazitaet: voll,
            nennMah: 3900,
            aufNennkapazitaet: () {},
          ),
        ),
      );
      expect(find.textContaining('(SOH) ca. 77 %'), findsOneWidget);
    });

    testWidgets('zu wenige Ladungen werden begruendet', (t) async {
      await t.pumpWidget(
        app(
          KapazitaetKarte(
            kapazitaet: Kapazitaet.leer,
            nennMah: 3900,
            aufNennkapazitaet: () {},
          ),
        ),
      );
      expect(find.textContaining('0 von 5 Ladungen'), findsOneWidget);
      expect(find.textContaining('(SOH)'), findsNothing);
    });

    testWidgets('Dialog prueft, speichert und entfernt', (t) async {
      SharedPreferences.setMockInitialValues({});
      final daten = AppDaten();
      await t.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => nennkapazitaetErfragen(context, daten),
              child: const Text('auf'),
            ),
          ),
        ),
      );
      Future<void> eingeben(String text) async {
        await t.tap(find.text('auf'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), text);
        await t.tap(find.text('Speichern'));
        await t.pumpAndSettle();
      }

      await eingeben('39');
      expect(find.text('Zwischen 500 und 30.000 mAh'), findsOneWidget);
      await t.tap(find.text('Abbrechen'));
      await t.pumpAndSettle();
      expect(daten.nennkapazitaetMah, isNull);

      await eingeben('3.900');
      expect(daten.nennkapazitaetMah, 3900);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('nennkapazitaet_mah'), 3900);

      await eingeben('');
      expect(daten.nennkapazitaetMah, isNull);
      expect(prefs.containsKey('nennkapazitaet_mah'), isFalse);
    });
  });
}
