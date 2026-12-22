/// Fasst Ladeort-Fixe zu Orten zusammen — "Zuhause", "Büro", bevor ihnen
/// jemand einen Namen gibt.
///
/// Kein `GeofencingClient` und keine Android-Geofences: Die Bildung passiert
/// rein rechnerisch ueber alle bereits aufgezeichneten Fixe, genau wie die
/// uebrige Analyse-Schicht. Das haelt sie ohne Flutter- oder Android-Bezug
/// unit-testbar (siehe `ARCHITEKTUR.md`, Abschnitt "Die App").
///
/// **Adaptiv** heisst hier: Der Radius, innerhalb dessen ein neuer Fix noch
/// zu einem bestehenden Ort gehoert, schrumpft mit der Anzahl bereits
/// gesammelter Fixe an diesem Ort (siehe [radiusFuerAnzahl]). Ein einzelner
/// Fix traegt viel GPS-/WLAN-Rauschen und braucht einen grosszuegigen Radius,
/// um bei der naechsten Ladung am selben Ort nicht faelschlich einen zweiten
/// Ort zu eroeffnen. Mit jedem weiteren Fix wird die Lage sicherer, und die
/// Grenze zum naechsten echten Ort darf enger gezogen werden.
///
/// Verarbeitet wird **chronologisch** (die Eingabe kommt bereits sortiert aus
/// `standort.dart`): Ein neuer Fix geht an den naechstgelegenen bestehenden
/// Ort, dessen aktueller Radius ihn noch einschliesst, sonst eroeffnet er
/// einen neuen. Dass ein spaeter Fix knapp aus dem inzwischen geschrumpften
/// Radius faellt und einen zweiten Ort in unmittelbarer Naehe erzeugt, ist
/// eine bewusst in Kauf genommene Nebenwirkung — Zusammenlegen ist eine
/// UI-Entscheidung (Umbenennen/Zusammenfuehren), keine, die der Algorithmus
/// stillschweigend treffen sollte.
library;

import 'dart:math' as math;

import '../model/standort.dart';

/// Ein Cluster aus nahe beieinander liegenden Ladeort-Fixen.
class Ladeort {
  /// Schwerpunkt aller zugeordneten Fixe.
  final double breite;
  final double laenge;

  final int anzahlFixe;
  final DateTime ersterFix;
  final DateTime letzterFix;

  /// Wie oft welche Ladeart an diesem Ort aufgezeichnet wurde. Ohne
  /// Ladeart-0-Fixe — die tragen keine brauchbare Zuordnung.
  final Map<int, int> ladeartHaeufigkeit;

  const Ladeort({
    required this.breite,
    required this.laenge,
    required this.anzahlFixe,
    required this.ersterFix,
    required this.letzterFix,
    required this.ladeartHaeufigkeit,
  });

  /// Aktueller Radius dieses Orts — schrumpft mit [anzahlFixe].
  double get radiusM => radiusFuerAnzahl(anzahlFixe);

  /// Stabiler Schluessel, um einen selbst vergebenen Namen wiederzufinden.
  ///
  /// Es gibt keine feste Orts-ID wie bei der Ladeart-Nummer: Orte entstehen
  /// bei jedem Lauf frisch aus allen Fixen, und der Schwerpunkt wandert mit
  /// jedem neuen Fix ein Stueck. Gerundet auf drei Nachkommastellen (rund
  /// 111 m) bleibt der Schluessel ueber diese Wanderung hinweg stabil, ist
  /// aber immer noch deutlich feiner als der Mindestabstand zweier
  /// verschiedener Orte (siehe [radiusMinM]) — zwei echte Orte bekommen also
  /// nie denselben Schluessel.
  String get schluessel =>
      '${breite.toStringAsFixed(3)},${laenge.toStringAsFixed(3)}';

  /// Die an diesem Ort am haeufigsten genutzte Ladeart, 0 wenn keine bekannt.
  int get haeufigsteLadeart {
    if (ladeartHaeufigkeit.isEmpty) return 0;
    var bester = 0;
    var besteAnzahl = 0;
    for (final eintrag in ladeartHaeufigkeit.entries) {
      if (eintrag.value > besteAnzahl) {
        bester = eintrag.key;
        besteAnzahl = eintrag.value;
      }
    }
    return bester;
  }
}

/// Grosszuegiger Startradius fuer einen Ort mit nur einem Fix.
///
/// 150 m deckt die ueblichen Ausreisser einer netzwerkbasierten Ortung in
/// Gebaeuden ab (siehe `Standortleser.kt`) — ohne diese Grosszuegigkeit
/// wuerde dieselbe Ladestelle bei der naechsten Ladung leicht als zweiter Ort
/// erscheinen, nur weil der erste Fix ungenau war.
const radiusStartM = 150.0;

/// Radius, unter den kein Ort schrumpft.
///
/// Selbst mit sehr vielen Fixen ist ein einzelner Raum nicht praeziser als
/// das — darunter wuerde aus GPS-Rauschen an ein und demselben Ort staendig
/// ein neuer Ort entstehen.
const radiusMinM = 20.0;

