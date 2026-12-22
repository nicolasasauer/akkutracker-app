/// Ein einzelner Ladeort-Fix aus einer Standorte-Datei.
///
/// Entsteht waehrend einer Ladesession (siehe `Standortleser.kt`), nicht
/// unabhaengig davon — ein Fix ohne zugehoerige Ladung gibt es nicht.
class Standortpunkt {
  final DateTime zeit;

  /// Breitengrad in Dezimalgrad.
  final double breite;

  /// Laengengrad in Dezimalgrad.
  final double laenge;

  /// Vom Ortungsdienst gemeldete Genauigkeit des Fixes in Metern.
  ///
  /// Kein Mess-, sondern ein Vertrauenswert: Ein grosser Radius heisst, dass
  /// die tatsaechliche Position irgendwo in diesem Umkreis liegt, nicht, dass
  /// sich der Ort geaendert hat.
  final double genauigkeitM;

  /// Ladeart aus der letzten Spalte. 0, falls keine bekannt war.
  final int typ;

  const Standortpunkt({
    required this.zeit,
    required this.breite,
    required this.laenge,
    required this.genauigkeitM,
    required this.typ,
  });
}
