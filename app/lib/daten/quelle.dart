/// Abstraktion ueber den Ort, an dem die ChargingLog-Dateien liegen.
///
/// Android und Desktop greifen grundverschieden auf Dateien zu: Auf Android
/// laeuft alles ueber das Storage Access Framework mit `content://`-URIs, auf
/// Windows ueber normale Pfade. Diese Schnittstelle haelt den Unterschied aus
/// der Analyse und der Oberflaeche heraus — und erlaubt es, die komplette App
/// am PC gegen den vorhandenen Projektordner laufen zu lassen, statt fuer jede
/// Aenderung aufs Handy zu deployen.
library;

/// Eine gefundene Datei samt der Angaben, an denen sich Aenderungen erkennen
/// lassen.
class Dateieintrag {
  final String name;
  final int groesse;
  final int geaendertMs;

  /// Pfad (Desktop) bzw. `content://`-URI (Android) zum Lesen.
  final String kennung;

  const Dateieintrag({
    required this.name,
    required this.groesse,
    required this.geaendertMs,
    required this.kennung,
  });
}

abstract class Datenquelle {
  /// Fuer die Anzeige in der Oberflaeche.
  String get anzeigename;

  /// Wird in den Einstellungen gespeichert, um den Ordner beim naechsten Start
  /// wiederzufinden.
  String get kennung;

  /// Alle ChargingLog-Dateien im Ordner.
  Future<List<Dateieintrag>> dateien();

  /// Liest eine Datei als Text.
  Future<String> lies(Dateieintrag eintrag);
}

/// Erkennungsmerkmal des Ordnerinhalts.
///
/// Aendert es sich nicht, muss auch nicht neu gerechnet werden — das spart den
/// Neuaufbau, wenn die App nur kurz im Hintergrund war.
String fingerabdruck(List<Dateieintrag> dateien) {
  final teile = [
    for (final d in dateien) '${d.name}:${d.groesse}:${d.geaendertMs}',
  ]..sort();
  return teile.join('|');
}

/// Gehoert der Dateiname zu einer der drei Reihen?
///
/// `ChargingLog_` sind die Ladevorgaenge, `Ruhe_` die Aufzeichnung dazwischen,
/// `Standorte_` die Ladeort-Fixe waehrend einer Session. Alle drei werden
/// eingelesen; getrennt werden sie erst in der Analyse, weil nur die
/// Ladereihe Sessions kennt.
bool istLogdatei(String name) =>
    (name.startsWith('ChargingLog_') ||
        name.startsWith('Ruhe_') ||
        name.startsWith('Standorte_')) &&
    name.toLowerCase().endsWith('.csv');