/// Radius, ab dem ein neuer Fix noch zu einem bestehenden Ort gehoert.
///
/// Die Wurzel sorgt fuer ein Abklingen, das am Anfang schnell und danach
/// immer langsamer geht: Von 1 auf 4 Fixe halbiert sich der Radius, von 4 auf
/// 16 nochmal — aber von 16 auf 64 nur noch einmal mehr statt weiter im
/// selben Tempo zu schrumpfen. Genau das passt zur Unsicherheit eines
/// Mittelwerts, der sich mit mehr Stuetzstellen immer langsamer verbessert.
double radiusFuerAnzahl(int anzahlFixe) {
  if (anzahlFixe <= 1) return radiusStartM;
  return math.max(radiusMinM, radiusStartM / math.sqrt(anzahlFixe));
}

/// Erdradius fuer die Abstandsberechnung, Mittelwert nach WGS84.
const _erdradiusM = 6371000.0;

/// Abstand zweier Koordinaten in Metern (Haversine).
///
/// Auf den hier relevanten Entfernungen — Meter bis wenige Kilometer — sind
/// Erdkruemmung und Ellipsoid-Abplattung ohne jede praktische Bedeutung; die
/// Kugel-Naeherung genuegt.
double abstandMeter(
  double breite1,
  double laenge1,
  double breite2,
  double laenge2,
) {
  final phi1 = breite1 * math.pi / 180;
  final phi2 = breite2 * math.pi / 180;
  final dPhi = (breite2 - breite1) * math.pi / 180;
  final dLambda = (laenge2 - laenge1) * math.pi / 180;

  final a =
      math.sin(dPhi / 2) * math.sin(dPhi / 2) +
      math.cos(phi1) *
          math.cos(phi2) *
          math.sin(dLambda / 2) *
          math.sin(dLambda / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return _erdradiusM * c;
}

/// Bildet Orte aus einer Liste von Ladeort-Fixen.
///
/// Erwartet die Fixe **chronologisch sortiert** — genau das liefert
/// [standortpunkte] aus `standort.dart`.
List<Ladeort> ladeorte(List<Standortpunkt> punkte) {
  final aufbauten = <_ClusterAufbau>[];

  for (final punkt in punkte) {
    _ClusterAufbau? bester;
    var besterAbstand = double.infinity;

    for (final aufbau in aufbauten) {
      final abstand = abstandMeter(
        punkt.breite,
        punkt.laenge,
        aufbau.breite,
        aufbau.laenge,
      );
      if (abstand <= radiusFuerAnzahl(aufbau.anzahlFixe) &&
          abstand < besterAbstand) {
        bester = aufbau;
        besterAbstand = abstand;
      }
    }

    if (bester != null) {
      bester.hinzufuegen(punkt);
    } else {
      aufbauten.add(_ClusterAufbau(punkt));
    }
  }

  return [for (final aufbau in aufbauten) aufbau.alsLadeort()];
}

/// Veraenderlicher Zwischenstand eines Orts waehrend des Einlesens.
///
/// Getrennt vom unveraenderlichen [Ladeort]: Der Schwerpunkt wandert mit
/// jedem neuen Fix, und ein neues Objekt je Fix waere nur unnoetiger
/// Speicherdruck bei zehntausenden Punkten.
class _ClusterAufbau {
  double breite;
  double laenge;
  int anzahlFixe;
  DateTime ersterFix;
  DateTime letzterFix;
  final Map<int, int> ladeartHaeufigkeit;

  _ClusterAufbau(Standortpunkt punkt)
    : breite = punkt.breite,
      laenge = punkt.laenge,
      anzahlFixe = 1,
      ersterFix = punkt.zeit,
      letzterFix = punkt.zeit,
      ladeartHaeufigkeit = punkt.typ > 0 ? {punkt.typ: 1} : {};

  void hinzufuegen(Standortpunkt punkt) {
    // Laufender Mittelwert statt aller Einzelpunkte gemerkt: Der Schwerpunkt
    // ist alles, was fuer Abstand und weitere Zuordnung gebraucht wird.
    breite = (breite * anzahlFixe + punkt.breite) / (anzahlFixe + 1);
    laenge = (laenge * anzahlFixe + punkt.laenge) / (anzahlFixe + 1);
    anzahlFixe++;

    if (punkt.zeit.isBefore(ersterFix)) ersterFix = punkt.zeit;
    if (punkt.zeit.isAfter(letzterFix)) letzterFix = punkt.zeit;
    if (punkt.typ > 0) {
      ladeartHaeufigkeit[punkt.typ] = (ladeartHaeufigkeit[punkt.typ] ?? 0) + 1;
    }
  }

  Ladeort alsLadeort() => Ladeort(
    breite: breite,
    laenge: laenge,
    anzahlFixe: anzahlFixe,
    ersterFix: ersterFix,
    letzterFix: letzterFix,
    ladeartHaeufigkeit: Map.of(ladeartHaeufigkeit),
  );
}
