/// Was das Geraet ohne Ladegeraet verbraucht — mit und ohne Bildschirm.
///
/// Nur beim Entladen moeglich: Dann ist der Akkustrom der ganze Verbrauch.
/// Beim Laden misst Android die Differenz aus Zufluss und Eigenverbrauch, und
/// die beiden lassen sich nicht trennen.
///
/// ## Warum ueber den Ladestand und nicht ueber den Strom
///
/// Um den Strom zu lesen, muss das Geraet wach sein. Der Momentanwert bei
/// ausgeschaltetem Bildschirm zeigt deshalb nie den Tiefschlaf, sondern immer
/// den Augenblick des Aufwachens. Der Ladestand dagegen faellt um das, was
/// wirklich verbraucht wurde. Er kommt zwar in ganzen Prozent, doch ueber
/// viele Phasen gleicht sich das aus: Jeder Prozentsprung faellt mit genau der
/// Wahrscheinlichkeit in eine Phase, mit der sie am Verbrauch beteiligt ist.
library;

import '../model/messpunkt.dart';

/// Laengste Luecke, die noch einem Zustand zugerechnet wird.
///
/// Viel laenger als sonst in der App, und das ist richtig: Solange das Geraet
/// wach ist, faellt spaetestens alle fuenf Minuten ein Punkt. Eine laengere
/// Luecke heisst, dass es schlief — der Bildschirm war also aus. Jenseits von
/// drei Stunden ist eher der Dienst gestorben.
const verbrauchMaxLueckeAusMin = 180.0;

/// Bei eingeschaltetem Bildschirm schlaeft nichts; dort gilt die uebliche
/// Grenze.
const verbrauchMaxLueckeAnMin = 10.0;

/// Darunter ist eine Rate Zufall: Zeit und verbrauchte Prozentpunkte.
const verbrauchMinStunden = 2.0;
const verbrauchMinProzent = 10.0;

/// Summen ueber alle Phasen eines Bildschirmzustands.
class Verbrauchsanteil {
  final double stunden;

  /// Verbrauchte Prozentpunkte.
  final double prozent;

  const Verbrauchsanteil({required this.stunden, required this.prozent});

  static const leer = Verbrauchsanteil(stunden: 0, prozent: 0);

  bool get genug =>
      stunden >= verbrauchMinStunden && prozent >= verbrauchMinProzent;

  double get prozentProStunde => prozent / stunden;

  /// Hochgerechnete Laufzeit von 100 auf 0 %.
  double get laufzeitStunden => 100 / prozentProStunde;

  /// Mittlere Leistung, wenn die Kapazitaet bekannt ist.
  double? leistungW(double? kapazitaetMah, double spannungV) =>
      kapazitaetMah == null
      ? null
      : prozentProStunde / 100 * kapazitaetMah / 1000 * spannungV;
}

class Verbrauch {
  final Verbrauchsanteil an;
  final Verbrauchsanteil aus;

  const Verbrauch({required this.an, required this.aus});

  static const leer = Verbrauch(
    an: Verbrauchsanteil.leer,
    aus: Verbrauchsanteil.leer,
  );

  /// Beide Zustaende belastbar? Nur dann ist der Vergleich einer.
  bool get genug => an.genug && aus.genug;

  /// So, wie das Geraet tatsaechlich benutzt wird.
  Verbrauchsanteil get gesamt => Verbrauchsanteil(
    stunden: an.stunden + aus.stunden,
    prozent: an.prozent + aus.prozent,
  );

  /// Welcher Teil des Verbrauchs bei eingeschaltetem Bildschirm anfiel (0–1).
  double get anteilAn => an.prozent / gesamt.prozent;

  /// Welcher Teil der Zeit der Bildschirm an war (0–1).
  double get zeitanteilAn => an.stunden / gesamt.stunden;
}

/// [sessions] sind die **rohen** Ladungen: Auch eine, die fuer die Auswertung
/// zu kurz ist, unterbricht das Entladen.
Verbrauch berechneVerbrauch(List<Messpunkt> ruhe, List<Session> sessions) {
  final strahl = <({Messpunkt p, bool laedt})>[
    for (final p in ruhe) (p: p, laedt: false),
    for (final s in sessions)
      for (final p in s.punkte) (p: p, laedt: true),
  ]..sort((a, b) => a.p.zeit.compareTo(b.p.zeit));

  final stunden = {true: 0.0, false: 0.0};
  final prozent = {true: 0.0, false: 0.0};
  for (var i = 0; i < strahl.length - 1; i++) {
    final a = strahl[i];
    final b = strahl[i + 1];
    // Der Dienst schreibt bei jedem Bildschirmwechsel einen Punkt. Der Zustand
    // am Anfang gilt deshalb fuer das ganze Intervall.
    final an = a.p.bildschirmAn;
    if (a.laedt || an == null) continue;

    final min = b.p.zeit.difference(a.p.zeit).inMilliseconds / 60000.0;
    final grenze = an ? verbrauchMaxLueckeAnMin : verbrauchMaxLueckeAusMin;
    if (min <= 0 || min > grenze) continue;

    // Um ein Prozent darf die Anzeige zurueckspringen (sie erholt sich nach
    // Last), und das wird gegengerechnet. Mehr heisst: Da wurde geladen, ohne
    // dass es aufgezeichnet ist.
    final gefallen = a.p.soc - b.p.soc;
    if (gefallen < -1) continue;

    stunden[an] = stunden[an]! + min / 60;
    prozent[an] = prozent[an]! + gefallen;
  }
  return Verbrauch(
    an: Verbrauchsanteil(stunden: stunden[true]!, prozent: prozent[true]!),
    aus: Verbrauchsanteil(stunden: stunden[false]!, prozent: prozent[false]!),
  );
}
