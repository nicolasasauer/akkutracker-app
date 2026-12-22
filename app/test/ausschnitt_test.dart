import 'package:akku_auswertung/model/ausschnitt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const voll = Bereich(0, 1440);

  group('Ausschnitt', () {
    test('ganz zeigt alles', () {
      expect(const Ausschnitt.ganz().sichtbar(voll), voll);
      expect(const Ausschnitt.ganz().gezoomt, isFalse);
    });

    test('Zoom haelt den Fokuspunkt an seiner Stelle', () {
      final a = const Ausschnitt.ganz().zoom(4, 720, voll, minSpanne: 10);
      final s = a.sichtbar(voll);
      expect(s.spanne, closeTo(360, 1e-9));
      // 720 lag in der Mitte und liegt dort weiter.
      expect(s.anteilVon(720), closeTo(0.5, 1e-9));

      final b = a.zoom(2, 600, voll, minSpanne: 10).sichtbar(voll);
      expect(b.spanne, closeTo(180, 1e-9));
      expect(b.anteilVon(600), closeTo(s.anteilVon(600), 1e-9));
    });

    test('Zoom am Rand bleibt im Bereich', () {
      final s = const Ausschnitt.ganz()
          .zoom(10, 0, voll, minSpanne: 10)
          .sichtbar(voll);
      expect(s.von, 0);
      expect(s.spanne, closeTo(144, 1e-9));
    });

    test('nicht kleiner als die Mindestspanne', () {
      final s = const Ausschnitt.ganz()
          .zoom(1000, 300, voll, minSpanne: 10)
          .sichtbar(voll);
      expect(s.spanne, closeTo(10, 1e-9));
    });

    test('ganz herauszoomen fuehrt zurueck auf ganz', () {
      final a = const Ausschnitt.ganz()
          .zoom(4, 300, voll, minSpanne: 10)
          .zoom(0.1, 300, voll, minSpanne: 10);
      expect(a.gezoomt, isFalse);
    });

    test('Schieben bleibt an den Raendern stehen', () {
      final a = Ausschnitt.um(100, 60, voll);
      expect(a.sichtbar(voll), const Bereich(70, 130));
      expect(a.schieben(30, voll).sichtbar(voll), const Bereich(100, 160));
      expect(a.schieben(-500, voll).sichtbar(voll), const Bereich(0, 60));
      expect(a.schieben(5000, voll).sichtbar(voll), const Bereich(1380, 1440));
      // Nicht gezoomt gibt es nichts zu verschieben.
      expect(const Ausschnitt.ganz().schieben(10, voll).gezoomt, isFalse);
    });

    test('am Ende angeheftet gleitet mit, anderswo bleibt er stehen', () {
      // Laufende Ladung: Zehn Minuten am Ende, dann kommen Punkte dazu.
      final ende = Ausschnitt.letzte(10);
      expect(ende.sichtbar(const Bereich(0, 30)), const Bereich(20, 30));
      expect(ende.sichtbar(const Bereich(0, 45)), const Bereich(35, 45));

      // Bis ans Ende geschoben heftet sich der Ausschnitt an.
      final geschoben = Ausschnitt.um(
        5,
        10,
        const Bereich(0, 30),
      ).schieben(100, const Bereich(0, 30));
      expect(geschoben.folgt, isTrue);
      expect(geschoben.sichtbar(const Bereich(0, 40)), const Bereich(30, 40));

      // Mitten drin bleibt er stehen.
      final mitte = Ausschnitt.um(10, 10, const Bereich(0, 30));
      expect(mitte.folgt, isFalse);
      expect(mitte.sichtbar(const Bereich(0, 45)), const Bereich(5, 15));
    });

    test('Ausschnitt laenger als die Daten zeigt alles', () {
      final a = Ausschnitt.letzte(30);
      expect(a.sichtbar(const Bereich(0, 12)), const Bereich(0, 12));
    });
  });

  group('naechsterIndex', () {
    const xs = [0.0, 0.5, 1.0, 1.5, 10.0];
    test('findet den naechsten Punkt', () {
      expect(naechsterIndex(xs, 0.6, 1), 1);
      expect(naechsterIndex(xs, 1.3, 1), 3);
      expect(naechsterIndex(xs, -0.2, 1), 0);
      expect(naechsterIndex(xs, 11, 2), 4);
    });
    test('ueber eine Luecke hinweg kein Wert', () {
      expect(naechsterIndex(xs, 5.5, 2), isNull);
      expect(naechsterIndex(const [], 1, 1), isNull);
    });
  });
}
