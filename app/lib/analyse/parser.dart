import '../model/messpunkt.dart';

/// Einlesen der ChargingLog-CSVs.
///
/// Dateiformat (eine Zeile je Messpunkt):
///   `TT.MM.JJJJ;H:MM:SS;Temperatur;Strom;Ladestand`
/// Ladesessions sind durch eine Markerzeile getrennt, die mit `---` beginnt.
///
/// Die Temperatur wird mit Dezimalkomma geschrieben, der Strom mit Dezimalpunkt.
/// Beim Einlesen wird beides vereinheitlicht, damit spaetere Aenderungen am
/// Logging nicht zu stillen Parse-Fehlern fuehren.

final RegExp _dateiMuster = RegExp(r'^ChargingLog_(\d+)_(\d{2})_(\d{4})\.csv$');

/// Ladeart und Zeitraum aus dem Dateinamen; `null`, wenn er nicht zum
/// Namensschema passt (solche Dateien werden uebersprungen).
({int typ, int jahr, int monat})? dateiSchluessel(String dateiname) {
  final treffer = _dateiMuster.firstMatch(dateiname);
  if (treffer == null) return null;
  return (
    typ: int.parse(treffer.group(1)!),
    jahr: int.parse(treffer.group(3)!),
    monat: int.parse(treffer.group(2)!),
  );
}

/// Parst eine Datenzeile. Gibt `null` zurueck, wenn die Zeile nicht dem Format
/// entspricht oder die Werte unphysikalisch sind.
Messpunkt? parseZeile(String zeile, int typ) {
  final teile = zeile.trim().split(';');
  // Drei Formatstufen, alle muessen lesbar bleiben — die bestehenden Dateien
  // sollen sich nicht aendern, neue duerfen mehr mitbringen:
  //   5 Spalten: das urspruengliche Format des fremden Loggers
  //   6 Spalten: zusaetzlich die Akkuspannung
  //   7 Spalten: zusaetzlich der Bildschirmzustand (1/0)
  if (teile.length < 5 || teile.length > 7) return null;

  final datum = teile[0].split('.');
  final uhrzeit = teile[1].split(':');
  if (datum.length != 3 || uhrzeit.length != 3) return null;

  final tag = int.tryParse(datum[0]);
  final monat = int.tryParse(datum[1]);
  final jahr = int.tryParse(datum[2]);
  final stunde = int.tryParse(uhrzeit[0]);
  final minute = int.tryParse(uhrzeit[1]);
  final sekunde = int.tryParse(uhrzeit[2]);
  final temp = double.tryParse(teile[2].replaceAll(',', '.'));
  final strom = double.tryParse(teile[3].replaceAll(',', '.'));
  final soc = double.tryParse(teile[4].replaceAll(',', '.'));

  if (tag == null ||
      monat == null ||
      jahr == null ||
      stunde == null ||
      minute == null ||
      sekunde == null ||
      temp == null ||
      strom == null ||
      soc == null) {
    return null;
  }

  // Plausibilitaetsgrenzen: klar unphysikalische Werte verwerfen.
  if (temp < -20 || temp > 80) return null;
  if (strom < -10 || strom > 10) return null;
  if (soc < 0 || soc > 100) return null;

  double? spannung;
  if (teile.length >= 6) {
    spannung = double.tryParse(teile[5].replaceAll(',', '.'));
    // Eine Li-Ion-Zelle liegt zwischen etwa 3,0 und 4,5 V. Ausserhalb dieses
    // Fensters ist der Wert unbrauchbar — dann lieber keine Spannung als eine
    // falsche, sonst waere die "gemessene" Leistung schlechter als die
    // Schaetzung.
    if (spannung != null && (spannung < 2.0 || spannung > 5.0)) spannung = null;
  }

  // Bildschirmzustand: nur 1 und 0 gelten. Alles andere wird zu null statt zu
  // false — "unbekannt" und "war aus" duerfen sich in der Auswertung nicht
  // vermischen.
  bool? bildschirmAn;
  if (teile.length >= 7) {
    final roh = teile[6].trim();
    if (roh == '1') bildschirmAn = true;
    if (roh == '0') bildschirmAn = false;
  }

  return Messpunkt(
    zeit: DateTime(jahr, monat, tag, stunde, minute, sekunde),
    temp: temp,
    strom: strom,
    soc: soc,
    typ: typ,
    spannung: spannung,
    bildschirmAn: bildschirmAn,
  );
}

