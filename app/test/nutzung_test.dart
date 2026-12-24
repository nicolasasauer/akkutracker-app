import 'package:akku_auswertung/analyse/nutzung.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/ui/gestaltung.dart';
import 'package:akku_auswertung/ui/hebel_karte.dart';
import 'package:akku_auswertung/ui/monats_karte.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Baut einen Zeitstrahl aus Leerlauf und Ladungen.
class _Strahl {
  DateTime zeit;
  double soc;
  final ruhe = <Messpunkt>[];
  final ladungen = <Session>[];

  _Strahl(this.zeit, this.soc);

  Messpunkt _punkt(double temp, int typ) => Messpunkt(
    zeit: zeit,
    temp: temp,
    strom: typ > 0 ? 1.5 : -0.3,
    soc: soc,
    typ: typ,
    bildschirmAn: false,
  );

  void entladen(
    double ziel, {
    double stunden = 10,
    double temp = 25,
    int taktMin = 5,
  }) {
    final n = (stunden * 60 / taktMin).round();
    final schritt = (ziel - soc) / n;
    for (var i = 0; i < n; i++) {
      zeit = zeit.add(Duration(minutes: taktMin));
      soc = i == n - 1 ? ziel : soc + schritt;
      ruhe.add(_punkt(temp, 0));
    }
  }

  void laden(double ziel, {double stunden = 2, double temp = 30, int typ = 1}) {
    final n = (stunden * 60).round();
    final schritt = (ziel - soc) / n;
    final punkte = <Messpunkt>[];
    for (var i = 0; i < n; i++) {
      zeit = zeit.add(const Duration(minutes: 1));
      soc = i == n - 1 ? ziel : soc + schritt;
      punkte.add(_punkt(temp, typ));
    }
    ladungen.add(
      Session(
        typ: typ,
        punkte: punkte,
        tMin: [for (var i = 0; i < n; i++) i.toDouble()],
      ),
    );
  }

  void pause(Duration d) => zeit = zeit.add(d);

  Nutzungsprofil get profil => nutzungsprofil(ruhe, ladungen, const [])!;
}

