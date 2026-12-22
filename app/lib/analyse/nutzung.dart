/// Wie der Akku benutzt wird — und was die Alterungsforschung dazu sagt.
///
/// Die App vergleicht bisher Ladegeraete. Das beantwortet aber nur einen Teil
/// der Frage, um die es eigentlich geht: Wie schnell altert dieser Akku, und
/// woran liegt es? Ein Ladepad mit Luefter nuetzt wenig, wenn das Geraet die
/// halbe Nacht bei 100 % am Kabel haengt.
///
/// ## Woran sich die Auswertung orientiert
///
/// Fuer Lithium-Ionen-Zellen sind fuenf Einflussgroessen gut belegt und
/// vielfach repliziert:
///
/// 1. **Temperatur.** Die kalendarische Alterung folgt naeherungsweise einer
///    Arrhenius-Beziehung — pro 10 K etwa doppelte Rate. Nach unten gilt das
///    aber **nicht** beliebig: Unterhalb von etwa 20–25 °C nimmt beim *Laden*
///    das Lithium-Plating zu, sodass die Gesamtalterung ein Minimum um
///    Raumtemperatur hat (Waldmann u. a., J. Power Sources 262, 2014).
/// 2. **Ladestand im Ruhezustand.** Kalendarische Alterung steigt deutlich mit
///    dem Ladestand; hohe Ladestaende ueber lange Zeit sind der teuerste Teil
///    (Keil u. a., J. Electrochem. Soc. 163, 2016).
/// 3. **Entladetiefe.** Flache Zyklen liefern ein Vielfaches der
///    Aequivalent-Vollzyklen tiefer Zyklen.
/// 4. **Ladeleistung.** Hohe C-Raten beschleunigen die Alterung, besonders bei
///    niedriger Temperatur.
/// 5. **Umschlag.** Wie viel insgesamt geladen wurde, gerechnet in
///    Vollladungen.
///
/// ## Was diese Datei bewusst **nicht** tut
///
/// Sie schaetzt keine Kapazitaet — das tut `kapazitaet.dart`, samt den Grenzen
/// dieser Schaetzung. Und sie vergibt keine Gesamtnote:
/// Die Gewichtung der fuenf Faktoren gegeneinander ist nicht belegt, eine Zahl
/// daraus waere erfunden. Jeder Faktor steht deshalb fuer sich.
library;

import 'dart:math' as math;

import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import 'statistik.dart';

// ------------------------------------------------------------ Konstanten

/// Laengstes Intervall, das noch als "erfasst" zaehlt.
///
/// Ueber eine laengere Luecke ist unbekannt, was passiert ist — sie einfach
/// mit dem letzten Wert zu fuellen wuerde die Zeitbilanz verfaelschen. Sie
/// zaehlt deshalb gar nicht mit, und die Abdeckung sagt, wie viel dadurch
/// fehlt.
const maxIntervallMin = 10.0;

/// Aktivierungsenergie der kalendarischen Alterung in J/mol.
///
/// 52,9 kJ/mol ist genau der Wert, bei dem sich die Rate je 10 K um
/// Raumtemperatur verdoppelt — die gaengige Faustregel. Er liegt mitten im
/// Bereich, der in Alterungsstudien gemessen wird (etwa 40–60 kJ/mol).
const arrheniusEaJmol = 52900.0;

/// Allgemeine Gaskonstante in J/(mol·K).
const gaskonstante = 8.314;

/// Bezugstemperatur der effektiven Temperatur in °C.
const bezugstemperaturC = 25.0;

/// Grenze, ab der ein Ladestand als "hoch" gilt.
///
/// 80 % ist die Schwelle, die auch Geraetehersteller fuer ihren Akkuschutz
/// waehlen — oberhalb steigt die kalendarische Alterung merklich.
const hoherLadestandProzent = 80.0;

/// Grenze, unter der ein Ladestand als "niedrig" gilt.
///
/// Bewusst **nicht** als Gegenstueck zur oberen Grenze gedacht: Kalendarisch
/// altert ein Akku bei niedrigem Ladestand langsamer, nicht schneller -- neue
/// Zellen werden genau deshalb halb geladen gelagert. Was haeufiges Leerfahren
/// wirklich kostet, steckt in der Entladetiefe und im Umschlag.
const niedrigerLadestandProzent = 20.0;

/// Ab hier gilt Laden als zu kalt: Unterhalb steigt das Risiko, dass sich
/// metallisches Lithium auf der Anode abscheidet statt einzulagern.
const zuKaltLadenC = 10.0;

/// Und ab hier als zu warm.
const zuWarmLadenC = 35.0;

/// Mindestens so viel Ladestandsaenderung, damit ein Auf oder Ab als eigener
/// Zyklus zaehlt. Darunter ist es das Zittern der Anzeige.
const _minHubProzent = 3.0;

