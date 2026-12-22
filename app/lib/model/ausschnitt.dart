/// Sichtbarer Ausschnitt einer Zeitachse: zoomen, schieben, mitlaufen.
///
/// Bewusst ohne Flutter, damit die Rechnung mit `test()` pruefbar bleibt. Die
/// Einheit der Achse ist egal — Minuten seit Mitternacht im Tagesverlauf,
/// Minuten seit Ladebeginn in einer Ladung.
library;

import 'dart:math' as math;

/// Ein Zeitraum `[von, bis]` auf der Achse.
class Bereich {
  final double von;
  final double bis;
  const Bereich(this.von, this.bis);

  double get spanne => bis - von;

  /// Anteil von [x] am Bereich: 0 am linken, 1 am rechten Rand.
  double anteilVon(double x) => spanne <= 0 ? 0 : (x - von) / spanne;

  /// Stelle auf der Achse beim Anteil [anteil].
  double xBei(double anteil) => von + anteil * spanne;

  bool enthaelt(double x) => x >= von && x <= bis;

  @override
  bool operator ==(Object other) =>
      other is Bereich && other.von == von && other.bis == bis;

  @override
  int get hashCode => Object.hash(von, bis);

  @override
  String toString() => 'Bereich($von, $bis)';
}

/// Welcher Teil der Achse gerade zu sehen ist.
///
/// Speichert nicht den ganzen Bereich, sondern wird bei jedem Zeichnen gegen
/// ihn aufgeloest ([sichtbar]). Dadurch muss bei neuen Messpunkten — die
/// laufende Ladung waechst alle 30 s — nichts nachgefuehrt werden:
///
/// * nicht gezoomt → immer alles,
/// * gezoomt und am rechten Ende → gleitendes Fenster gleicher Laenge,
/// * gezoomt woanders → der Ausschnitt bleibt stehen.
class Ausschnitt {
  /// `null` heisst: alles zeigen.
  final Bereich? fenster;

  /// Am rechten Ende angeheftet: gleitet mit neuen Werten mit.
  final bool folgt;

  const Ausschnitt._(this.fenster, this.folgt);

  /// Der ganze Bereich.
  const Ausschnitt.ganz() : fenster = null, folgt = false;

  /// Die letzten [laenge] Einheiten bis zum Ende, gleitend.
  factory Ausschnitt.letzte(double laenge) =>
      Ausschnitt._(Bereich(0, laenge), true);

  bool get gezoomt => fenster != null;

  /// Was davon bei diesem Gesamtbereich zu sehen ist.
  Bereich sichtbar(Bereich voll) {
    final f = fenster;
    if (f == null || voll.spanne <= 0) return voll;
    final laenge = math.min(f.spanne, voll.spanne);
    if (folgt) return Bereich(voll.bis - laenge, voll.bis);
    final von = f.von.clamp(voll.von, voll.bis - laenge).toDouble();
    return Bereich(von, von + laenge);
  }

  /// Fenster ab [von] mit [laenge], in [voll] eingepasst.
  static Ausschnitt _fenster(double von, double laenge, Bereich voll) {
    if (voll.spanne <= 0 || laenge >= voll.spanne - 1e-9) {
      return const Ausschnitt.ganz();
    }
    final v = von.clamp(voll.von, voll.bis - laenge).toDouble();
    final amEnde = v + laenge >= voll.bis - 1e-9;
    return Ausschnitt._(Bereich(v, v + laenge), amEnde);
  }

  /// Um [faktor] hineinzoomen (> 1) oder heraus (< 1). Der Punkt [fokus]
  /// bleibt dabei an derselben Stelle auf dem Bildschirm stehen.
  ///
  /// Kleiner als [minSpanne] wird der Ausschnitt nicht — darunter stuenden
  /// bei 30 s Messabstand nur noch zwei, drei Punkte im Bild.
  Ausschnitt zoom(
    double faktor,
    double fokus,
    Bereich voll, {
    required double minSpanne,
  }) {
    if (faktor <= 0 || !faktor.isFinite) return this;
    final s = sichtbar(voll);
    final untergrenze = math.min(minSpanne, voll.spanne);
    final laenge = (s.spanne / faktor).clamp(untergrenze, voll.spanne);
    final anteil = s.anteilVon(fokus).clamp(0.0, 1.0);
    return _fenster(fokus - anteil * laenge, laenge.toDouble(), voll);
  }

  /// Um [dx] Einheiten verschieben (positiv = nach rechts, spaeter).
  Ausschnitt schieben(double dx, Bereich voll) {
    if (!gezoomt) return this;
    final s = sichtbar(voll);
    return _fenster(s.von + dx, s.spanne, voll);
  }

  /// Fenster der Laenge [laenge], mittig um [x].
  static Ausschnitt um(double x, double laenge, Bereich voll) =>
      _fenster(x - laenge / 2, laenge, voll);
}

/// Wert einer Reihe bei [x]: der naechste Punkt, sofern nicht weiter als
/// [toleranz] entfernt. Sonst `null` — ein Wert ueber eine Messluecke hinweg
/// waere erfunden.
///
/// [xs] muss aufsteigend sortiert sein.
int? naechsterIndex(List<double> xs, double x, double toleranz) {
  if (xs.isEmpty) return null;
  var lo = 0, hi = xs.length;
  while (lo < hi) {
    final mitte = (lo + hi) >> 1;
    if (xs[mitte] < x) {
      lo = mitte + 1;
    } else {
      hi = mitte;
    }
  }
  int? bester;
  var abstand = double.infinity;
  for (final i in [lo - 1, lo]) {
    if (i < 0 || i >= xs.length) continue;
    final d = (xs[i] - x).abs();
    if (d < abstand) {
      abstand = d;
      bester = i;
    }
  }
  return abstand <= toleranz ? bester : null;
}
