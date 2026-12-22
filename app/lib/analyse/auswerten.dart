import '../model/bestand.dart';
import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import 'aggregation.dart';
import 'kapazitaet.dart';
import 'parser.dart';
import 'nutzung.dart';
import 'pipeline.dart';
import 'ruhe.dart';
import 'standort.dart';
import 'standort_clustering.dart';
import 'verbrauch.dart';

/// Gesamtergebnis einer Auswertung — alles, was die Oberflaeche zum Zeichnen
/// braucht. Wird am Stueck in einem Isolate berechnet und danach an die UI
/// uebergeben.
class Ergebnis {
  final Auswertung auswertung;
  final List<Kurve> kurven;
  final List<Sessionverlauf> einzelverlaeufe;
  final List<BinKurve> throttling;
  final List<BinKurve> ladekurve;

  /// Ladeleistung je Ladestand — nur aus Messpunkten mit Spannung.
  final List<BinKurve> leistung;

  /// Erwaermung ueber dem Ladestrom — der faire Vergleich zweier Ladegeraete.
  final List<BinKurve> waermeProStrom;

  final List<Aggregat> aggregate;

  /// Zeitkonstante der Abkuehlung je Ladeart — nur mit Leerlaufdaten gefuellt.
  final List<Abkuehlkennzahl> abkuehlung;

  /// Zeitkonstante ueber alle Abkuehlphasen — die Eigenschaft des Geraets.
  final Abkuehlkennzahl? abkuehlungInsgesamt;

  /// Wie mit dem Akku umgegangen wird. `null`, solange zu wenig vorliegt.
  final Nutzungsprofil? nutzung;

  /// Geschaetzte Akkukapazitaet aus der Ladungsbilanz.
  final Kapazitaet kapazitaet;

  /// Verbrauch beim Entladen, mit und ohne Bildschirm.
  final Verbrauch verbrauch;

  /// Waerme ueber den ganzen Tag, aufgeteilt nach Ursache.
  final List<Waermebilanz> waerme;

  /// Wie stark ein eingeschalteter Bildschirm den Ladestrom druckt.
  final List<Bildschirmvergleich> bildschirm;

  /// Eingelesene Leerlaufpunkte.
  final int ruhePunkte;

  /// Zu Orten geclusterte Ladeort-Fixe — leer, solange niemand die
  /// Ladeort-Aufzeichnung eingeschaltet hat.
  final List<Ladeort> orte;

  /// Eingelesene Messpunkte vor der Bereinigung (nur zur Anzeige).
  final int rohPunkte;

  const Ergebnis({
    required this.auswertung,
    required this.kurven,
    required this.einzelverlaeufe,
    required this.throttling,
    required this.ladekurve,
    required this.aggregate,
    this.leistung = const [],
    this.waermeProStrom = const [],
    required this.rohPunkte,
    this.abkuehlung = const [],
    this.abkuehlungInsgesamt,
    this.nutzung,
    this.kapazitaet = Kapazitaet.leer,
    this.verbrauch = Verbrauch.leer,
    this.waerme = const [],
    this.bildschirm = const [],
    this.ruhePunkte = 0,
    this.orte = const [],
  });

  static const leer = Ergebnis(
    auswertung: Auswertung.leer,
    kurven: [],
    einzelverlaeufe: [],
    throttling: [],
    ladekurve: [],
    aggregate: [],
    leistung: [],
    rohPunkte: 0,
  );

  bool get istLeer => auswertung.kennzahlen.isEmpty;

  /// Liegen ueberhaupt Leerlaufdaten vor? Ohne sie bleiben die Auswertungen
  /// leer, die auf ihnen aufbauen — die Oberflaeche zeigt dann einen Hinweis
  /// statt eines leeren Diagramms.
  bool get hatRuhedaten => ruhePunkte > 0;

  /// Liegen ueberhaupt Ladeort-Fixe vor?
  bool get hatOrte => orte.isNotEmpty;

