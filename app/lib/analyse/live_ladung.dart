/// Kennzahlen der laufenden Ladung aus den Sekundenwerten.
///
/// Die Auswertung rechnet mit den 30-Sekunden-Punkten aus der Datenbank und
/// braucht dafuer mindestens fuenf Minuten. Das Ladedashboard soll ab der
/// ersten Sekunde etwas zeigen; dafuer liefert der Dienst Sekundenwerte aus
/// dem Arbeitsspeicher (`Feinpuffer.kt`). Hier stehen die Groessen, die sich
/// daraus sofort ablesen lassen — bewusst getrennt von `pipeline.dart`, damit
/// der Golden-Test davon unberuehrt bleibt.
library;

import 'dart:math' as math;

import '../model/messpunkt.dart';
import 'aggregation.dart';
import 'statistik.dart';

/// Ohne gemessene Spannung wird die Leistung mit derselben Nennspannung
/// geschaetzt wie in der Auswertung.
const double nennspannungV = 3.85;

class LiveKennzahlen {
  final Duration dauer;
  final double tempStart;
  final double tempAktuell;
  final double tempMax;
  final double socStart;
  final double socAktuell;

  /// Ladestand pro Stunde ueber die letzten zehn Minuten, `null` solange der
  /// Ladestand sich darin noch nicht zweimal geaendert hat.
  final double? laderatePctH;

  /// Temperaturanstieg der letzten fuenf Minuten in °C/min (Ausgleichsgerade).
  final double? aufheizrateCMin;

  /// Eingeladene Energie in Wh, Integral ueber U·I.
  final double energieWh;

  /// Ob [energieWh] und [leistungW] auf gemessener Spannung beruhen.
  final bool leistungGemessen;

  /// Leistung, gemittelt ueber die letzten zehn Sekunden — einzelne Werte
  /// rauschen zu stark, um sie gross anzuzeigen.
  final double? leistungW;

  const LiveKennzahlen({
    required this.dauer,
    required this.tempStart,
    required this.tempAktuell,
    required this.tempMax,
    required this.socStart,
    required this.socAktuell,
    required this.laderatePctH,
    required this.aufheizrateCMin,
    required this.energieWh,
    required this.leistungGemessen,
    required this.leistungW,
  });

  double get deltaT => tempAktuell - tempStart;
  double get deltaTMax => tempMax - tempStart;
  double get geladenProzent => socAktuell - socStart;

  /// Restzeit bis [ziel] Prozent bei der derzeitigen Laderate.
  ///
  /// Grob: Oberhalb von etwa 80 % wird langsamer geladen, die Schaetzung bis
  /// 100 % faellt deshalb zu kurz aus. Das Dashboard schreibt das dazu.
  Duration? restzeitBis(double ziel) {
    final rate = laderatePctH;
    if (rate == null || rate <= 0.5 || socAktuell >= ziel) return null;
    final stunden = (ziel - socAktuell) / rate;
    return Duration(seconds: (stunden * 3600).round());
  }
}

/// Berechnet die Kennzahlen; `null` bei weniger als zwei Punkten.
LiveKennzahlen? liveKennzahlen(List<Messpunkt> punkte) {
  if (punkte.length < 2) return null;
  final erster = punkte.first;
  final letzter = punkte.last;

  var tempMax = erster.temp;
  var energieWs = 0.0;
  var gemessen = true;
  for (var i = 0; i < punkte.length; i++) {
    final p = punkte[i];
    if (p.temp > tempMax) tempMax = p.temp;
    if (p.spannung == null) gemessen = false;
    if (i == 0) continue;
    final dt = p.zeit.difference(punkte[i - 1].zeit).inMilliseconds / 1000.0;
    // Luecken (Dienst neu gestartet) nicht mit dem letzten Wert ueberbruecken.
    if (dt <= 0 || dt > 120) continue;
    final leistung =
        punkte[i - 1].strom * (punkte[i - 1].spannung ?? nennspannungV);
    if (leistung > 0) energieWs += leistung * dt;
  }

  // Leistung der letzten 10 s
  final grenze10s = letzter.zeit.subtract(const Duration(seconds: 10));
  final juengste = [
    for (final p in punkte)
      if (!p.zeit.isBefore(grenze10s)) p,
  ];
  final leistung = juengste.isEmpty
      ? null
      : juengste
                .map((p) => p.strom * (p.spannung ?? nennspannungV))
                .reduce((a, b) => a + b) /
            juengste.length;

  return LiveKennzahlen(
    dauer: letzter.zeit.difference(erster.zeit),
    tempStart: erster.temp,
    tempAktuell: _mittelZuletzt(punkte, (p) => p.temp, 5),
    tempMax: tempMax,
    socStart: erster.soc,
    socAktuell: letzter.soc,
    laderatePctH: laderate(punkte),
    aufheizrateCMin: aufheizrate(punkte),
    energieWh: energieWs / 3600,
    leistungGemessen: gemessen,
    leistungW: leistung,
  );
}