/// So viele Stunden Aufzeichnung braucht es fuer ein Profil.
///
/// Darunter haengt jede Zahl an ein paar Stunden Zufall. Ein Tag ist die
/// unterste Grenze, ab der die Tag-Nacht-Verteilung ueberhaupt abgebildet ist.
const minStundenFuerProfil = 24.0;

// ------------------------------------------------------------ Ergebnisse

/// Wie lange der Akku in einem Ladestandsbereich lag.
class Ladestandsfach {
  /// Untere Grenze in Prozent, einschliesslich.
  final double von;

  /// Obere Grenze in Prozent, ausschliesslich (100 zaehlt zum obersten Fach).
  final double bis;

  final double stunden;

  const Ladestandsfach({
    required this.von,
    required this.bis,
    required this.stunden,
  });
}

/// Wie eine Einflussgroesse einzuordnen ist.
enum Einordnung { schonend, ueblich, erhoeht, unguenstig }

/// Das vollstaendige Nutzungsprofil.
class Nutzungsprofil {
  /// Zeitraum zwischen erstem und letztem Messpunkt.
  final double zeitraumStunden;

  /// Davon tatsaechlich durch Messpunkte abgedeckt.
  final double erfassteStunden;

  /// Lag zu dieser Zeit eine Ladung an?
  final double ladeStunden;

  final List<Ladestandsfach> ladestand;

  /// Effektive Temperatur in °C: die konstante Temperatur, die nach Arrhenius
  /// dieselbe kalendarische Alterung ergaebe wie der gemessene Verlauf.
  final double effektiveTemperaturC;

  /// Zeitgewichtete mittlere Temperatur — zum Vergleich mit der effektiven.
  final double mittlereTemperaturC;

  /// Aufgeladene Menge, in Vollladungen gerechnet.
  final double vollladungen;

  /// Entladetiefen der einzelnen Entladungen in Prozentpunkten.
  final List<double> entladetiefen;

  /// Ladeleistung als C-Rate (1 C = in einer Stunde von 0 auf 100 %).
  final List<double> cRaten;

  /// Anteil der Ladezeit unterhalb [zuKaltLadenC].
  final double ladenZuKaltAnteil;

  /// Anteil der Ladezeit oberhalb [zuWarmLadenC].
  final double ladenZuWarmAnteil;

  const Nutzungsprofil({
    required this.zeitraumStunden,
    required this.erfassteStunden,
    required this.ladeStunden,
    required this.ladestand,
    required this.effektiveTemperaturC,
    required this.mittlereTemperaturC,
    required this.vollladungen,
    required this.entladetiefen,
    required this.cRaten,
    required this.ladenZuKaltAnteil,
    required this.ladenZuWarmAnteil,
  });

  /// Wie viel des Zeitraums die Messpunkte wirklich abdecken.
  ///
  /// Die wichtigste Zahl des ganzen Profils. Ohne Leerlaufaufzeichnung deckt
  /// sie nur die Ladezeit ab — dann steht in "Zeit ueber 40 °C" eben nicht die
  /// Wahrheit ueber den Tag, sondern die ueber die Ladevorgaenge. Alles andere
  /// waere ohne diese Zahl nicht ehrlich lesbar.
  double get abdeckung =>
      zeitraumStunden <= 0 ? 0 : erfassteStunden / zeitraumStunden;

  double get tage => erfassteStunden / 24;

  /// Aufgeladene Menge je Tag, hochgerechnet auf ein Jahr.
  double get vollladungenProJahr => tage <= 0 ? 0 : vollladungen / tage * 365;

  /// Anteil der erfassten Zeit ueber [hoherLadestandProzent].
  double get anteilHoherLadestand {
    if (erfassteStunden <= 0) return 0;
    final hoch = ladestand
        .where((f) => f.von >= hoherLadestandProzent)
        .fold(0.0, (s, f) => s + f.stunden);
    return hoch / erfassteStunden;
  }

  /// Anteil der erfassten Zeit unter [niedrigerLadestandProzent].
  ///
  /// Wird gezeigt, aber nicht als Mangel gewertet. Siehe die Begruendung an
  /// der Konstanten.
  double get anteilNiedrigerLadestand {
    if (erfassteStunden <= 0) return 0;
    final tief = ladestand
        .where((f) => f.bis <= niedrigerLadestandProzent)
        .fold(0.0, (s, f) => s + f.stunden);
    return tief / erfassteStunden;
  }

  double? get medianEntladetiefe =>
      entladetiefen.isEmpty ? null : median(entladetiefen);

  double? get cRateMedian => cRaten.isEmpty ? null : median(cRaten);

  double? get cRateHoch => cRaten.isEmpty ? null : quantil(cRaten, 0.95);

