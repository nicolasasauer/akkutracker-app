import 'dart:io';
import 'dart:math' as math;

import 'package:akku_auswertung/analyse/auswerten.dart';
import 'package:akku_auswertung/analyse/aggregation.dart';
import 'package:akku_auswertung/analyse/pipeline.dart';
import 'package:akku_auswertung/analyse/konstanten.dart';
import 'package:akku_auswertung/analyse/nutzung.dart';
import 'package:akku_auswertung/analyse/parser.dart';
import 'package:akku_auswertung/analyse/ruhe.dart';
import 'package:akku_auswertung/analyse/standort.dart';
import 'package:akku_auswertung/analyse/standort_clustering.dart';
import 'package:akku_auswertung/analyse/statistik.dart';
import 'package:akku_auswertung/model/kennzahlen.dart';
import 'package:akku_auswertung/model/ladeart.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/model/standort.dart';
import 'package:flutter_test/flutter_test.dart';

/// Golden-Test gegen die Python-Auswertung.
///
/// Die Dart-Pipeline liest dieselben ChargingLog-CSVs wie `auswertung.py` und
/// muss dieselben Kennzahlen liefern wie die zuletzt erzeugte
/// `session_kennzahlen.csv`. Das ist die Absicherung dagegen, dass die beiden
/// Implementierungen auseinanderdriften — die App darf keine anderen Zahlen
/// zeigen als die Referenzauswertung am PC.
///
/// Die Referenzwerte sind auf drei Nachkommastellen gerundet abgelegt, daher
/// die Toleranz von 0,001.
const double toleranz = 0.001;

/// Projektwurzel: Die Tests laufen im Paketordner `app/`, die Daten liegen eine
/// Ebene darueber.
final Directory projektWurzel = Directory('..');

double? _zahl(String feld) {
  if (feld.trim().isEmpty) return null;
  return double.parse(feld.replaceAll(',', '.'));
}

/// Eine Zeile aus `session_kennzahlen.csv`.
///
/// Wird ueber die Spaltennamen gelesen, nicht ueber feste Positionen: Sobald
/// die Python-Auswertung eine Spalte ergaenzt (etwa die Akkuspannung),
/// verschieben sich sonst alle Indizes und der Test scheitert an etwas, das gar
/// kein Fehler ist.
class GoldenZeile {
  final int typ;
  final DateTime start;
  final double dauerMin;
  final int nSamples;
  final double socStart;
  final double socEnde;
  final double laderatePctH;
  final double stromMittelA;
  final double leistungMittelW;
  final double leistungSpitzeW;
  final bool leistungGemessen;
  final double? spannungMittelV;
  final double tempStart;
  final double tempEnde;
  final double tempMax;
  final double deltaTMax;
  final double zeitBisTmaxMin;
  final double? aufheizrate;
  final double? gleichgewicht;
  final double zeitUeber40Min;
  final double dauerUnter80Min;
  final double dauerAb80Min;
  final double? laderateUnter80PctH;
  final double? laderateAb80PctH;

  GoldenZeile.ausSpalten(Map<String, String> f)
    : typ = int.parse(f['typ']!),
      start = DateTime.parse(f['start']!),
      dauerMin = _zahl(f['dauer_min']!)!,
      nSamples = int.parse(f['n_samples']!),
      socStart = _zahl(f['soc_start']!)!,
      socEnde = _zahl(f['soc_ende']!)!,
      laderatePctH = _zahl(f['laderate_pct_h']!)!,
      stromMittelA = _zahl(f['strom_mittel_A']!)!,
      leistungMittelW = _zahl(f['leistung_mittel_W']!)!,
      leistungSpitzeW = _zahl(f['leistung_spitze_W']!)!,
      leistungGemessen = (f['leistung_gemessen'] ?? '').trim() == 'True',
      spannungMittelV = _zahl(f['spannung_mittel_V'] ?? ''),
      tempStart = _zahl(f['temp_start']!)!,
      tempEnde = _zahl(f['temp_ende']!)!,
      tempMax = _zahl(f['temp_max']!)!,
      deltaTMax = _zahl(f['delta_t_max']!)!,
      zeitBisTmaxMin = _zahl(f['zeit_bis_tmax_min']!)!,
      aufheizrate = _zahl(f['aufheizrate_C_min']!),
      gleichgewicht = _zahl(f['gleichgewicht_temp']!),
      zeitUeber40Min = _zahl(f['zeit_ueber_40_min']!)!,
      dauerUnter80Min = _zahl(f['dauer_unter_80_min']!)!,
      dauerAb80Min = _zahl(f['dauer_ab_80_min']!)!,
      laderateUnter80PctH = _zahl(f['laderate_unter_80_pct_h']!),
      laderateAb80PctH = _zahl(f['laderate_ab_80_pct_h']!);
}

/// Ordnet die Felder einer CSV-Zeile ihren Spaltennamen zu.
Map<String, String> _nachSpalten(List<String> kopf, String zeile) {
  final werte = zeile.split(';');
  return {
    for (var i = 0; i < kopf.length && i < werte.length; i++) kopf[i]: werte[i],
  };
}

