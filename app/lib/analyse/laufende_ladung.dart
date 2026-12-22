/// Die gerade laufende Ladung als auswertbare Session.
///
/// Der Dienst schreibt jeden Punkt sofort in die Datenbank; die Oberflaeche
/// liest die Punkte der laufenden Ladung dort und schickt sie durch dieselbe
/// Kennzahlenrechnung wie eine abgeschlossene. So bekommt sie dieselbe
/// Ansicht, ohne eine zweite Darstellung. Dieselbe Funktion dient auch fuer
/// einzelne Ladungen aus der Liste, die zu kurz fuer die Auswertung waren.
///
/// Die Kennzahlen sind dabei ausdruecklich vorlaeufig. Eine Ladung, die noch
/// laeuft, hat keine Enddaten; alles, was aus dem bisherigen Verlauf folgt,
/// aendert sich mit jedem Messpunkt weiter.
library;

import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import 'konstanten.dart';
import 'pipeline.dart';

/// Verlauf und Kennzahlen der laufenden Ladung.
class LaufendeLadung {
  final Session session;
  final Kennzahlen kennzahlen;

  const LaufendeLadung({required this.session, required this.kennzahlen});
}

/// Baut aus den Punkten einer Ladung eine Session samt Kennzahlen.
///
/// Gibt `null` zurueck, solange zu wenige Punkte vorliegen — dieselbe Grenze
/// wie in der Auswertung. Vorher zeigt eine Kurve ohnehin nichts, was man
/// lesen koennte, und die Kennzahlen waeren reines Rauschen.
LaufendeLadung? laufendeLadung(List<Messpunkt> punkte, int typ) {
  if (punkte.length < minSamples) return null;

  // Nicht bereinigen und nicht nach Luecken trennen: Was der Dienst haelt,
  // ist per Definition eine einzige, zusammenhaengende Ladung. Die Trennung
  // in `sessionsAus` dient dem Einlesen ganzer Dateien.
  final start = punkte.first.zeit;
  final tMin = [
    for (final p in punkte) p.zeit.difference(start).inSeconds / 60.0,
  ];
  final session = Session(typ: typ, punkte: punkte, tMin: tMin);

  final auswertung = berechneKennzahlen([session]);
  if (auswertung.kennzahlen.isEmpty) return null;
  return LaufendeLadung(
    session: auswertung.sessions.first,
    kennzahlen: auswertung.kennzahlen.first,
  );
}
