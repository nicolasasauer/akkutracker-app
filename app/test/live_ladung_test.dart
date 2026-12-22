import 'package:akku_auswertung/analyse/aggregation.dart';
import 'package:akku_auswertung/analyse/live_ladung.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kennzahlen des Ladedashboards aus Sekundenwerten.
void main() {
  final t0 = DateTime(2026, 12, 19, 20);

  /// [sekunden] Punkte im Sekundentakt; Temperatur, Ladestand und Strom als
  /// Funktion der Sekunde.
  List<Messpunkt> reihe(
    int sekunden, {
    double Function(int s)? temp,
    double Function(int s)? soc,
    double strom = 2,
    double? spannung = 4,
  }) => [
    for (var s = 0; s < sekunden; s++)
      Messpunkt(
        zeit: t0.add(Duration(seconds: s)),
        temp: temp?.call(s) ?? 30,
        strom: strom,
        soc: soc?.call(s) ?? 50,
        spannung: spannung,
        typ: 1,
      ),
  ];

  test('zu wenig Punkte ergeben keine Kennzahlen', () {
    expect(liveKennzahlen(reihe(1)), isNull);
  });

  test('Energie ist das Integral von U·I', () {
    // 2 A · 4 V = 8 W, eine Stunde lang = 8 Wh
    final k = liveKennzahlen(reihe(3601))!;
    expect(k.energieWh, closeTo(8, 0.01));
    expect(k.leistungGemessen, isTrue);
    expect(k.leistungW, closeTo(8, 1e-9));
  });

  test('ohne Spannung wird mit Nennspannung geschaetzt', () {
    final k = liveKennzahlen(reihe(3601, spannung: null))!;
    expect(k.leistungGemessen, isFalse);
    expect(k.energieWh, closeTo(2 * nennspannungV, 0.01));
  });

  test('Luecken ueber zwei Minuten zaehlen nicht zur Energie', () {
    final a = reihe(61);
    final b = [
      for (final p in reihe(61))
        Messpunkt(
          zeit: p.zeit.add(const Duration(hours: 1)),
          temp: p.temp,
          strom: p.strom,
          soc: p.soc,
          spannung: p.spannung,
          typ: 1,
        ),
    ];
    final k = liveKennzahlen([...a, ...b])!;
    // je 60 s · 8 W, die Stunde dazwischen nicht
    expect(k.energieWh, closeTo(2 * 60 * 8 / 3600, 1e-6));
  });

  test('Aufheizrate aus der Ausgleichsgeraden der letzten fuenf Minuten', () {
    // 0,6 °C pro Minute, in 0,1-Grad-Stufen quantisiert
    final p = reihe(600, temp: (s) => 30 + ((s / 60 * 0.6) * 10).floor() / 10);
    expect(aufheizrate(p), closeTo(0.6, 0.05));
  });

  test('Aufheizrate braucht mindestens eine Minute', () {
    expect(aufheizrate(reihe(30)), isNull);
  });

  test('Laderate zwischen Wechseln des Ladestands, nicht ab Fensteranfang', () {
    // alle 36 s ein Prozent = 100 %/h, erster Wechsel nach 30 s
    final p = reihe(600, soc: (s) => 50 + ((s + 6) ~/ 36).toDouble());
    expect(laderate(p), closeTo(100, 1));
  });

  test('Restzeit bis 80 % aus der Laderate', () {
    final p = reihe(600, soc: (s) => 50 + ((s + 6) ~/ 36).toDouble());
    final k = liveKennzahlen(p)!;
    final rest = k.restzeitBis(80)!;
    // von ~66 % bis 80 % bei 100 %/h ≈ 8,4 min
    expect(rest.inSeconds, closeTo((80 - k.socAktuell) / 100 * 3600, 30));
    expect(k.restzeitBis(k.socAktuell), isNull);
  });

  test('Abstand zur typischen Kurve zur selben Minute', () {
    final p = reihe(301, temp: (s) => 30 + s / 100);
    final k = liveKennzahlen(p)!; // 5 min, ΔT ≈ 3
    const kurve = Kurve(
      typ: 1,
      punkte: [
        Kurvenpunkt(
          minute: 5,
          deltaTMed: 2,
          deltaTQ25: 1,
          deltaTQ75: 3,
          stromMed: 1,
          deltaSocMed: 5,
          n: 10,
        ),
      ],
    );
    expect(abstandZurTypischen(k, kurve), closeTo(k.deltaT - 2, 1e-9));
    expect(abstandZurTypischen(k, null), isNull);
  });

  test('Ausduennen mittelt je Zeitscheibe', () {
    final p = reihe(1000, temp: (s) => s.isEven ? 30 : 32);
    final d = ausduennen(p, maximal: 100);
    expect(d.length, lessThanOrEqualTo(100));
    expect(d.every((x) => (x.temp - 31).abs() < 0.2), isTrue);
    expect(ausduennen(p.sublist(0, 50)).length, 50);
  });
}