  // -- Einordnungen ------------------------------------------------------
  //
  // Die Schwellen sind Orientierung, keine Naturkonstanten. Sie folgen dem,
  // was in Alterungsstudien als guenstig oder unguenstig auffaellt, und sind
  // bewusst grob: Eine feinere Abstufung waere Scheingenauigkeit.

  Einordnung get temperaturEinordnung => switch (effektiveTemperaturC) {
    < 25 => Einordnung.schonend,
    < 30 => Einordnung.ueblich,
    < 35 => Einordnung.erhoeht,
    _ => Einordnung.unguenstig,
  };

  Einordnung get ladestandEinordnung => switch (anteilHoherLadestand) {
    < 0.2 => Einordnung.schonend,
    < 0.4 => Einordnung.ueblich,
    < 0.6 => Einordnung.erhoeht,
    _ => Einordnung.unguenstig,
  };

  Einordnung get umschlagEinordnung => switch (vollladungenProJahr) {
    < 200 => Einordnung.schonend,
    < 400 => Einordnung.ueblich,
    < 600 => Einordnung.erhoeht,
    _ => Einordnung.unguenstig,
  };

  Einordnung? get entladetiefeEinordnung => switch (medianEntladetiefe) {
    null => null,
    final t when t < 30 => Einordnung.schonend,
    final t when t < 60 => Einordnung.ueblich,
    final t when t < 80 => Einordnung.erhoeht,
    _ => Einordnung.unguenstig,
  };

  Einordnung? get ladeleistungEinordnung => switch (cRateHoch) {
    null => null,
    final c when c < 0.5 => Einordnung.schonend,
    final c when c < 1.0 => Einordnung.ueblich,
    final c when c < 1.5 => Einordnung.erhoeht,
    _ => Einordnung.unguenstig,
  };
}

// ------------------------------------------------------------ Berechnung

/// Ein Punkt des zusammengefuehrten Zeitstrahls.
typedef _Punkt = ({DateTime zeit, double temp, double soc, bool laedt});

/// Baut das Nutzungsprofil aus Lade- und Leerlaufdaten.
///
/// Gibt `null` zurueck, solange zu wenig zusammengekommen ist — lieber kein
/// Profil als eines, das aus drei Stunden Zufall eine Aussage macht.
Nutzungsprofil? nutzungsprofil(
  List<Messpunkt> ruhe,
  List<Session> sessions,
  List<Kennzahlen> kennzahlen,
) {
  final strahl = <_Punkt>[
    for (final p in ruhe)
      (zeit: p.zeit, temp: p.temp, soc: p.soc, laedt: false),
    for (final s in sessions)
      for (final p in s.punkte)
        (zeit: p.zeit, temp: p.temp, soc: p.soc, laedt: true),
  ];
  if (strahl.length < 2) return null;
  strahl.sort((a, b) => a.zeit.compareTo(b.zeit));

  final faecher = <({double von, double bis})>[
    (von: 0, bis: 20),
    (von: 20, bis: 50),
    (von: 50, bis: 80),
    (von: 80, bis: 95),
    (von: 95, bis: 101),
  ];
  final proFach = {for (final f in faecher) f: 0.0};

  var erfasstMin = 0.0;
  var ladeMin = 0.0;
  var zuKaltMin = 0.0;
  var zuWarmMin = 0.0;
  var tempSumme = 0.0;
  // Aufsummiert wird die **Rate**, nicht die Temperatur: Der Mittelwert einer
  // exponentiellen Groesse ist nicht die Exponentialfunktion des Mittelwerts.
  // Zwei Stunden bei 40 °C wiegen mehr als vier bei 25 °C, und genau das geht
  // verloren, wenn man erst mittelt und dann einsetzt.
  var rateSumme = 0.0;

  for (var i = 0; i < strahl.length - 1; i++) {
    final a = strahl[i];
    final dauer = strahl[i + 1].zeit.difference(a.zeit).inSeconds / 60.0;
    if (dauer <= 0 || dauer > maxIntervallMin) continue;

    erfasstMin += dauer;
    tempSumme += a.temp * dauer;
    rateSumme += _alterungsrate(a.temp) * dauer;

    for (final f in faecher) {
      if (a.soc >= f.von && a.soc < f.bis) {
        proFach[f] = proFach[f]! + dauer;
        break;
      }
    }

    if (a.laedt) {
      ladeMin += dauer;
      if (a.temp < zuKaltLadenC) zuKaltMin += dauer;
      if (a.temp > zuWarmLadenC) zuWarmMin += dauer;
    }
  }

  if (erfasstMin / 60 < minStundenFuerProfil) return null;

  final zeitraumStunden =
      strahl.last.zeit.difference(strahl.first.zeit).inSeconds / 3600.0;

  return Nutzungsprofil(
    zeitraumStunden: zeitraumStunden,
    erfassteStunden: erfasstMin / 60,
    ladeStunden: ladeMin / 60,
    ladestand: [
      for (final f in faecher)
        Ladestandsfach(von: f.von, bis: f.bis, stunden: proFach[f]! / 60),
    ],
    effektiveTemperaturC: _ausRate(rateSumme / erfasstMin),
    mittlereTemperaturC: tempSumme / erfasstMin,
    vollladungen: _vollladungen(strahl),
    entladetiefen: _entladetiefen(strahl),
    cRaten: _cRaten(kennzahlen),
    ladenZuKaltAnteil: ladeMin <= 0 ? 0 : zuKaltMin / ladeMin,
    ladenZuWarmAnteil: ladeMin <= 0 ? 0 : zuWarmMin / ladeMin,
  );
}