/// Sortiert nach Zeit und behaelt bei gleichem Zeitstempel die Reihenfolge aus
/// der Datei bei (stabile Sortierung).
///
/// Das ist kein Detail: In manchen Abschnitten liefen offenbar zwei Logger
/// parallel, sodass derselbe Zeitstempel zweimal mit unterschiedlichem Strom
/// auftaucht (z. B. am 15.12.2025 gegen 19:53 Uhr). Weil die Kennzahlen die
/// Messpunkte mit ihrem Zeitabstand gewichten, bekommt bei Gleichstand ein
/// Punkt das Gewicht 0 und der andere das volle Intervall — die Reihenfolge
/// entscheidet also ueber das Ergebnis. Darts [List.sort] ist nicht stabil,
/// pandas sortiert mehrspaltig dagegen stabil; ohne diese Funktion weicht der
/// mittlere Strom solcher Sessions von der Referenz ab.
List<Messpunkt> _stabilNachZeit(List<Messpunkt> punkte) {
  final indiziert =
      [for (var i = 0; i < punkte.length; i++) MapEntry(i, punkte[i])]
        ..sort((a, b) {
          final nachZeit = a.value.zeit.compareTo(b.value.zeit);
          return nachZeit != 0 ? nachZeit : a.key.compareTo(b.key);
        });
  return [for (final e in indiziert) e.value];
}

/// Zerlegt alle Logdateien in rohe Sessions (noch unbereinigt).
///
/// Die Dateien werden **gemeinsam und nach Namen sortiert** verarbeitet, nicht
/// einzeln: Der Logger rollt zum Monatswechsel auf eine neue Datei um, ohne
/// dabei eine Markerzeile zu schreiben. Eine Ladesession, die ueber Mitternacht
/// des Monatsersten laeuft, steht deshalb zur Haelfte in der alten und zur
/// Haelfte in der neuen Datei — nur mit einem dateiuebergreifenden Zaehler
/// bleibt sie eine Session. (In den vorliegenden Daten betrifft das u. a. den
/// Wechsel 30.06. -> 01.07.2026.)
///
/// Sessions, die dabei faelschlich ueber echte Luecken hinweg
/// zusammenwachsen, trennt anschliessend die Luecken-Erkennung in
/// `pipeline.dart`.
///
/// [tMin] bleibt hier leer — die Relativzeit entsteht erst nach dem Bereinigen,
/// weil sich der Sessionstart durch das Abschneiden fuehrender Entladepunkte
/// noch verschieben kann.
List<Session> roheSessions(Map<String, String> dateien) {
  final sessions = <Session>[];
  var aktuell = <Messpunkt>[];

  void abschliessen() {
    if (aktuell.isEmpty) return;
    sessions.add(
      Session(
        typ: aktuell.first.typ,
        punkte: _stabilNachZeit(aktuell),
        tMin: const [],
      ),
    );
    aktuell = <Messpunkt>[];
  }

  // Nach (Ladeart, Jahr, Monat) sortieren, nicht nach Dateiname: Eine Session
  // ueber einen Monatswechsel findet nur zusammen, wenn die Vormonatsdatei
  // direkt davor verarbeitet wird. Alphabetisch stuende
  // "ChargingLog_2_01_2026" vor "ChargingLog_2_11_2025" und
  // "ChargingLog_10_08_2026" ganz vorne — beides waere die falsche
  // Nachbarschaft.
  final sortiert =
      [
        for (final name in dateien.keys)
          if (dateiSchluessel(name) case final s?) (schluessel: s, name: name),
      ]..sort((a, b) {
        final nachTyp = a.schluessel.typ.compareTo(b.schluessel.typ);
        if (nachTyp != 0) return nachTyp;
        final nachJahr = a.schluessel.jahr.compareTo(b.schluessel.jahr);
        if (nachJahr != 0) return nachJahr;
        return a.schluessel.monat.compareTo(b.schluessel.monat);
      });

  for (final eintrag in sortiert) {
    final name = eintrag.name;
    final typ = eintrag.schluessel.typ;

    // Ein vorangestelltes BOM wuerde sonst die erste Zeile unparsebar machen.
    final roh = dateien[name]!;
    final text = roh.startsWith('﻿') ? roh.substring(1) : roh;

    for (final zeile in text.split('\n')) {
      if (zeile.startsWith('---')) {
        abschliessen();
        continue;
      }
      final punkt = parseZeile(zeile, typ);
      if (punkt != null) aktuell.add(punkt);
    }
  }
  abschliessen();

  return sessions;
}