double _mittelZuletzt(
  List<Messpunkt> p,
  double Function(Messpunkt) wert,
  int n,
) {
  final teil = p.sublist(math.max(0, p.length - n));
  return teil.map(wert).reduce((a, b) => a + b) / teil.length;
}

/// Steigung der Temperatur ueber die letzten [fenster] in °C/min.
///
/// Eine Ausgleichsgerade statt Differenz: Die Temperatur kommt in
/// 0,1-°C-Stufen, eine einzelne Stufe wuerde eine Differenz sonst
/// vervielfachen. `null` mit weniger als einer Minute Daten im Fenster.
double? aufheizrate(
  List<Messpunkt> punkte, {
  Duration fenster = const Duration(minutes: 5),
}) {
  if (punkte.length < 2) return null;
  final ende = punkte.last.zeit;
  final teil = [
    for (final p in punkte)
      if (!p.zeit.isBefore(ende.subtract(fenster))) p,
  ];
  if (teil.length < 3) return null;
  if (ende.difference(teil.first.zeit) < const Duration(minutes: 1)) {
    return null;
  }
  final t0 = teil.first.zeit;
  final x = [
    for (final p in teil) p.zeit.difference(t0).inMilliseconds / 60000,
  ];
  final y = [for (final p in teil) p.temp];
  final s = steigungKleinsteQuadrate(x, y);
  return s.isNaN ? null : s;
}

/// Ladestand pro Stunde ueber die letzten [fenster].
///
/// Der Ladestand kommt in ganzen Prozent. Gerechnet wird deshalb zwischen
/// zwei **Wechseln** des Ladestands, nicht zwischen Fensteranfang und -ende:
/// Sonst haenge das Ergebnis davon ab, wo im Prozentschritt das Fenster
/// zufaellig beginnt. Braucht mindestens zwei Wechsel; findet das Fenster
/// keine, wird ueber die ganze Ladung gerechnet.
double? laderate(
  List<Messpunkt> punkte, {
  Duration fenster = const Duration(minutes: 10),
}) {
  double? ueber(List<Messpunkt> teil) {
    final wechsel = <Messpunkt>[];
    for (var i = 1; i < teil.length; i++) {
      if (teil[i].soc != teil[i - 1].soc) wechsel.add(teil[i]);
    }
    if (wechsel.length < 2) return null;
    final dt =
        wechsel.last.zeit.difference(wechsel.first.zeit).inSeconds / 3600;
    if (dt <= 0) return null;
    return (wechsel.last.soc - wechsel.first.soc) / dt;
  }

  if (punkte.length < 2) return null;
  final ende = punkte.last.zeit;
  final teil = [
    for (final p in punkte)
      if (!p.zeit.isBefore(ende.subtract(fenster))) p,
  ];
  return ueber(teil) ?? ueber(punkte);
}

/// Abstand der aktuellen Erwaermung zur typischen Ladung dieses Ladegeraets
/// zur selben Minute: positiv heisst waermer als ueblich. `null` ohne Kurve
/// oder ausserhalb ihres Bereichs.
double? abstandZurTypischen(LiveKennzahlen k, Kurve? typisch) {
  if (typisch == null) return null;
  final minute = k.dauer.inSeconds / 60;
  Kurvenpunkt? naechster;
  for (final p in typisch.punkte) {
    if ((p.minute - minute).abs() <= 1) {
      if (naechster == null ||
          (p.minute - minute).abs() < (naechster.minute - minute).abs()) {
        naechster = p;
      }
    }
  }
  return naechster == null ? null : k.deltaT - naechster.deltaTMed;
}

/// Duennt eine Messreihe fuer ein Diagramm auf hoechstens [maximal] Punkte aus.
///
/// Mittelwerte je Zeitscheibe statt jedem n-ten Punkt: Bei 1 Hz rauscht der
/// Strom stark, ein einzelner herausgegriffener Wert zeichnete das Rauschen
/// nach. Die Zeit einer Scheibe ist die ihres mittleren Punkts.
List<Messpunkt> ausduennen(List<Messpunkt> punkte, {int maximal = 600}) {
  if (punkte.length <= maximal) return punkte;
  final groesse = (punkte.length / maximal).ceil();
  final ergebnis = <Messpunkt>[];
  for (var i = 0; i < punkte.length; i += groesse) {
    final teil = punkte.sublist(i, math.min(i + groesse, punkte.length));
    double mittel(double Function(Messpunkt) f) =>
        teil.map(f).reduce((a, b) => a + b) / teil.length;
    final mitSpannung = [
      for (final p in teil)
        if (p.spannung != null) p.spannung!,
    ];
    ergebnis.add(
      Messpunkt(
        zeit: teil[teil.length ~/ 2].zeit,
        temp: mittel((p) => p.temp),
        strom: mittel((p) => p.strom),
        soc: teil.last.soc,
        spannung: mitSpannung.isEmpty ? null : median(mitSpannung),
        typ: teil.first.typ,
      ),
    );
  }
  return ergebnis;
}
