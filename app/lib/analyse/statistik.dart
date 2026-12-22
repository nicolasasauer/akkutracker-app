import 'dart:math' as math;

/// Statistik-Bausteine der Auswertung.
///
/// Die Funktionen hier bilden bewusst das Verhalten von NumPy/pandas nach, weil
/// die App dieselben Zahlen liefern muss wie `auswertung.py` (abgesichert durch
/// den Golden-Test). An zwei Stellen weicht Dart im Standard davon ab — beides
/// ist unten dokumentiert.

/// Quantil mit linearer Interpolation — die Standardmethode von
/// `numpy.percentile` und `pandas.Series.quantile`.
///
/// [werte] muss aufsteigend sortiert sein.
double quantilSortiert(List<double> werte, double q) {
  if (werte.isEmpty) return double.nan;
  if (werte.length == 1) return werte.first;
  final pos = q * (werte.length - 1);
  final unten = pos.floor();
  final oben = pos.ceil();
  if (unten == oben) return werte[unten];
  return werte[unten] + (pos - unten) * (werte[oben] - werte[unten]);
}

/// Median einer unsortierten Liste. NaN-Werte werden wie in pandas ignoriert.
double median(Iterable<double> werte) {
  final sortiert = werte.where((w) => !w.isNaN).toList()..sort();
  return quantilSortiert(sortiert, 0.5);
}

/// Quantil einer unsortierten Liste. NaN-Werte werden wie in pandas ignoriert.
double quantil(Iterable<double> werte, double q) {
  final sortiert = werte.where((w) => !w.isNaN).toList()..sort();
  return quantilSortiert(sortiert, q);
}

/// Rundet auf ganze Zahlen mit "round half to even" (kaufmaennisches Runden
/// zur geraden Zahl).
///
/// Notwendig, weil NumPy bei exakt .5 zur geraden Zahl rundet, Darts [num.round]
/// dagegen von der Null weg: 34,5 wird hier zu 34 (nicht 35), 35,5 zu 36. Die
/// Temperaturen liegen in 0,1-Grad-Schritten vor, exakte .5-Werte treten also
/// regelmaessig auf und wuerden sonst in falsche Bins des
/// Throttling-Diagramms fallen.
double rundeHalbZuGerade(double x) {
  final rest = (x - x.truncateToDouble()).abs();
  if (rest != 0.5) return x.roundToDouble();
  final abgerundet = x.floorToDouble();
  return abgerundet % 2 == 0 ? abgerundet : abgerundet + 1;
}

/// Gewichteter Mittelwert, entspricht `numpy.average(werte, weights: gewichte)`.
double gewichteterMittelwert(List<double> werte, List<double> gewichte) {
  double summe = 0;
  double gewichtSumme = 0;
  for (var i = 0; i < werte.length; i++) {
    summe += werte[i] * gewichte[i];
    gewichtSumme += gewichte[i];
  }
  return gewichtSumme == 0 ? double.nan : summe / gewichtSumme;
}

/// Steigung der Ausgleichsgeraden (kleinste Quadrate), entspricht
/// `numpy.polyfit(x, y, 1)[0]`.
///
/// Wird fuer die Aufheizrate genutzt: ein Fit ist robuster als
/// (T_ende - T_start) / t, weil die Temperatur in 0,1-Grad-Stufen quantisiert
/// ist und einzelne Spruenge sonst stark durchschlagen.
double steigungKleinsteQuadrate(List<double> x, List<double> y) {
  final n = x.length;
  if (n < 2) return double.nan;
  double sx = 0, sy = 0, sxy = 0, sxx = 0;
  for (var i = 0; i < n; i++) {
    sx += x[i];
    sy += y[i];
    sxy += x[i] * y[i];
    sxx += x[i] * x[i];
  }
  final nenner = n * sxx - sx * sx;
  if (nenner == 0) return double.nan;
  return (n * sxy - sx * sy) / nenner;
}

/// Maximum einer nicht-leeren Liste.
double maximum(List<double> werte) => werte.reduce(math.max);
