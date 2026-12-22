/// Ein einzelner Messpunkt aus einer ChargingLog-Datei.
class Messpunkt {
  final DateTime zeit;

  /// Akkutemperatur in Grad Celsius.
  final double temp;

  /// Akkustrom in Ampere, positiv beim Laden.
  final double strom;

  /// Ladestand in Prozent.
  final double soc;

  /// Akkuspannung in Volt, sofern die Datei sie enthaelt.
  ///
  /// `null` bei Dateien im urspruenglichen Fuenf-Spalten-Format. Erst mit
  /// diesem Wert wird aus der geschaetzten Ladeleistung eine gemessene.
  final double? spannung;

  /// War der Bildschirm zum Zeitpunkt der Messung an?
  ///
  /// `null` bei Dateien ohne siebte Spalte, also allen bis August 2026. Der
  /// Wert trennt selbst erzeugte Waerme von der des Ladegeraets: Ein warmer
  /// Akku bei ausgeschaltetem Bildschirm kommt von der Umgebung oder vom Laden,
  /// bei eingeschaltetem vom Gebrauch.
  final bool? bildschirmAn;

  /// Ladeart aus dem Dateinamen. Haengt am einzelnen Punkt, weil eine Session
  /// ueber eine Dateigrenze hinweg laufen kann (siehe `parser.dart`).
  final int typ;

  const Messpunkt({
    required this.zeit,
    required this.temp,
    required this.strom,
    required this.soc,
    required this.typ,
    this.spannung,
    this.bildschirmAn,
  });
}

/// Eine Ladesession: zusammenhaengende Messpunkte einer Ladeart.
///
/// [tMin] enthaelt zu jedem Punkt die Minuten seit Sessionstart und ist erst
/// nach der Bereinigung in `pipeline.dart` gefuellt.
class Session {
  /// Ladeart-Nummer aus dem Dateinamen (`ChargingLog_<typ>_...`).
  final int typ;
  final List<Messpunkt> punkte;
  final List<double> tMin;

  /// Kennung der Ladung in der Datenbank (`ladung.id`).
  ///
  /// `null` bei Sessions aus CSV-Dateien. Bleibt beim Bereinigen erhalten,
  /// auch wenn eine Ladung an einer Messluecke in mehrere Sessions zerfaellt —
  /// so fuehrt jede Kennzahlenzeile zur Ladung zurueck, die sich umbuchen
  /// laesst.
  final int? id;

  const Session({
    required this.typ,
    required this.punkte,
    required this.tMin,
    this.id,
  });

  int get laenge => punkte.length;

  /// Dauer in Minuten — die Relativzeit des letzten Punktes.
  double get dauerMin => tMin.isEmpty ? 0 : tMin.last;
}