void main() {
  group('Umschlag', () {
    test('zaehlt ueber Kalendertage, auch wenn der Leerlauf fehlt', () {
      // Taeglich 50 Prozentpunkte, aufgezeichnet nur beim Laden.
      final s = _Strahl(DateTime(2026, 3), 80);
      for (var tag = 0; tag < 60; tag++) {
        s.pause(const Duration(hours: 22));
        s.soc = 30;
        s.laden(80);
      }
      expect(s.profil.tage, closeTo(59, 1));
      expect(s.profil.vollladungenProJahr, closeTo(182, 6));
    });

    test('eine lange Pause zaehlt nicht als Zeit ohne Laden', () {
      final s = _Strahl(DateTime(2026, 3), 80);
      for (var tag = 0; tag < 40; tag++) {
        if (tag == 20) s.pause(const Duration(days: 35));
        s.entladen(30, stunden: 22);
        s.laden(80);
      }
      expect(s.profil.tage, closeTo(40, 1));
      expect(s.profil.vollladungenProJahr, closeTo(182, 8));
    });

    test('Zittern der Anzeige ist keine Ladung', () {
      final s = _Strahl(DateTime(2026, 3), 60);
      for (var i = 0; i < 30; i++) {
        s.entladen(s.soc - 2, stunden: 1);
        s.entladen(s.soc + 1, stunden: 1);
      }
      expect(s.profil.vollladungen, 0);
    });

    test('eine nicht aufgezeichnete Ladung zaehlt trotzdem', () {
      final s = _Strahl(DateTime(2026, 3), 80)..entladen(30, stunden: 20);
      s
        ..pause(const Duration(hours: 5))
        ..soc = 90
        ..entladen(40, stunden: 20);
      expect(s.profil.vollladungen, closeTo(0.6, 0.02));
    });
  });

  test('jede Entladung zaehlt, nicht nur eine unter dem letzten Tief', () {
    final s = _Strahl(DateTime(2026, 3), 60)..entladen(20);
    for (final (hoch, tief) in [(80.0, 50.0), (90.0, 8.0), (85.0, 60.0)]) {
      s
        ..laden(hoch)
        ..entladen(tief);
    }
    s.laden(95);
    final p = s.profil;
    expect([for (final e in p.entladungen) e.bis.round()], [20, 50, 8, 60]);
    expect([for (final e in p.entladungen) e.tiefe.round()], [40, 30, 82, 25]);
    expect(
      [for (final g in tiefstandSchwellen) p.entladungenUnter(g)],
      [1, 1, 0],
    );
  });

  group('Luecken im Leerlauf', () {
    test('kurze werden anteilig auf die Ladestaende verteilt', () {
      // Zwei Punkte je drei Stunden, gleichmaessig von 100 auf 0 %.
      final s = _Strahl(DateTime(2026, 3), 100)
        ..entladen(0, stunden: 60, taktMin: 180);
      expect(s.profil.abdeckung, closeTo(1, 0.01));
      expect(s.profil.anteilHoherLadestand, closeTo(0.2, 0.06));
      expect(s.profil.anteilNiedrigerLadestand, closeTo(0.2, 0.06));
    });

    test('lange bleiben draussen', () {
      final s = _Strahl(DateTime(2026, 3), 60)..entladen(50, stunden: 24);
      s
        ..pause(const Duration(hours: 6))
        ..entladen(40, stunden: 24);
      expect(s.profil.erfassteStunden, closeTo(48, 0.3));
    });

    test('nach dem Laden gilt die Temperatur danach', () {
      final s = _Strahl(DateTime(2026, 3), 50);
      for (var i = 0; i < 10; i++) {
        s
          ..laden(80, temp: 40, stunden: 1)
          ..entladen(50, stunden: 3, taktMin: 180, temp: 25);
      }
      // Eine Stunde 40, drei Stunden 25 Grad.
      expect(s.profil.mittlereTemperaturC, closeTo(28.75, 0.3));
    });
  });

  test('Monate: Rate je Woche, angeschnittene Monate fehlen', () {
    final s = _Strahl(DateTime(2026, 2, 26), 80);
    while (s.zeit.isBefore(DateTime(2026, 5, 3))) {
      s
        ..entladen(s.zeit.month == 4 ? 10 : 40, stunden: 22)
        ..laden(80);
    }
    final monate = s.profil.monate;
    expect([for (final m in monate) m.monat.month], [3, 4]);
    expect(monate.first.vollladungenProWoche, closeTo(2.8, 0.2));
    expect(monate.first.tiefAnteil, 0);
    expect(monate.last.tiefAnteil, greaterThan(0.9));
  });

  group('Hebel', () {
    _Strahl tage(void Function(_Strahl s, int tag) tag) {
      final s = _Strahl(DateTime(2026, 3), 70);
      for (var i = 0; i < 20; i++) {
        tag(s, i);
      }
      return s;
    }

    test('nichts Auffaelliges ergibt keinen', () {
      final s = tage(
        (s, _) => s
          ..entladen(40, stunden: 22, temp: 24)
          ..laden(70),
      );
      expect(s.profil.groessterHebel, isNull);
    });

    test('die schlechteste Einordnung gewinnt', () {
      // Laden etwas zu warm (erhoeht), aber fast immer voll (unguenstig).
      final s = tage(
        (s, _) => s
          ..entladen(85, stunden: 22, temp: 24)
          ..laden(100, temp: 37),
      );
      expect(s.profil.laedtWarm, isTrue);
      expect(s.profil.groessterHebel, Hebel.hoherLadestand);
    });

    testWidgets('Karte nennt die meisten warmen Stunden, nicht das waermste', (
      t,
    ) async {
      // Pad 9 ist das waermste, kommt aber selten vor. Pad 7 laedt nur jedes
      // zweite Mal warm und sammelt trotzdem die meisten warmen Stunden.
      final s = _Strahl(DateTime(2026, 3), 70);
      for (var i = 0; i < 40; i++) {
        final typ = i % 10 == 0 ? 9 : (i % 5 == 1 ? 3 : 7);
        final warm = typ == 9 || typ == 7 && i.isOdd;
        s
          ..entladen(40, stunden: 22, temp: 24)
          ..laden(70, temp: warm ? 41 : 30, typ: typ);
      }
      final w = s.profil.ladewaerme;
      expect(w.first.typ, 7);
      expect(w.firstWhere((l) => l.typ == 9).warmAnteil, 1);
      await t.pumpWidget(
        MaterialApp(
          theme: themeBauen(Brightness.light, akzentfarben.values.first),
          home: Scaffold(
            body: HebelKarte(profil: s.profil, name: (typ) => 'Pad $typ'),
          ),
        ),
      );
      expect(find.text('Kühler laden'), findsOneWidget);
      expect(find.textContaining('kommen von „Pad 7“'), findsOneWidget);
      expect(
        find.textContaining('Am kühlsten lädst du mit „Pad 3“ (0\u00a0%).'),
        findsOneWidget,
      );
      expect(find.textContaining('Pad 9'), findsNothing);
    });
  });

  testWidgets('Monatskarte schaltet zwischen den Groessen um', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: themeBauen(Brightness.light, akzentfarben.values.first),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MonatsKarte(
              monate: [
                for (var m = 1; m <= 4; m++)
                  Nutzungsmonat(
                    monat: DateTime(2026, m),
                    tage: 30,
                    vollladungen: 20,
                    tempMaxC: null,
                    tiefAnteil: 0.4,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Vollladungen je Woche'), findsOneWidget);
    await t.tap(find.text('Tiefstände'));
    await t.pumpAndSettle();
    expect(find.text('Entladungen, die unter 20 % endeten'), findsOneWidget);
    await t.tap(find.text('Wärme'));
    await t.pumpAndSettle();
    expect(find.text('Noch zu wenig Daten.'), findsOneWidget);
  });
}