/// Sucht den zuletzt erzeugten Auswertungsordner.
Directory? neuesteAuswertung() {
  final basis = Directory('${projektWurzel.path}/Testergebnisse');
  if (!basis.existsSync()) return null;
  final ordner =
      basis
          .listSync()
          .whereType<Directory>()
          .where((d) => File('${d.path}/session_kennzahlen.csv').existsSync())
          .toList()
        ..sort(
          (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
        );
  return ordner.isEmpty ? null : ordner.last;
}

String _zwei(int n) => n.toString().padLeft(2, '0');

/// Baut eine synthetische Logzeile im Format des Loggers.
/// Die Stunde steht wie in den echten Dateien ohne fuehrende Null.
String _zeile(DateTime t, double temp, double strom, int soc) =>
    '${_zwei(t.day)}.${_zwei(t.month)}.${t.year};'
    '${t.hour}:${_zwei(t.minute)}:${_zwei(t.second)};'
    '${temp.toStringAsFixed(1).replaceAll('.', ',')};$strom;$soc';

/// Erzeugt eine plausible Ladesession: erster Punkt mit Entladestrom (wie im
/// echten Log), danach alle 30 s ein Messpunkt mit steigender Temperatur.
String _sessionText(
  DateTime start,
  int punkte, {
  bool mitMarker = true,
  double? spannung,
}) {
  final puffer = StringBuffer();
  if (mitMarker) {
    puffer.writeln('----------------Neue_Ladesession----------------');
  }
  for (var i = 0; i < punkte; i++) {
    final t = start.add(Duration(seconds: 30 * i));
    final zeile = _zeile(t, 30.0 + i * 0.1, i == 0 ? -1.4 : 0.9, 20 + i ~/ 4);
    puffer.writeln(spannung == null ? zeile : '$zeile;$spannung');
  }
  return puffer.toString();
}

void main() {
  group('Ladearten mit zweistelliger Nummer', () {
    test('vergibt fortlaufende Nummern ohne Lücken zu füllen', () {
      // Nummern stehen im Dateinamen und bleiben dauerhaft mit einem Geraet
      // verknuepft. Eine frei gewordene Nummer darf deshalb nicht neu
      // vergeben werden, sonst mischen sich zwei Geraete in einer Datei.
      expect(naechsteFreieNummer([]), 1);
      expect(naechsteFreieNummer([1, 2, 3]), 4);
      expect(naechsteFreieNummer([1, 3]), 2);
      expect(naechsteFreieNummer([1, 2, 3, 4, 5, 6, 10, 11]), 7);
    });

    test('zweistellige Ladeart wird aus dem Dateinamen gelesen', () {
      // Der Knackpunkt: "10_08_2026" darf nicht als Typ 1 gelesen werden.
      final schluessel = dateiSchluessel('ChargingLog_10_08_2026.csv');
      expect(schluessel?.typ, 10);
      expect(schluessel?.jahr, 2026);
      expect(schluessel?.monat, 8);
    });

    test('bekommt einen neutralen Namen und eine eigene Farbe', () {
      // Wie die Geraete heissen, weiss nur, wer sie besitzt — im Code stehen
      // deshalb keine Beispielnamen, die sonst jedem Neuinstallierten die
      // Geraete einer fremden Person anzeigen wuerden.
      expect(ladeartFuer(10).name, 'Ladegerät 10');
      expect(ladeartFuer(11).name, 'Ladegerät 11');
      // Ein selbst vergebener Name gewinnt.
      expect(
        ladeartFuer(10, eigeneNamen: {10: 'Nachttisch-Pad'}).name,
        'Nachttisch-Pad',
      );
      // Jede Ladeart braucht eine eigene Farbe — sonst sind zwei Kurven im
      // Diagramm nicht auseinanderzuhalten. Typ 7 und 8 stehen stellvertretend
      // fuer noch unbenannte Ladearten: Die duerfen nicht die Farbe einer
      // vergebenen Ladeart erwischen (genau das ist mit Typ 7 und
      // „THREEKEY oben" passiert, als beide orange bekamen).
      final vergeben = [1, 2, 3, 4, 5, 6, 10, 11];
      for (final (bezeichnung, farbe) in [
        ('hell', farbeHellFuer),
        ('dunkel', farbeDunkelFuer),
      ]) {
        final farben = vergeben.map(farbe).toList();
        expect(
          farben.toSet().length,
          farben.length,
          reason:
              'vergebene Ladearten müssen unterscheidbar sein ($bezeichnung)',
        );
        for (final unbekannt in [7, 8, 9, 12]) {
          expect(
            farben.contains(farbe(unbekannt)),
            isFalse,
            reason:
                'Typ $unbekannt darf keine vergebene Farbe bekommen '
                '($bezeichnung)',
          );
        }
      }
    });

    test('ihre Sessions landen in der Auswertung', () {
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': _sessionText(
          DateTime(2026, 8, 11, 20),
          40, // 40 Punkte à 30 s = 19,5 min
        ),
      });
      expect(ergebnis.typen, contains(10));
      expect(ergebnis.auswertung.kennzahlen.single.typ, 10);
      // Der fuehrende Entladepunkt muss abgeschnitten sein.
      expect(ergebnis.auswertung.kennzahlen.single.nSamples, 39);
    });

    test('Session über den Monatswechsel bleibt eine Session', () {
      // Der Logger legt zum Monatsersten eine neue Datei an, ohne Marker.
      // August endet 23:59:30, September beginnt nahtlos 00:00:00.
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': _sessionText(
          DateTime(2026, 8, 31, 23, 40),
          40,
        ),
        'ChargingLog_10_09_2026.csv': _sessionText(
          DateTime(2026, 9, 1, 0, 0),
          40,
          mitMarker: false,
        ),
      });
      expect(
        ergebnis.auswertung.kennzahlen.length,
        1,
        reason: 'Die Session darf an der Dateigrenze nicht zerschnitten werden',
      );
      expect(ergebnis.auswertung.kennzahlen.single.dauerMin, greaterThan(30));
    });

    test('wenige Sessions liefern Einzelverläufe statt eines Medians', () {
      // Der Fall einer frisch gekauften Ladeart: Es gibt erst ein, zwei
      // Messungen. Ohne Einzelverlaeufe blieben alle Diagramme leer, weil eine
      // Medianekurve mindestens acht beitragende Sessions verlangt.
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv':
            _sessionText(DateTime(2026, 8, 11, 20), 40) +
            _sessionText(DateTime(2026, 8, 11, 22), 40),
      });

      expect(ergebnis.auswertung.kennzahlen.length, 2);
      expect(
        ergebnis.kurven.where((k) => k.typ == 10),
        isEmpty,
        reason: 'zwei Sessions reichen nicht für einen Median',
      );
      final einzeln = ergebnis.einzelverlaeufe
          .where((v) => v.typ == 10)
          .toList();
      expect(einzeln.length, 2);
      expect(einzeln.first.minuten, isNotEmpty);
      expect(einzeln.first.deltaT.length, einzeln.first.minuten.length);
    });

    test('gut belegte Ladearten bekommen weiterhin nur einen Median', () {
      // Gegenprobe: Ab der Schwelle darf es keine Einzelverlaeufe mehr geben,
      // sonst waere das Diagramm bei 331 Sessions ein Strichgewitter.
      final dateien = <String, String>{};
      final puffer = StringBuffer();
      for (var i = 0; i < 10; i++) {
        puffer.write(_sessionText(DateTime(2026, 8, 11 + i, 20), 40));
      }
      dateien['ChargingLog_10_08_2026.csv'] = puffer.toString();

      final ergebnis = auswerten(dateien);
      expect(ergebnis.auswertung.kennzahlen.length, 10);
      expect(ergebnis.kurven.where((k) => k.typ == 10), isNotEmpty);
      expect(ergebnis.einzelverlaeufe.where((v) => v.typ == 10), isEmpty);
    });

    test('stört die Reihenfolge der einstelligen Ladearten nicht', () {
      // Alphabetisch stuende "ChargingLog_10_..." vor "ChargingLog_1_...".
      // Wuerde danach sortiert, koennte eine offene Session von Ladeart 10
      // faelschlich in die Dateien von Ladeart 1 hineinlaufen.
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': _sessionText(
          DateTime(2026, 8, 11, 20),
          40,
        ),
        'ChargingLog_1_01_2026.csv': _sessionText(DateTime(2026, 1, 5, 18), 40),
      });
      final typen = ergebnis.auswertung.kennzahlen.map((k) => k.typ).toList();
      expect(typen, containsAll([1, 10]));
      expect(ergebnis.auswertung.kennzahlen.length, 2);
    });
  });

  group('Akkuspannung als sechste Spalte', () {
    test('fünfspaltige Zeilen bleiben lesbar und schätzen die Leistung', () {
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': _sessionText(
          DateTime(2026, 8, 11, 20),
          40,
        ),
      });
      final k = ergebnis.auswertung.kennzahlen.single;
      expect(k.leistungGemessen, isFalse);
      expect(k.spannungMittelV, isNull);
      // Schaetzung ueber die feste Zellspannung
      expect(k.leistungMittelW, closeTo(k.stromMittelA * 3.85, 1e-9));
    });

    test('sechsspaltige Zeilen liefern eine gemessene Leistung', () {
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': _sessionText(
          DateTime(2026, 8, 11, 20),
          40,
          spannung: 4.2,
        ),
      });
      final k = ergebnis.auswertung.kennzahlen.single;
      expect(k.leistungGemessen, isTrue);
      expect(k.spannungMittelV, closeTo(4.2, 1e-9));
      // Bei konstanter Spannung ist P = U * I_mittel
      expect(k.leistungMittelW, closeTo(k.stromMittelA * 4.2, 1e-9));
      // ... und deutlich mehr als die Schaetzung mit 3,85 V
      expect(k.leistungMittelW, greaterThan(k.stromMittelA * 3.85));
    });

    test('unplausible Spannung wird verworfen statt verrechnet', () {
      // 42 V kann keine Akkuzelle sein — etwa wenn der Logger Millivolt
      // schreibt oder die Spalte verrutscht. Dann lieber die ehrliche
      // Schaetzung als eine falsche "Messung".
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': _sessionText(
          DateTime(2026, 8, 11, 20),
          40,
          spannung: 4200,
        ),
      });
      final k = ergebnis.auswertung.kennzahlen.single;
      expect(k.leistungGemessen, isFalse);
      expect(k.leistungMittelW, closeTo(k.stromMittelA * 3.85, 1e-9));
    });

    test('gemischte Session bleibt bei der Schätzung', () {
      // Eine Session, die ueber den Formatwechsel laeuft: Die erste Haelfte hat
      // keine Spannung. Halb gemessen waere schlechter als klar geschaetzt.
      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv':
            _sessionText(DateTime(2026, 8, 31, 23, 40), 40) +
            _sessionText(
              DateTime(2026, 9, 1, 0, 0),
              40,
              mitMarker: false,
              spannung: 4.1,
            ),
      });
      final k = ergebnis.auswertung.kennzahlen.single;
      expect(k.leistungGemessen, isFalse);
      expect(k.spannungMittelV, isNull);
    });
  });

  group('Erwaermung ueber dem Ladestrom', () {
    /// Zwei Ladearten mit **demselben** Strom, aber unterschiedlicher
    /// Erwaermung. Genau das soll die Kurve trennen -- und genau das kann die
    /// Temperaturkurve ueber der Zeit nicht.
    Session baue({
      required int typ,
      required double strom,
      required double gradProMinute,
    }) {
      final start = DateTime(2026, 8, 1, 12);
      final punkte = <Messpunkt>[];
      for (var i = 0; i < 60; i++) {
        punkte.add(
          Messpunkt(
            zeit: start.add(Duration(seconds: 30 * i)),
            temp: 25 + gradProMinute * (i * 0.5),
            strom: strom,
            soc: 30 + i * 0.5,
            typ: typ,
            spannung: 4.0,
          ),
        );
      }
      return Session(
        typ: typ,
        punkte: punkte,
        tMin: [for (var i = 0; i < punkte.length; i++) i * 0.5],
      );
    }

    test('trennt zwei Ladegeraete bei gleichem Strom', () {
      final auswertung = berechneKennzahlen([
        for (var k = 0; k < 3; k++)
          baue(typ: 1, strom: 1.5, gradProMinute: 0.1),
        for (var k = 0; k < 3; k++)
          baue(typ: 2, strom: 1.5, gradProMinute: 0.2),
      ]);
      final kurven = waermeProStromBins(auswertung);
      expect(kurven, hasLength(2));

      // Beide liegen im selben Strom-Bin -- der Vergleich ist also fair.
      final binsEins = kurven.firstWhere((k) => k.typ == 1).punkte;
      final binsZwei = kurven.firstWhere((k) => k.typ == 2).punkte;
      expect(
        binsEins.map((p) => p.x).toSet(),
        binsZwei.map((p) => p.x).toSet(),
      );

      // Und Ladeart 2 heizt bei demselben Strom doppelt so stark.
      final medianEins = binsEins.first.stromMed;
      final medianZwei = binsZwei.first.stromMed;
      expect(medianZwei, greaterThan(medianEins * 1.5));
    });

    test('Punkte ab der Taper-Grenze zaehlen nicht mit', () {
      // Nachgestellt wird das normale Lade-Tapering: Bis 90 % fliesst viel
      // Strom bei maessiger Erwaermung, darueber faellt der Strom von selbst,
      // waehrend die Waerme im Geraet bleibt. Ohne die Grenze landeten genau
      // diese Punkte -- kleiner Strom, grosses Delta T -- links in der Kurve
      // und liessen das Ladegeraet dort viel zu warm aussehen.
      Session mitTaper(int typ) {
        final start = DateTime(2026, 8, 1, 12);
        final punkte = <Messpunkt>[];
        for (var i = 0; i < 80; i++) {
          final soc = 60 + i * 0.5;
          punkte.add(
            Messpunkt(
              zeit: start.add(Duration(seconds: 30 * i)),
              temp: 25 + i * 0.1,
              strom: soc < socTaperGrenze ? 1.5 : 0.15,
              soc: soc,
              typ: typ,
              spannung: 4.0,
            ),
          );
        }
        return Session(
          typ: typ,
          punkte: punkte,
          tMin: [for (var i = 0; i < punkte.length; i++) i * 0.5],
        );
      }

      final auswertung = berechneKennzahlen([
        for (var k = 0; k < 3; k++) mitTaper(1),
      ]);
      expect(
        auswertung.sessions
            .expand((s) => s.punkte)
            .any((p) => p.soc >= socTaperGrenze),
        isTrue,
        reason: 'der Testfall muss die Grenze ueberhaupt ueberschreiten',
      );

      final punkte = waermeProStromBins(auswertung).single.punkte;
      expect(punkte, isNotEmpty);
      // Kein Bin unterhalb von 1 A: Die kleinen Taper-Stroeme sind draussen.
      expect(
        punkte.every((p) => p.x >= 1.0),
        isTrue,
        reason: 'Taper-Punkte duerfen nicht in die Kurve',
      );
    });
  });

  group('Nutzungsprofil', () {
    /// Baut eine Reihe gleichmaessiger Punkte im Fuenf-Minuten-Takt.
    List<Messpunkt> reihe({
      required DateTime von,
      required int minuten,
      required double temp,
      required double soc,
      double socProStunde = 0,
    }) {
      final aus = <Messpunkt>[];
      for (var m = 0; m <= minuten; m += 5) {
        aus.add(
          Messpunkt(
            zeit: von.add(Duration(minutes: m)),
            temp: temp,
            strom: socProStunde > 0 ? 1.0 : -0.3,
            soc: (soc + socProStunde * m / 60).clamp(0, 100),
            typ: 0,
            spannung: 4.0,
            bildschirmAn: false,
          ),
        );
      }
      return aus;
    }

    test('die effektive Temperatur folgt der Arrhenius-Beziehung', () {
      // Zwei gleich lange Haelften bei 25 und 35 Grad. Bei doppelter Rate je
      // 10 K ist die mittlere Rate 1,5 -- und die zugehoerige Temperatur liegt
      // deshalb **ueber** dem arithmetischen Mittel von 30 Grad. Genau das ist
      // der Punkt der Rechnung: Waerme wiegt ueberproportional.
      final start = DateTime(2026, 8, 1);
      final punkte = [
        ...reihe(von: start, minuten: 24 * 60, temp: 25, soc: 60),
        ...reihe(
          von: start.add(const Duration(hours: 24, minutes: 5)),
          minuten: 24 * 60,
          temp: 35,
          soc: 60,
        ),
      ];
      final profil = nutzungsprofil(punkte, const [], const []);
      expect(profil, isNotNull);
      expect(profil!.mittlereTemperaturC, closeTo(30, 0.2));
      expect(
        profil.effektiveTemperaturC,
        greaterThan(profil.mittlereTemperaturC),
      );
      // Nachgerechnet: ln(1,5) / (Ea/R) = 6,37e-5, das ergibt 303,9 K.
      expect(profil.effektiveTemperaturC, closeTo(30.8, 0.2));
    });

    test('bei durchgehend gleicher Temperatur ist beides dasselbe', () {
      final profil = nutzungsprofil(
        reihe(von: DateTime(2026, 8, 1), minuten: 48 * 60, temp: 28, soc: 60),
        const [],
        const [],
      );
      expect(profil!.effektiveTemperaturC, closeTo(28, 0.01));
      expect(profil.mittlereTemperaturC, closeTo(28, 0.01));
    });

    test('Zeit je Ladestand und Anteil oben', () {
      final start = DateTime(2026, 8, 1);
      final punkte = [
        // 30 h bei 60 %, danach 10 h bei 90 %.
        ...reihe(von: start, minuten: 30 * 60, temp: 25, soc: 60),
        ...reihe(
          von: start.add(const Duration(hours: 30, minutes: 5)),
          minuten: 10 * 60,
          temp: 25,
          soc: 90,
        ),
      ];
      final profil = nutzungsprofil(punkte, const [], const [])!;
      final oben = profil.ladestand.firstWhere((f) => f.von == 80);
      expect(oben.stunden, closeTo(10, 0.2));
      expect(profil.anteilHoherLadestand, closeTo(10 / 40, 0.02));
      expect(profil.ladestandEinordnung, Einordnung.ueblich);
    });

    test('Vollladungen zaehlen nur das Hinzugekommene', () {
      final start = DateTime(2026, 8, 1);
      // Zweimal von 40 auf 90 Prozent: zusammen 100 Punkte, also eine
      // Vollladung -- obwohl der Akku nie voll war.
      final punkte = <Messpunkt>[];
      var t = start;
      for (var runde = 0; runde < 2; runde++) {
        punkte.addAll(
          reihe(von: t, minuten: 10 * 60, temp: 25, soc: 40, socProStunde: 5),
        );
        t = t.add(const Duration(hours: 10, minutes: 5));
        punkte.addAll(
          reihe(von: t, minuten: 10 * 60, temp: 25, soc: 90, socProStunde: -5),
        );
        t = t.add(const Duration(hours: 10, minutes: 5));
      }
      final profil = nutzungsprofil(punkte, const [], const [])!;
      expect(profil.vollladungen, closeTo(1.0, 0.05));
      // Und die zwei abgeschlossenen Entladungen mit je 50 Punkten Tiefe.
      expect(profil.entladetiefen.length, greaterThanOrEqualTo(1));
      expect(profil.medianEntladetiefe, closeTo(50, 2));
    });

    test('zu wenig Aufzeichnung ergibt kein Profil', () {
      final profil = nutzungsprofil(
        reihe(von: DateTime(2026, 8, 1), minuten: 10 * 60, temp: 25, soc: 60),
        const [],
        const [],
      );
      expect(profil, isNull, reason: 'unter einem Tag sagt nichts');
    });

    test('Luecken zaehlen nicht als erfasst und druecken die Abdeckung', () {
      final start = DateTime(2026, 8, 1);
      final punkte = [
        ...reihe(von: start, minuten: 24 * 60, temp: 25, soc: 60),
        // Acht Stunden Funkstille, dann geht es weiter.
        ...reihe(
          von: start.add(const Duration(hours: 32)),
          minuten: 24 * 60,
          temp: 25,
          soc: 60,
        ),
      ];
      final profil = nutzungsprofil(punkte, const [], const [])!;
      expect(profil.zeitraumStunden, closeTo(56, 0.2));
      expect(profil.erfassteStunden, closeTo(48, 0.3));
      expect(profil.abdeckung, closeTo(48 / 56, 0.02));
    });
  });

  group('Auswertung der Leerlaufdaten', () {
    // Geprueft wird gegen die Demo-Daten aus werkzeuge/demo_daten.py. Deren
    // Waermemodell hat **bekannte** Sollwerte: Die Abkuehlkonstante 0,085 je
    // Minute entspricht einer Zeitkonstante von 11,8 min. Kommt die Auswertung
    // darauf, rechnet sie richtig zurueck — das laesst sich an echten Daten
    // gar nicht pruefen, weil dort niemand die Wahrheit kennt.
    late Ergebnis ergebnis;
    var vorhanden = false;

    setUpAll(() {
      final ordner = Directory('${projektWurzel.path}/store/demo_daten');
      if (!ordner.existsSync()) return;
      final dateien = <String, String>{};
      for (final datei in ordner.listSync().whereType<File>()) {
        final name = datei.uri.pathSegments.last;
        if (name.toLowerCase().endsWith('.csv')) {
          dateien[name] = datei.readAsStringSync();
        }
      }
      if (dateien.isEmpty) return;
      ergebnis = auswerten(dateien);
      vorhanden = true;
    });

    test('Leerlaufdateien werden eingelesen, ohne Sessions zu erzeugen', () {
      if (!vorhanden) return;
      expect(ergebnis.ruhePunkte, greaterThan(1000));
      // Entscheidend: Die Ruhereihe darf die Ladeauswertung nicht anfassen.
      // Jede Session muss weiterhin eine Ladeart aus dem Dateinamen haben.
      expect(ergebnis.auswertung.sessions.every((s) => s.typ > 0), isTrue);
    });

    test('eine Doze-Luecke zerreisst die Abkuehlphase nicht mehr', () {
      // Der Fall, der die Auswertung am Geraet praktisch leer liess: Android
      // unterdrueckt im Doze die Broadcasts, in acht Tagen echter Messung
      // klafften 337 Luecken ueber sieben Minuten. Mit der urspruenglichen
      // Grenze zerfiel fast jede Abkuehlphase in zu kurze Stuecke.
      //
      // Erzeugt wird ein exponentieller Abfall mit bekannter Zeitkonstante,
      // dem in der Mitte zwanzig Minuten fehlen. Beides muss stimmen: dass
      // die Phase ueberhaupt erkannt wird, und dass die Luecke die
      // Zeitkonstante nicht verzerrt — die lange Strecke darf nicht als
      // Stuetzstelle in die Ausgleichsgerade eingehen.
      const tau = 12.0;
      const umgebung = 24.0;
      const start = 42.0;
      final beginn = DateTime(2026, 8, 20, 3);

      Messpunkt bei(double minute) => Messpunkt(
        zeit: beginn.add(Duration(seconds: (minute * 60).round())),
        // Auf ein Zehntel gerundet, wie das Geraet es liefert.
        temp:
            ((umgebung + (start - umgebung) * math.exp(-minute / tau)) * 10)
                .roundToDouble() /
            10,
        strom: -0.3,
        soc: 80,
        typ: 0,
        spannung: 4.0,
        bildschirmAn: false,
      );

      final punkte = <Messpunkt>[
        for (var m = 0.0; m <= 20; m += 2.5) bei(m),
        // Doze: zwanzig Minuten ohne einen einzigen Punkt.
        for (var m = 40.0; m <= 60; m += 2.5) bei(m),
      ];

      final phasen = abkuehlungen(punkte, const []);
      expect(phasen, hasLength(1), reason: 'die Luecke darf nicht trennen');
      expect(phasen.single.tauMin, closeTo(tau, 2.0));
      // Ohne die getrennte Stuetzstellen-Grenze zoege das 20-Minuten-Intervall
      // die Zeitkonstante deutlich nach oben.
      expect(phasen.single.umgebungC, closeTo(umgebung, 2.5));
    });

    test('Dateinamen der Leerlaufreihe werden erkannt', () {
      expect(istRuheDatei('Ruhe_08_2026.csv'), isTrue);
      expect(istRuheDatei('ChargingLog_1_08_2026.csv'), isFalse);
      expect(istRuheDatei('Ruhe_8_2026.csv'), isFalse);
    });

    test('die Zeitkonstante trifft den Sollwert des Modells', () {
      if (!vorhanden) return;
      expect(ergebnis.abkuehlung, isNotEmpty);
      final taus = [for (final a in ergebnis.abkuehlung) a.tauMedianMin];
      final mittel = taus.reduce((a, b) => a + b) / taus.length;
      // Soll: 1 / 0,085 = 11,8 min. Zwei Minuten Toleranz fuer Rauschen,
      // Rundung auf 0,1 Grad und die ungleichmaessige Abtastung.
      expect(mittel, closeTo(11.8, 2.0));
    });

    test('Wärme wird nach Ursache aufgeteilt', () {
      if (!vorhanden) return;
      expect(ergebnis.waerme, hasLength(3));
      final ueber40 = ergebnis.waerme.firstWhere((w) => w.schwelleC == 40);
      // Ladegeraet 1 heizt im Modell am staerksten und ueberschreitet 40 Grad
      // regelmaessig — also muss Laden dort die groesste Ursache sein.
      expect(ueber40.minuten[Waermequelle.laden]!, greaterThan(0));
      expect(
        ueber40.minuten[Waermequelle.laden]!,
        greaterThan(ueber40.minuten[Waermequelle.umgebung]!),
      );
      // Und die Bilanz muss auf einen plausiblen Zeitraum normiert sein.
      expect(ueber40.tage, greaterThan(100));
    });

    test('der Bildschirm drückt den Ladestrom', () {
      if (!vorhanden) return;
      expect(ergebnis.bildschirm, isNotEmpty);
      for (final v in ergebnis.bildschirm) {
        expect(
          v.stromAusA,
          greaterThan(v.stromAnA),
          reason:
              'bei Typ \${v.typ} müsste der Strom ohne Bildschirm höher sein',
        );
      }
    });
  });

  group('Einlesen der Ladeort-Fixe', () {
    // Nur der Parser — die Cluster-Bildung ("Zuhause", "Büro") ist ein
    // eigener Schritt und braucht eigene Tests.
    test('Dateinamen der Standortreihe werden erkannt', () {
      expect(istStandortDatei('Standorte_08_2026.csv'), isTrue);
      expect(istStandortDatei('ChargingLog_1_08_2026.csv'), isFalse);
      expect(istStandortDatei('Ruhe_08_2026.csv'), isFalse);
      expect(istStandortDatei('Standorte_8_2026.csv'), isFalse);
    });

    test('parst eine vollstaendige Zeile', () {
      final punkt = parseStandortZeile(
        '18.11.2025;18:59:11;52.520008;13.404954;18;1',
      );
      expect(punkt, isNotNull);
      expect(punkt!.zeit, DateTime(2025, 11, 18, 18, 59, 11));
      expect(punkt.breite, closeTo(52.520008, 1e-9));
      expect(punkt.laenge, closeTo(13.404954, 1e-9));
      expect(punkt.genauigkeitM, 18);
      expect(punkt.typ, 1);
    });

    test('verwirft Breiten- und Laengengrade ausserhalb der Erdkugel', () {
      // Eine vertauschte Spalte oder ein Schreibfehler soll nicht als echter
      // Ort durchgehen.
      expect(parseStandortZeile('18.11.2025;18:59:11;91.0;13.4;18;1'), isNull);
      expect(parseStandortZeile('18.11.2025;18:59:11;52.5;181.0;18;1'), isNull);
    });

    test('verwirft unvollstaendige oder unlesbare Zeilen', () {
      expect(parseStandortZeile(''), isNull);
      expect(
        parseStandortZeile('18.11.2025;18:59:11;52.5;13.4;18'),
        isNull, // Ladeart fehlt
      );
      expect(
        parseStandortZeile('18.11.2025;18:59:11;keinBreitengrad;13.4;18;1'),
        isNull,
      );
    });

    test('liest nur Standortdateien, sortiert nach Zeit', () {
      final punkte = standortpunkte({
        'Standorte_08_2026.csv':
            '14.08.2026;9:00:00;52.5;13.4;20;1\n'
            '14.08.2026;7:00:00;52.5;13.4;20;1\n',
        'ChargingLog_1_08_2026.csv': '14.08.2026;8:00:00;34,1;0.5;50\n',
      });
      expect(punkte, hasLength(2));
      expect(punkte.first.zeit.hour, 7);
      expect(punkte.last.zeit.hour, 9);
    });

    test('auswerten() liefert die geclusterten Orte im Ergebnis', () {
      final ergebnis = auswerten({
        'Standorte_08_2026.csv':
            '14.08.2026;9:00:00;52.5;13.4;20;1\n'
            '15.08.2026;9:00:00;52.5;13.4;20;1\n',
      });
      expect(ergebnis.hatOrte, isTrue);
      expect(ergebnis.orte, hasLength(1));
      expect(ergebnis.orte.single.anzahlFixe, 2);
    });

    test('ohne Standortdateien bleibt orte leer', () {
      final ergebnis = auswerten({
        'ChargingLog_1_08_2026.csv': '14.08.2026;9:00:00;34,1;0.5;50\n',
      });
      expect(ergebnis.hatOrte, isFalse);
      expect(ergebnis.orte, isEmpty);
    });
  });

  group('Ladeort-Cluster mit adaptivem Radius', () {
    const basisBreite = 52.520008;
    const basisLaenge = 13.404954;
    const mProGrad = 111320.0;

    // Nordost-Versatz in Metern um den Basispunkt — flache Erde, aber auf
    // diesen kurzen Strecken genau genug. Bewusst eine eigene, einfachere
    // Formel als abstandMeter() in standort_clustering.dart: Sonst wuerde der
    // Test dieselbe Rechnung nur gegen sich selbst pruefen.
    ({double breite, double laenge}) versetzt({
      double nordM = 0,
      double ostM = 0,
    }) {
      final breite = basisBreite + nordM / mProGrad;
      final laenge =
          basisLaenge +
          ostM / (mProGrad * math.cos(basisBreite * math.pi / 180));
      return (breite: breite, laenge: laenge);
    }

    Standortpunkt fix(
      DateTime zeit, {
      double nordM = 0,
      double ostM = 0,
      int typ = 1,
    }) {
      final ort = versetzt(nordM: nordM, ostM: ostM);
      return Standortpunkt(
        zeit: zeit,
        breite: ort.breite,
        laenge: ort.laenge,
        genauigkeitM: 20,
        typ: typ,
      );
    }

    final t0 = DateTime(2026, 8, 1, 8);

    test('zwei nahe Fixe ergeben einen Ort', () {
      final orte = ladeorte([
        fix(t0, nordM: 0, ostM: 0),
        fix(t0.add(const Duration(days: 1)), nordM: 10, ostM: -5),
      ]);
      expect(orte, hasLength(1));
      expect(orte.single.anzahlFixe, 2);
    });

    test('zwei weit entfernte Fixe ergeben zwei Orte', () {
      final orte = ladeorte([
        fix(t0, nordM: 0, ostM: 0),
        // 500 m liegen jenseits selbst des grosszuegigen Startradius.
        fix(t0.add(const Duration(days: 1)), nordM: 500, ostM: 0),
      ]);
      expect(orte, hasLength(2));
    });

    test('leere Eingabe ergibt keine Orte', () {
      expect(ladeorte(const []), isEmpty);
    });

    test(
      'der Radius schrumpft mit der Anzahl Fixe, aber nicht unter das Minimum',
      () {
        expect(radiusFuerAnzahl(1), radiusStartM);
        expect(radiusFuerAnzahl(4), closeTo(radiusStartM / 2, 0.01));
        expect(radiusFuerAnzahl(16), closeTo(radiusStartM / 4, 0.01));
        // Sehr viele Fixe duerfen den Radius nicht unter die Untergrenze
        // druecken.
        expect(radiusFuerAnzahl(100000), radiusMinM);
      },
    );

    test('ein spaeterer Fix kann durch den geschrumpften Radius fallen', () {
      // Simuliert genau den Fall, fuer den "adaptiv" gedacht ist: Viele
      // Ladungen am selben Ort verengen den Radius so weit, dass ein Fix, der
      // beim ersten Mal noch gepasst haette, jetzt einen zweiten Ort eroeffnet.
      final punkte = <Standortpunkt>[
        for (var i = 0; i < 9; i++)
          fix(t0.add(Duration(days: i)), nordM: 0, ostM: 0),
        // 100 m entfernt: passt unter den Startradius (150 m), aber nicht
        // mehr unter radiusFuerAnzahl(9) = 50 m.
        fix(t0.add(const Duration(days: 9)), nordM: 100, ostM: 0),
      ];
      expect(radiusFuerAnzahl(9), lessThan(100));
      expect(radiusFuerAnzahl(1), greaterThan(100));

      final orte = ladeorte(punkte);
      expect(orte, hasLength(2));
      expect(orte.first.anzahlFixe, 9);
      expect(orte.last.anzahlFixe, 1);
    });

    test('Schwerpunkt ist der Mittelwert der zugeordneten Fixe', () {
      final orte = ladeorte([
        fix(t0, nordM: -10, ostM: 0),
        fix(t0.add(const Duration(hours: 1)), nordM: 10, ostM: 0),
      ]);
      expect(orte, hasLength(1));
      // Der Mittelwert von -10 m und +10 m liegt wieder auf dem Basispunkt.
      expect(orte.single.breite, closeTo(basisBreite, 1e-7));
    });

    test('erster und letzter Fix umspannen alle zugeordneten Zeitpunkte', () {
      final orte = ladeorte([
        fix(t0.add(const Duration(days: 5))),
        fix(t0),
        fix(t0.add(const Duration(days: 2))),
      ]);
      expect(orte, hasLength(1));
      expect(orte.single.ersterFix, t0);
      expect(orte.single.letzterFix, t0.add(const Duration(days: 5)));
    });

    test('zaehlt die Ladeart je Ort und findet die haeufigste', () {
      final orte = ladeorte([
        fix(t0, typ: 1),
        fix(t0.add(const Duration(days: 1)), typ: 1),
        fix(t0.add(const Duration(days: 2)), typ: 4),
      ]);
      expect(orte, hasLength(1));
      expect(orte.single.ladeartHaeufigkeit, {1: 2, 4: 1});
      expect(orte.single.haeufigsteLadeart, 1);
    });

    test('Fixe ohne Ladeart zaehlen nicht in die Haeufigkeit', () {
      final orte = ladeorte([fix(t0, typ: 0)]);
      expect(orte.single.ladeartHaeufigkeit, isEmpty);
      expect(orte.single.haeufigsteLadeart, 0);
    });
  });

  group('Widerspruch zwischen Ladestand und Strom', () {
    // Der Fall aus den echten Tabletdaten: Der Ladestand steigt von 14 auf
    // 100 %, der mittlere Strom steht bei -3,48 A. Beides zusammen ist
    // unmoeglich — Ursache war eine Einheitenverwechslung um Faktor 1000.
    Kennzahlen mit({required double deltaSoc, required double strom}) =>
        Kennzahlen(
          typ: 1,
          start: DateTime(2026, 8, 23),
          dauerMin: 60,
          nSamples: 120,
          socStart: 14,
          socEnde: 14 + deltaSoc,
          deltaSoc: deltaSoc,
          laderatePctH: deltaSoc,
          stromMittelA: strom,
          leistungMittelW: strom * 4.0,
          leistungSpitzeW: 8,
          leistungGemessen: true,
          spannungMittelV: 4.0,
          tempStart: 29.2,
          tempEnde: 30.5,
          tempMax: 32.4,
          deltaTMax: 3.2,
          zeitBisTmaxMin: 30,
          aufheizrateCMin: 0.06,
          gleichgewichtTemp: 28.9,
          deltaTGleichgewicht: -0.3,
          zeitUeber40Min: 0,
          dauerUnter80Min: 40,
          dauerAb80Min: 20,
          laderateUnter80PctH: 22.9,
          laderateAb80PctH: 3.1,
        );

    test('geladen und gleichzeitig entladen wird erkannt', () {
      expect(
        mit(deltaSoc: 86, strom: -3.48).stromWidersprichtLadestand,
        isTrue,
      );
    });

    test('eine gewöhnliche Ladung ist unauffällig', () {
      expect(mit(deltaSoc: 86, strom: 1.2).stromWidersprichtLadestand, isFalse);
    });

    test('reines Entladen ist kein Widerspruch', () {
      // Ohne Zuwachs am Ladestand darf der Strom negativ sein — das ist der
      // Normalfall im Leerlauf.
      expect(mit(deltaSoc: 0, strom: -0.5).stromWidersprichtLadestand, isFalse);
      expect(
        mit(deltaSoc: -20, strom: -0.5).stromWidersprichtLadestand,
        isFalse,
      );
    });
  });

  group('Bin-Kurven bei duenner Datenlage', () {
    // Der Ausloeser eines Anzeigefehlers: Erreicht kein einziges Bin die
    // noetigen Messpunkte, liefert die Aggregation fuer diese Ladeart gar
    // keine Kurve. Die Oberflaeche darf das nicht mit "kein Ladegeraet
    // ausgewaehlt" verwechseln — siehe _binSerien in dashboard_seite.dart.
    String datei(int punkte) {
      final puffer = StringBuffer()
        ..writeln('----------------Neue_Ladesession----------------');
      for (var i = 0; i < punkte; i++) {
        final t = DateTime(2026, 8, 20, 9).add(Duration(seconds: 30 * i));
        puffer.writeln(
          '${t.day.toString().padLeft(2, '0')}.'
          '${t.month.toString().padLeft(2, '0')}.${t.year};'
          '${t.hour}:${t.minute.toString().padLeft(2, '0')}:'
          '${t.second.toString().padLeft(2, '0')};'
          '30,${i % 10};1.2;${20 + i ~/ 20};4.0;0',
        );
      }
      return puffer.toString();
    }

    test('eine kurze Ladung ergibt noch gar keine Ladekurve', () {
      // 20 Messpunkte reichen fuer eine gueltige Session, aber kein
      // 2-%-Ladestand-Bin kommt auf die noetigen 30 Punkte.
      final ergebnis = auswerten({'ChargingLog_1_08_2026.csv': datei(20)});
      expect(ergebnis.auswertung.kennzahlen, isNotEmpty);
      expect(ergebnis.ladekurve, isEmpty);
      // Die Ladeart ist trotzdem bekannt — daran haengt die Oberflaeche ihre
      // Serien, damit "ausgewaehlt, aber zu duenn" sichtbar bleibt.
      expect(ergebnis.typen, contains(1));
    });

    test('genug Messpunkte je Bin ergeben eine Kurve', () {
      // 20 Punkte je Prozentschritt, also 40 je 2-%-Bin — deutlich ueber der
      // Schwelle von 30.
      final ergebnis = auswerten({'ChargingLog_1_08_2026.csv': datei(400)});
      expect(ergebnis.ladekurve, isNotEmpty);
      expect(ergebnis.ladekurve.first.typ, 1);
    });
  });

  group('Rundlauf: geschriebene Zeilen sind wieder lesbar', () {
    // Genau diese Zeichenketten erzeugt der Kotlin-Schreiber laut
    // CsvSchreiberTest — und genau sie muss der Parser hier zurücklesen. Erst
    // beide Tests zusammen belegen, dass die App Dateien schreibt, die ihre
    // eigene Auswertung (und die am PC) versteht.
    test('Zeile aus dem Bestandsformat', () {
      final p = parseZeile('18.11.2025;18:59:11;34,1;-1.425;14', 1)!;
      expect(p.zeit, DateTime(2025, 11, 18, 18, 59, 11));
      expect(p.temp, closeTo(34.1, 1e-9));
      expect(p.strom, closeTo(-1.425, 1e-9));
      expect(p.soc, 14);
      expect(p.spannung, isNull);
    });

    test('Stunde ohne führende Null', () {
      final p = parseZeile('01.07.2026;1:43:37;36,8;0.871;14', 5)!;
      expect(p.zeit, DateTime(2026, 7, 1, 1, 43, 37));
      expect(p.strom, closeTo(0.871, 1e-9));
    });

    test('Strom ohne angehängte Nullen', () {
      expect(
        parseZeile('18.11.2025;19:02:44;33,6;0.8;15', 1)!.strom,
        closeTo(0.8, 1e-9),
      );
      expect(
        parseZeile('30.06.2026;23:59:48;42,4;-0.05;21', 2)!.strom,
        closeTo(-0.05, 1e-9),
      );
    });

    test('sechste Spalte mit Spannung', () {
      final p = parseZeile('14.08.2026;1:22:03;40,5;0.885;71;4.072', 10)!;
      expect(p.zeit, DateTime(2026, 8, 14, 1, 22, 3));
      expect(p.temp, closeTo(40.5, 1e-9));
      expect(p.strom, closeTo(0.885, 1e-9));
      expect(p.soc, 71);
      expect(p.spannung, closeTo(4.072, 1e-9));
    });

    test('siebte Spalte mit dem Bildschirmzustand', () {
      final an = parseZeile('14.08.2026;1:22:03;40,5;0.885;71;4.072;1', 10)!;
      expect(an.spannung, closeTo(4.072, 1e-9));
      expect(an.bildschirmAn, isTrue);

      final aus = parseZeile('14.08.2026;1:22:33;40,5;0.885;71;4.072;0', 10)!;
      expect(aus.bildschirmAn, isFalse);
    });

    test('fehlender Bildschirmzustand ist unbekannt, nicht "aus"', () {
      // Die Unterscheidung ist wesentlich: Alle Dateien bis August 2026 haben
      // keine siebte Spalte. Würden sie als "Bildschirm aus" gelesen, käme
      // jede Auswertung nach Ursache zum falschen Ergebnis.
      expect(
        parseZeile('14.08.2026;1:22:03;40,5;0.885;71;4.072', 10)!.bildschirmAn,
        isNull,
      );
      expect(
        parseZeile('18.11.2025;18:59:11;34,1;-1.425;14', 1)!.bildschirmAn,
        isNull,
      );
      // Unsinn in der Spalte darf ebenfalls nicht zu "aus" werden.
      expect(
        parseZeile(
          '14.08.2026;1:22:03;40,5;0.885;71;4.072;x',
          10,
        )!.bildschirmAn,
        isNull,
      );
    });

    test('mehr als sieben Spalten werden verworfen', () {
      expect(
        parseZeile('14.08.2026;1:22:03;40,5;0.885;71;4.072;1;9', 10),
        isNull,
      );
    });

    test('eine geschriebene Session wird als Session erkannt', () {
      // So sieht eine vom Schreiber erzeugte Datei aus: Marker, dann Zeilen.
      final inhalt = StringBuffer()
        ..writeln('----------------Neue_Ladesession----------------');
      for (var i = 0; i < 40; i++) {
        final t = DateTime(
          2026,
          8,
          14,
          1,
          22,
          3,
        ).add(Duration(seconds: 30 * i));
        inhalt.writeln(
          '${t.day.toString().padLeft(2, '0')}.'
          '${t.month.toString().padLeft(2, '0')}.${t.year};'
          '${t.hour}:${t.minute.toString().padLeft(2, '0')}:'
          '${t.second.toString().padLeft(2, '0')};'
          '40,${5 + i % 3};${i == 0 ? '-0.5' : '0.885'};${71 + i ~/ 8};4.072',
        );
      }

      final ergebnis = auswerten({
        'ChargingLog_10_08_2026.csv': inhalt.toString(),
      });
      final k = ergebnis.auswertung.kennzahlen.single;
      expect(k.typ, 10);
      expect(k.nSamples, 39); // führender Entladepunkt abgeschnitten
      expect(
        k.leistungGemessen,
        isTrue,
        reason: 'mit Spannung in jeder Zeile muss die Leistung gemessen sein',
      );
      expect(k.spannungMittelV, closeTo(4.072, 1e-9));
    });
  });

  group('Statistik-Bausteine', () {
    test('Quantil interpoliert linear wie NumPy/pandas', () {
      final werte = [1.0, 2.0, 3.0, 4.0];
      expect(quantilSortiert(werte, 0.5), closeTo(2.5, 1e-12));
      expect(quantilSortiert(werte, 0.25), closeTo(1.75, 1e-12));
      expect(quantilSortiert(werte, 0.75), closeTo(3.25, 1e-12));
    });

    test('Runden geht bei .5 zur geraden Zahl (wie NumPy)', () {
      // Darts eigenes round() wuerde hier 35 bzw. 37 liefern und die Werte
      // damit in den falschen Temperatur-Bin einsortieren.
      expect(rundeHalbZuGerade(34.5), 34);
      expect(rundeHalbZuGerade(35.5), 36);
      expect(rundeHalbZuGerade(36.5), 36);
      expect(rundeHalbZuGerade(34.4), 34);
      expect(rundeHalbZuGerade(34.6), 35);
    });

    test('Steigung der Ausgleichsgeraden', () {
      // y = 3 + 2x, exakt
      final steigung = steigungKleinsteQuadrate([0, 1, 2, 3], [3, 5, 7, 9]);
      expect(steigung, closeTo(2.0, 1e-12));
    });

    test('Median ignoriert NaN wie pandas', () {
      expect(median([1.0, double.nan, 3.0]), closeTo(2.0, 1e-12));
    });
  });

  group('Golden-Test gegen die Python-Auswertung', () {
    late Ergebnis ergebnis;
    late List<GoldenZeile> golden;

    setUpAll(() {
      final dateien = <String, String>{};
      for (final datei in projektWurzel.listSync().whereType<File>()) {
        final name = datei.uri.pathSegments.last;
        if (name.startsWith('ChargingLog_') && name.endsWith('.csv')) {
          dateien[name] = datei.readAsStringSync();
        }
      }
      expect(
        dateien,
        isNotEmpty,
        reason: 'Keine ChargingLog-CSVs im Projektordner gefunden',
      );
      ergebnis = auswerten(dateien);

      final ordner = neuesteAuswertung();
      expect(
        ordner,
        isNotNull,
        reason:
            'Keine Referenzauswertung gefunden — bitte zuerst '
            '"python auswertung.py" ausfuehren',
      );
      final zeilen = File(
        '${ordner!.path}/session_kennzahlen.csv',
      ).readAsLinesSync();
      final kopf = zeilen.first.split(';');
      golden = [
        for (final zeile in zeilen.skip(1))
          if (zeile.trim().isNotEmpty)
            GoldenZeile.ausSpalten(_nachSpalten(kopf, zeile)),
      ];
    });

    test('gleiche Anzahl gueltiger Sessions', () {
      expect(ergebnis.auswertung.kennzahlen.length, golden.length);
    });

    test('jede Session hat dieselben Kennzahlen', () {
      // Nach Startzeit sortieren, damit der Vergleich nicht von der internen
      // Durchnummerierung der Sessions abhaengt.
      final dart = List<Kennzahlen>.from(ergebnis.auswertung.kennzahlen)
        ..sort((a, b) => a.start.compareTo(b.start));
      final py = List<GoldenZeile>.from(golden)
        ..sort((a, b) => a.start.compareTo(b.start));

      expect(dart.length, py.length);

      for (var i = 0; i < dart.length; i++) {
        final d = dart[i];
        final p = py[i];
        final wo = 'Session ${i + 1} (Start ${p.start})';

        expect(d.typ, p.typ, reason: '$wo: Ladeart');
        expect(d.start, p.start, reason: '$wo: Startzeit');
        expect(d.nSamples, p.nSamples, reason: '$wo: Anzahl Messpunkte');
        expect(d.dauerMin, closeTo(p.dauerMin, toleranz), reason: '$wo: Dauer');
        expect(
          d.socStart,
          closeTo(p.socStart, toleranz),
          reason: '$wo: SoC-Start',
        );
        expect(
          d.socEnde,
          closeTo(p.socEnde, toleranz),
          reason: '$wo: SoC-Ende',
        );
        expect(
          d.laderatePctH,
          closeTo(p.laderatePctH, toleranz),
          reason: '$wo: Laderate',
        );
        expect(
          d.stromMittelA,
          closeTo(p.stromMittelA, toleranz),
          reason: '$wo: mittlerer Strom',
        );
        expect(
          d.leistungMittelW,
          closeTo(p.leistungMittelW, toleranz),
          reason: '$wo: mittlere Leistung',
        );
        expect(
          d.leistungSpitzeW,
          closeTo(p.leistungSpitzeW, toleranz),
          reason: '$wo: Spitzenleistung',
        );
        expect(
          d.leistungGemessen,
          p.leistungGemessen,
          reason: '$wo: Leistung gemessen oder geschätzt',
        );
        if (p.spannungMittelV == null) {
          expect(d.spannungMittelV, isNull, reason: '$wo: mittlere Spannung');
        } else {
          expect(
            d.spannungMittelV,
            closeTo(p.spannungMittelV!, toleranz),
            reason: '$wo: mittlere Spannung',
          );
        }
        expect(
          d.tempStart,
          closeTo(p.tempStart, toleranz),
          reason: '$wo: Starttemperatur',
        );
        expect(
          d.tempEnde,
          closeTo(p.tempEnde, toleranz),
          reason: '$wo: Endtemperatur',
        );
        expect(d.tempMax, closeTo(p.tempMax, toleranz), reason: '$wo: T max');
        expect(
          d.deltaTMax,
          closeTo(p.deltaTMax, toleranz),
          reason: '$wo: Delta-T max',
        );
        expect(
          d.zeitBisTmaxMin,
          closeTo(p.zeitBisTmaxMin, toleranz),
          reason: '$wo: Zeit bis T max',
        );
        expect(
          d.zeitUeber40Min,
          closeTo(p.zeitUeber40Min, toleranz),
          reason: '$wo: Zeit ueber 40 Grad',
        );
        expect(
          d.dauerUnter80Min,
          closeTo(p.dauerUnter80Min, toleranz),
          reason: '$wo: Dauer unter 80 %',
        );
        expect(
          d.dauerAb80Min,
          closeTo(p.dauerAb80Min, toleranz),
          reason: '$wo: Dauer ab 80 %',
        );
        for (final (name, dart, python) in [
          ('Laderate unter 80 %', d.laderateUnter80PctH, p.laderateUnter80PctH),
          ('Laderate ab 80 %', d.laderateAb80PctH, p.laderateAb80PctH),
        ]) {
          if (python == null) {
            expect(dart, isNull, reason: '$wo: $name');
          } else {
            expect(dart, closeTo(python, toleranz), reason: '$wo: $name');
          }
        }

        if (p.aufheizrate == null) {
          expect(d.aufheizrateCMin, isNull, reason: '$wo: Aufheizrate');
        } else {
          expect(
            d.aufheizrateCMin,
            closeTo(p.aufheizrate!, toleranz),
            reason: '$wo: Aufheizrate',
          );
        }

        if (p.gleichgewicht == null) {
          expect(d.gleichgewichtTemp, isNull, reason: '$wo: Plateau');
        } else {
          expect(
            d.gleichgewichtTemp,
            closeTo(p.gleichgewicht!, toleranz),
            reason: '$wo: Plateau',
          );
        }
      }
    });

    test('Aggregate je Ladeart stimmen mit der Referenz ueberein', () {
      for (final aggregat in ergebnis.aggregate) {
        final passend = golden.where((g) => g.typ == aggregat.typ).toList();
        expect(
          aggregat.sessions,
          passend.length,
          reason: 'Ladeart ${aggregat.typ}: Session-Anzahl',
        );
        final erwartet = median(passend.map((g) => g.deltaTMax));
        expect(
          aggregat.deltaTMax,
          closeTo(erwartet, toleranz),
          reason: 'Ladeart ${aggregat.typ}: Median Delta-T max',
        );
      }
    });

    test('Kurven brechen ab, sobald zu wenige Sessions beitragen', () {
      for (final kurve in ergebnis.kurven) {
        for (final punkt in kurve.punkte) {
          expect(
            punkt.n,
            greaterThanOrEqualTo(8),
            reason: 'Ladeart ${kurve.typ}, Minute ${punkt.minute}',
          );
        }
      }
    });
  });
}