/// Relative Alterungsrate bei [grad], bezogen auf [bezugstemperaturC].
double _alterungsrate(double grad) {
  final t = grad + 273.15;
  final tRef = bezugstemperaturC + 273.15;
  return math.exp(arrheniusEaJmol / gaskonstante * (1 / tRef - 1 / t));
}

/// Die Umkehrung: Welche konstante Temperatur ergaebe diese Rate?
double _ausRate(double rate) {
  if (rate <= 0) return bezugstemperaturC;
  final tRef = bezugstemperaturC + 273.15;
  final t = 1 / (1 / tRef - math.log(rate) * gaskonstante / arrheniusEaJmol);
  return t - 273.15;
}

/// Aufgeladene Menge, in Vollladungen gerechnet.
///
/// Summiert wird nur, was **hinzukommt**; 100 Prozentpunkte sind eine
/// Vollladung. Zwei Ladungen von 50 auf 100 % zaehlen damit als eine — genau
/// so, wie ein Akku die Belastung sieht.
double _vollladungen(List<_Punkt> strahl) {
  var summe = 0.0;
  for (var i = 0; i < strahl.length - 1; i++) {
    final dauer =
        strahl[i + 1].zeit.difference(strahl[i].zeit).inSeconds / 60.0;
    if (dauer <= 0 || dauer > maxIntervallMin) continue;
    final delta = strahl[i + 1].soc - strahl[i].soc;
    if (delta > 0) summe += delta;
  }
  return summe / 100;
}

/// Die Tiefen der einzelnen Entladungen in Prozentpunkten.
///
/// Gesucht ist der Weg von einem Hoch- zu einem Tiefpunkt. Kleine Bewegungen
/// unter [_minHubProzent] gelten als Zittern der Anzeige und beenden eine
/// Entladung nicht — sonst zerfiele jede Nacht in ein Dutzend Miniaturzyklen.
List<double> _entladetiefen(List<_Punkt> strahl) {
  final tiefen = <double>[];
  var hoch = strahl.first.soc;
  var tief = strahl.first.soc;
  var faellt = false;

  for (final p in strahl.skip(1)) {
    if (p.soc <= tief) {
      tief = p.soc;
      faellt = true;
      continue;
    }
    // Es geht wieder aufwaerts. Erst wenn der Anstieg nennenswert ist, gilt
    // die Entladung als beendet.
    if (faellt && p.soc - tief >= _minHubProzent) {
      if (hoch - tief >= _minHubProzent) tiefen.add(hoch - tief);
      hoch = p.soc;
      tief = p.soc;
      faellt = false;
      continue;
    }
    if (!faellt && p.soc > hoch) hoch = p.soc;
  }
  // Die letzte, noch laufende Entladung bleibt draussen: Sie ist nicht fertig.
  return tiefen;
}

/// Ladeleistung als C-Rate, eine je Ladung.
///
/// 1 C heisst: in einer Stunde von 0 auf 100 %. Der Umweg ueber den Ladestand
/// statt ueber den Strom ist Absicht — er braucht die Nennkapazitaet nicht,
/// die nur kennt, wer sie in den Einstellungen eingetragen hat.
///
/// Genommen wird die Laderate **unterhalb von 80 %**, gemittelt ueber die
/// ganze Phase. Von Messpunkt zu Messpunkt zu rechnen sieht naeher an der
/// Wahrheit aus, ist aber unbrauchbar: Der Ladestand kommt in ganzen Prozent,
/// gemessen wird alle 30 Sekunden, und ein Prozentpunkt in 30 Sekunden ergibt
/// immer exakt 1,2 C. An echten Daten lagen Median und 95. Perzentil deshalb
/// beide auf 1,20 — die Quantisierung war die einzige Aussage.
///
/// Oberhalb von 80 % drosselt jedes Geraet von sich aus; diese Phase sagt
/// nichts ueber die Ladeleistung, die man sich ausgesucht hat.
List<double> _cRaten(List<Kennzahlen> kennzahlen) => [
  for (final k in kennzahlen)
    if (k.laderateUnter80PctH != null) k.laderateUnter80PctH! / 100,
];
