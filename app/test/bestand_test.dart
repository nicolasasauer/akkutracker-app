import 'dart:io';

import 'package:akku_auswertung/analyse/auswerten.dart';
import 'package:akku_auswertung/analyse/pipeline.dart';
import 'package:akku_auswertung/model/bestand.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/model/standort.dart';
import 'package:flutter_test/flutter_test.dart';

/// Der Bestand ist der gemeinsame Weg von Datenbank und CSV in die
/// Auswertung. Diese Tests sichern, dass beide Wege dieselben Zahlen liefern
/// und die neuen Ansichten (Tagesverlauf, Zeitraum) das Richtige auswaehlen.
void main() {
  Messpunkt punkt(
    DateTime zeit,
    double temp, {
    double strom = 1,
    int typ = 0,
  }) => Messpunkt(zeit: zeit, temp: temp, strom: strom, soc: 50, typ: typ);

  group('Bestand', () {
    final tag = DateTime(2026, 11, 30);
    final ladung = Session(
      typ: 2,
      id: 7,
      tMin: const [],
      punkte: [
        for (var i = 0; i < 10; i++)
          punkt(
            tag.add(Duration(hours: 22, minutes: 50, seconds: 30 * i)),
            30 + i * 0.1,
            typ: 2,
          ),
        // Ueber Mitternacht
        punkt(DateTime(2026, 12, 1, 0, 1), 31, typ: 2),
      ],
    );
    final ruhe = [
      punkt(tag.add(const Duration(hours: 8)), 28),
      punkt(tag.add(const Duration(hours: 12)), 36),
      punkt(DateTime(2026, 12, 1, 9), 27),
    ];
    final bestand = Bestand(
      ladungen: [ladung],
      ruhe: ruhe,
      orte: [
        Standortpunkt(
          zeit: tag,
          breite: 50,
          laenge: 8,
          genauigkeitM: 10,
          typ: 2,
        ),
      ],
    );

    test('Tag mischt Leerlauf und Ladung zeitlich sortiert', () {
      final punkte = bestand.tag(tag);
      expect(punkte.length, 12);
      expect(punkte.first.laedt, isFalse);
      expect(punkte.last.laedt, isTrue);
      expect(punkte.last.ladungId, 7);
      expect(punkte.last.typ, 2);
      for (var i = 1; i < punkte.length; i++) {
        expect(
          punkte[i].punkt.zeit.isBefore(punkte[i - 1].punkt.zeit),
          isFalse,
        );
      }
    });

    test('Eine Ladung ueber Mitternacht erscheint an beiden Tagen', () {
      final folgetag = bestand.tag(DateTime(2026, 12, 1));
      expect(folgetag.where((p) => p.laedt).length, 1);
      expect(folgetag.where((p) => !p.laedt).length, 1);
    });

    test('ab() filtert Ladungen nach ihrem Beginn', () {
      final spaeter = bestand.ab(DateTime(2026, 11, 30, 23));
      expect(spaeter.ladungen, isEmpty);
      expect(spaeter.ruhe.length, 1);
      expect(spaeter.orte, isEmpty);
      expect(identical(bestand.ab(null), bestand), isTrue);
    });

    test('zeitraum umfasst alle Punkte', () {
      final (von, bis) = bestand.zeitraum!;
      expect(von, tag.add(const Duration(hours: 8)));
      expect(bis, DateTime(2026, 12, 1, 9));
    });
  });

  test('Die Datenbank-Kennung uebersteht das Bereinigen', () {
    final t0 = DateTime(2026, 8, 1, 10);
    final roh = Session(
      typ: 1,
      id: 42,
      tMin: const [],
      punkte: [
        punkt(t0, 30, strom: -0.5, typ: 1), // fuehrender Entladepunkt
        for (var i = 1; i < 12; i++)
          punkt(t0.add(Duration(seconds: 30 * i)), 30, typ: 1),
        // Luecke von 30 min: zweite Session
        for (var i = 0; i < 12; i++)
          punkt(t0.add(Duration(minutes: 40, seconds: 30 * i)), 31, typ: 1),
      ],
    );
    final bereinigt = bereinigeSessions([roh]);
    expect(bereinigt.length, 2);
    expect(bereinigt.every((s) => s.id == 42), isTrue);
  });

  test(
    'Reihenfolge wie aus der Datenbank (nach Beginn) aendert keine Kennzahl',
    () {
      final wurzel = Directory('..');
      final dateien = {
        for (final f in wurzel.listSync().whereType<File>())
          if (f.uri.pathSegments.last.startsWith('ChargingLog_'))
            f.uri.pathSegments.last: f.readAsStringSync(),
      };
      if (dateien.isEmpty) {
        markTestSkipped('Keine CSV-Dateien im Projektordner');
        return;
      }
      final csv = bestandAusDateien(dateien);
      final wieDb = Bestand(
        ladungen: [
          for (var i = 0; i < csv.ladungen.length; i++)
            Session(
              typ: csv.ladungen[i].typ,
              punkte: csv.ladungen[i].punkte,
              tMin: const [],
              id: i + 1,
            ),
        ]..sort((a, b) => a.punkte.first.zeit.compareTo(b.punkte.first.zeit)),
        ruhe: csv.ruhe,
        orte: csv.orte,
      );

      List<String> schluessel(Ergebnis e) => [
        for (final k in e.auswertung.kennzahlen)
          '${k.typ}|${k.dauerMin.toStringAsFixed(3)}|'
              '${k.deltaTMax.toStringAsFixed(3)}|${k.laderatePctH.toStringAsFixed(3)}',
      ]..sort();

      final a = auswertenBestand(csv);
      final b = auswertenBestand(wieDb);
      expect(b.auswertung.kennzahlen.length, a.auswertung.kennzahlen.length);
      expect(schluessel(b), schluessel(a));
    },
  );
}