  /// Die Rohmesspunkte zu einer Kennzahlenzeile.
  ///
  /// Kennzahlen und Sessions liegen parallel — dieselbe Position beschreibt
  /// dieselbe Ladung. So kommt die Einzelansicht an den Verlauf, ohne dass die
  /// Analyse etwas Zusaetzliches speichern muesste.
  Session? sessionZu(Kennzahlen kennzahl) {
    final index = auswertung.kennzahlen.indexOf(kennzahl);
    return index < 0 ? null : auswertung.sessions[index];
  }

  /// Die mittlere Kurve einer Ladeart, falls es genug Sessions dafuer gab.
  Kurve? kurveVon(int typ) {
    for (final kurve in kurven) {
      if (kurve.typ == typ) return kurve;
    }
    return null;
  }

  /// Alle vorkommenden Ladearten, aufsteigend sortiert.
  List<int> get typen {
    final menge = auswertung.kennzahlen.map((k) => k.typ).toSet().toList();
    menge.sort();
    return menge;
  }
}

/// Liest CSV-Dateien in einen [Bestand].
///
/// [dateien] bildet Dateiname auf Dateiinhalt ab. Erkannt werden
/// `ChargingLog_<Typ>_<MM>_<JJJJ>.csv`, `Ruhe_<MM>_<JJJJ>.csv` und
/// `Standorte_<MM>_<JJJJ>.csv`; alles andere wird uebersprungen.
Bestand bestandAusDateien(Map<String, String> dateien) => Bestand(
  ladungen: roheSessions(dateien),
  ruhe: ruhePunkte(dateien),
  orte: standortpunkte(dateien),
);

/// Fuehrt die komplette Auswertung ueber CSV-Dateien durch — der Weg des
/// Golden-Tests und der Desktop-Variante.
Ergebnis auswerten(Map<String, String> dateien) =>
    auswertenBestand(bestandAusDateien(dateien));

/// Fuehrt die komplette Auswertung durch.
///
/// Die Reihenfolge der Schritte entspricht `auswertung.py`: einlesen,
/// bereinigen, Kennzahlen je Session, dann die Aggregationen.
Ergebnis auswertenBestand(Bestand bestand) {
  final roh = bestand.ladungen;
  var rohPunkte = 0;
  for (final s in roh) {
    rohPunkte += s.laenge;
  }

  final bereinigt = bereinigeSessions(roh);
  final auswertung = berechneKennzahlen(bereinigt);

  // Die Leerlaufreihe laeuft neben der Ladeauswertung her: Sie hat keine
  // Sessions und geht in keine der bestehenden Kennzahlen ein. Verknuepft wird
  // erst dort, wo beides zusammengehoert — Abkuehlung nach einer Ladung und
  // Waerme ueber den ganzen Tag.
  final ruhe = bestand.ruhe;
  final phasen = abkuehlungen(ruhe, auswertung.sessions);

  // Genauso nebenher: Die Ladeort-Fixe werden nur zu Orten geclustert.
  final orte = ladeorte(bestand.orte);

  return Ergebnis(
    auswertung: auswertung,
    kurven: mittlereSessions(auswertung),
    einzelverlaeufe: einzelverlaeufe(auswertung),
    throttling: throttlingBins(auswertung),
    ladekurve: ladekurveBins(auswertung),
    leistung: leistungBins(auswertung),
    waermeProStrom: waermeProStromBins(auswertung),
    aggregate: aggregiere(auswertung.kennzahlen),
    rohPunkte: rohPunkte,
    abkuehlung: abkuehlungJeTyp(phasen),
    abkuehlungInsgesamt: abkuehlungGesamt(phasen),
    nutzung: nutzungsprofil(ruhe, auswertung.sessions, auswertung.kennzahlen),
    kapazitaet: schaetzeKapazitaet(auswertung.sessions),
    verbrauch: berechneVerbrauch(ruhe, roh),
    waerme: waermeNachUrsache(ruhe, auswertung.sessions),
    bildschirm: bildschirmBeimLaden(auswertung.sessions),
    ruhePunkte: ruhe.length,
    orte: orte,
  );
}
