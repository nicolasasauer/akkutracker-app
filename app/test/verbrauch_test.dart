import 'dart:math' as math;

import 'package:akku_auswertung/analyse/verbrauch.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/ui/gestaltung.dart';
import 'package:akku_auswertung/ui/verbrauch_karte.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Messpunkt punkt(DateTime zeit, num soc, bool? an, {double strom = -0.3}) =>
    Messpunkt(
      zeit: zeit,
      temp: 28,
      strom: strom,
      soc: soc.toDouble(),
      typ: 0,
      bildschirmAn: an,
    );

/// Simuliert Tage mit bekannten Raten: kurze Nutzung, lange Pausen, ein Punkt
/// je Wechsel, dazwischen alle fuenf Minuten einer, solange das Geraet wach
/// ist. Im Schlaf faellt gar keiner. Bei 15 % wird auf 100 % geladen.
({List<Messpunkt> ruhe, List<Session> ladungen}) nutzung({
  double rateAn = 12,
  double rateAus = 0.8,
  int tage = 14,
}) {
  final zufall = math.Random(7);
  final ruhe = <Messpunkt>[];
  final ladungen = <Session>[];
  var zeit = DateTime(2026, 9, 1, 8);
  final schluss = zeit.add(Duration(days: tage));
  var soc = 100.0;
  while (zeit.isBefore(schluss)) {
    for (final an in [true, false]) {
      ruhe.add(punkt(zeit, soc.floor(), an));
      var rest = an ? 1 + zufall.nextInt(12) : 10 + zufall.nextInt(110);
      while (rest > 0) {
        final schritt = an ? math.min(rest, 5) : rest;
        zeit = zeit.add(Duration(minutes: schritt));
        soc -= (an ? rateAn : rateAus) * schritt / 60;
        rest -= schritt;
        if (rest > 0) ruhe.add(punkt(zeit, soc.floor(), an));
      }
    }
    if (soc < 15) {
      ladungen.add(
        Session(
          typ: 1,
          tMin: const [],
          punkte: [
            punkt(zeit, soc.floor(), false, strom: 2),
            punkt(zeit.add(const Duration(hours: 1)), 100, false, strom: 2),
          ],
        ),
      );
      zeit = zeit.add(const Duration(minutes: 61));
      soc = 100;
    }
  }
  return (ruhe: ruhe, ladungen: ladungen);
}

void main() {
  final t0 = DateTime(2026, 9, 1, 12);
  DateTime t(int min) => t0.add(Duration(minutes: min));

  group('berechneVerbrauch', () {
    test('findet bekannte Raten trotz ganzer Prozent', () {
      final n = nutzung();
      final v = berechneVerbrauch(n.ruhe, n.ladungen);
      expect(v.genug, isTrue);
      expect(v.an.prozentProStunde, closeTo(12, 1));
      expect(v.aus.prozentProStunde, closeTo(0.8, 0.15));
    });

    test('Ladezeit zaehlt nicht als Entladung', () {
      final v = berechneVerbrauch(
        [punkt(t(0), 50, false), punkt(t(60), 49, false)],
        [
          Session(
            typ: 1,
            tMin: const [],
            punkte: [punkt(t(10), 50, false), punkt(t(50), 52, false)],
          ),
        ],
      );
      // Nur die zehn Minuten bis zum Anstecken.
      expect(v.aus.stunden, closeTo(10 / 60, 1e-9));
      expect(v.aus.prozent, 0);
    });

    test('nicht aufgezeichnetes Laden wird verworfen', () {
      final v = berechneVerbrauch([
        punkt(t(0), 50, false),
        punkt(t(60), 70, false),
      ], []);
      expect(v.aus.stunden, 0);
    });

    test('Rueckspringen um ein Prozent wird gegengerechnet', () {
      final v = berechneVerbrauch([
        punkt(t(0), 50, true),
        punkt(t(5), 49, true),
        punkt(t(10), 50, true),
        punkt(t(15), 49, true),
      ], []);
      expect(v.an.prozent, 1);
    });

    test('lange Luecken zaehlen nur bei ausgeschaltetem Bildschirm', () {
      final an = berechneVerbrauch([
        punkt(t(0), 50, true),
        punkt(t(60), 40, false),
      ], []);
      expect(an.an.stunden, 0);
      final aus = berechneVerbrauch([
        punkt(t(0), 50, false),
        punkt(t(60), 49, true),
      ], []);
      expect(aus.aus.stunden, 1);
      final tot = berechneVerbrauch([
        punkt(t(0), 50, false),
        punkt(t(600), 30, false),
      ], []);
      expect(tot.aus.stunden, 0);
    });

    test('ohne Bildschirmangabe kein Beitrag', () {
      final v = berechneVerbrauch([
        punkt(t(0), 50, null),
        punkt(t(5), 48, null),
      ], []);
      expect(v.gesamt.stunden, 0);
      expect(v.genug, isFalse);
    });

    test('Laufzeit, Leistung und Anteile', () {
      const v = Verbrauch(
        an: Verbrauchsanteil(stunden: 10, prozent: 100),
        aus: Verbrauchsanteil(stunden: 90, prozent: 100),
      );
      expect(v.an.laufzeitStunden, closeTo(10, 1e-9));
      expect(v.an.leistungW(3000, 4), closeTo(1.2, 1e-9));
      expect(v.an.leistungW(null, 4), isNull);
      expect(v.anteilAn, 0.5);
      expect(v.zeitanteilAn, 0.1);
      expect(v.gesamt.prozentProStunde, 2);
    });
  });

  group('Karte', () {
    Widget app(Verbrauch v, double? mah) => MaterialApp(
      theme: themeBauen(Brightness.light, akzentfarben['Petrol']!),
      home: Scaffold(
        body: SingleChildScrollView(
          child: VerbrauchKarte(verbrauch: v, kapazitaetMah: mah),
        ),
      ),
    );
    const v = Verbrauch(
      an: Verbrauchsanteil(stunden: 10, prozent: 100),
      aus: Verbrauchsanteil(stunden: 90, prozent: 100),
    );

    testWidgets('zeigt beide Zustaende', (t) async {
      await t.pumpWidget(app(v, 3000));
      expect(find.text('10,0 %/h'), findsOneWidget);
      expect(find.text('reicht 3,8 Tage'), findsOneWidget);
      expect(find.text('ca. 1,2 W'), findsOneWidget);
    });

    testWidgets('ohne Kapazitaet keine Watt', (t) async {
      await t.pumpWidget(app(v, null));
      expect(find.textContaining(' W'), findsNothing);
      expect(find.text('10,0 %/h'), findsOneWidget);
    });

    testWidgets('zu wenig Daten: Stand statt Zahl', (t) async {
      await t.pumpWidget(app(Verbrauch.leer, 3000));
      expect(find.textContaining('zu wenig Leerlaufdaten'), findsOneWidget);
      expect(find.textContaining('%/h'), findsNothing);
    });
  });
}
