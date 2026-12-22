/// Gemeinsame Achsenlogik aller Diagramme.
///
/// Zusammengefasst, weil Linien-, Streu- und Boxplot-Diagramm sonst jeweils
/// eigene Rasterberechnungen haetten — und die drei liefen bereits
/// auseinander (das Boxplot-Diagramm teilte den Wertebereich stur in vier
/// Teile und kam so auf Achsen wie "-1, 4, 10, 15, 20").
library;

import 'dart:math' as math;

/// Groesste Zehnerpotenz, die nicht ueber [wert] liegt.
double zehnerpotenz(double wert) {
  var p = 1.0;
  if (wert >= 1) {
    while (p * 10 <= wert) {
      p *= 10;
    }
  } else {
    while (p > wert && p > 1e-6) {
      p /= 10;
    }
  }
  return p;
}

/// Rasterabstand, der auf runde Zahlen faellt.
///
/// Bewusst ohne den Faktor 2,5: Der erzeugt Achsen wie -2,5 / 0 / 2,5 / 5, die
/// auf einem schmalen Display entweder Nachkommastellen brauchen oder —
/// gerundet — als "3, 5, 8" mit scheinbar ungleichen Abstaenden erscheinen.
///
/// [maxAbschnitte] begrenzt, wie fein das Raster werden darf. Sechs ist ein
/// guter Kompromiss: Bei einer strengeren Grenze rutscht die Achse schnell auf
/// den naechstgroesseren Faktor und zeigt dann nur noch zwei Rasterlinien.
double schrittweite(double spanne, {int maxAbschnitte = 6}) {
  if (spanne <= 0) return 1;
  final groessenordnung = zehnerpotenz(spanne / 4);
  for (final faktor in [1, 2, 5, 10]) {
    final schritt = faktor * groessenordnung;
    if (spanne / schritt <= maxAbschnitte) return schritt;
  }
  return groessenordnung * 10;
}

/// Wie viele Nachkommastellen eine Achse mit diesem Schritt braucht.
///
/// Eine feste Stelle reichte nicht mehr, seit Achsen den Wertebereich
/// umschliessen duerfen statt bei null zu beginnen: Bei einer Akkuspannung
/// zwischen 3,9 und 4,1 V ist der Schritt 0,036 V, und mit einer Stelle stand
/// dreimal "3,9" untereinander. Gebraucht wird so viel Genauigkeit, dass zwei
/// benachbarte Rasterwerte sich unterscheiden.
int dezFuer(double schritt) {
  if (schritt >= 1 && schritt == schritt.roundToDouble()) return 0;
  for (var dez = 1; dez < 4; dez++) {
    // Ein Schritt muss sich in der letzten angezeigten Stelle niederschlagen,
    // sonst stehen zwei Rasterwerte gerundet gleich da.
    if (schritt * math.pow(10, dez) >= 1) return dez;
  }
  return 4;
}

/// Rasterwerte von [min] bis [max] im Abstand [schritt].
List<double> rasterwerte(double min, double max, double schritt) {
  final werte = <double>[];
  final start = (min / schritt).ceil() * schritt;
  for (var wert = start; wert <= max + schritt * 1e-6; wert += schritt) {
    // Rundungsfehler wegputzen, sonst steht da 1.9999999999
    werte.add((wert / schritt).round() * schritt);
  }
  return werte;
}

/// Liegt [wert] am Diagrammrand, ohne auf einer Rasterlinie zu sitzen?
///
/// fl_chart beschriftet zusaetzlich zum Raster die Minimal- und Maximalwerte.
/// Faellt so ein Randwert auf eine krumme Zahl (z. B. 174 neben dem
/// Rasterwert 150), sieht die Achse ungleichmaessig aus. Die 0 am linken Rand
/// einer Zeitachse liegt dagegen auf dem Raster und bleibt erhalten.
bool krummerRand(double wert, double min, double max, double schritt) {
  final spanne = max - min;
  final amRand =
      (wert - max).abs() < spanne * 1e-6 || (wert - min).abs() < spanne * 1e-6;
  if (!amRand) return false;
  final vielfaches = wert / schritt;
  return (vielfaches - vielfaches.roundToDouble()).abs() > 1e-6;
}
