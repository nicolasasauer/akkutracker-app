/// Einlesen der Standorte-CSVs.
///
/// Dateiformat (eine Zeile je Fix):
///   `TT.MM.JJJJ;H:MM:SS;Breite;Laenge;Genauigkeit_m;Ladeart`
/// geschrieben von `StandortSchreiber.kt`, ausschliesslich waehrend einer
/// Ladesession — siehe dort fuer die Begruendung, warum keine
/// Hintergrund-Standortberechtigung noetig ist.
///
/// Eigenes Praefix wie bei den Leerlaufdaten (siehe `ruhe.dart`): Die
/// Ladeauswertung sucht nach `ChargingLog_` und uebergeht diese Dateien damit
/// stillschweigend, ohne dass Pipeline oder Golden-Test etwas davon merken.
///
/// Anders als bei Temperatur/Strom/Ladestand steht hier kein Dezimalkomma zu
/// erwarten: Breite, Laenge und Genauigkeit sind ein komplett neues,
/// app-eigenes Feld ohne historisches Altformat und werden mit Dezimalpunkt
/// geschrieben. `replaceAll(',', '.')` bleibt trotzdem stehen, aus demselben
/// Grund wie in `parser.dart` — ein Geraet, das doch einmal lokalisiert
/// formatiert, soll nicht stillschweigend eine ganze Datei unlesbar machen.
library;

import '../model/standort.dart';

final RegExp _standortMuster = RegExp(r'^Standorte_(\d{2})_(\d{4})\.csv$');

/// Gehoert der Dateiname zur Standortreihe?
bool istStandortDatei(String name) => _standortMuster.hasMatch(name);

/// Parst eine Datenzeile. Gibt `null` zurueck, wenn die Zeile nicht dem
/// Format entspricht oder die Werte unphysikalisch sind.
Standortpunkt? parseStandortZeile(String zeile) {
  final teile = zeile.trim().split(';');
  if (teile.length != 6) return null;

  final datum = teile[0].split('.');
  final uhrzeit = teile[1].split(':');
  if (datum.length != 3 || uhrzeit.length != 3) return null;

  final tag = int.tryParse(datum[0]);
  final monat = int.tryParse(datum[1]);
  final jahr = int.tryParse(datum[2]);
  final stunde = int.tryParse(uhrzeit[0]);
  final minute = int.tryParse(uhrzeit[1]);
  final sekunde = int.tryParse(uhrzeit[2]);
  final breite = double.tryParse(teile[2].replaceAll(',', '.'));
  final laenge = double.tryParse(teile[3].replaceAll(',', '.'));
  final genauigkeit = double.tryParse(teile[4].replaceAll(',', '.'));
  final typ = int.tryParse(teile[5]);

  if (tag == null ||
      monat == null ||
      jahr == null ||
      stunde == null ||
      minute == null ||
      sekunde == null ||
      breite == null ||
      laenge == null ||
      genauigkeit == null ||
      typ == null) {
    return null;
  }

  // Plausibilitaetsgrenzen: klar unphysikalische Werte verwerfen, statt eine
  // ganze Auswertung mit ihnen zu verzerren.
  if (breite < -90 || breite > 90) return null;
  if (laenge < -180 || laenge > 180) return null;
  if (genauigkeit < 0) return null;

  return Standortpunkt(
    zeit: DateTime(jahr, monat, tag, stunde, minute, sekunde),
    breite: breite,
    laenge: laenge,
    genauigkeitM: genauigkeit,
    typ: typ,
  );
}

/// Liest alle Standortdateien zu einer nach Zeit sortierten Punktliste.
List<Standortpunkt> standortpunkte(Map<String, String> dateien) {
  final punkte = <Standortpunkt>[];
  final namen = dateien.keys.where(istStandortDatei).toList()..sort();
  for (final name in namen) {
    // Ein vorangestelltes BOM wuerde sonst die erste Zeile unparsebar machen
    // — derselbe Fallstrick wie beim Einlesen der ChargingLog-Dateien.
    final roh = dateien[name]!;
    final text = roh.startsWith('﻿') ? roh.substring(1) : roh;
    for (final zeile in text.split('\n')) {
      if (zeile.trim().isEmpty) continue;
      final punkt = parseStandortZeile(zeile);
      if (punkt != null) punkte.add(punkt);
    }
  }
  punkte.sort((a, b) => a.zeit.compareTo(b.zeit));
  return punkte;
}
