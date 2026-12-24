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
/// Gilt beim Laden, wo alle 30 Sekunden ein Punkt faellt.
const maxIntervallMin = 10.0;

/// Laengste Luecke im Leerlauf, die ueberbrueckt wird.
///
/// Im Schlaf schreibt der Dienst oft stundenlang nichts, beim Laden dagegen
/// lueckenlos. Liesse man diese Luecken weg, waere die Ladezeit in jeder
/// Zeitbilanz uebergewichtet. Laengere Luecken zaehlen nicht mit; die Abdeckung
/// sagt, wie viel dadurch fehlt.
const maxLueckeRuheMin = 180.0;

/// Ab hier gilt die Aufzeichnung als ausgeschaltet statt als lueckenhaft.
///
/// Fuer den Umschlag zaehlt die Kalenderzeit, weil Ladungen auch ohne
/// Leerlaufdaten erfasst werden. Wochen ganz ohne Punkt sagen dagegen nichts.
const maxPauseTage = 3.0;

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

/// Schwellen, fuer die gezaehlt wird, wie oft eine Entladung darunter endete.
const tiefstandSchwellen = [20.0, 10.0, 5.0];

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

/// Eine abgeschlossene Entladung: vom Hoch- zum Tiefpunkt des Ladestands.
class Entladung {
  final double von;
  final double bis;

  /// Zeitpunkt des Tiefpunkts.
  final DateTime ende;

  const Entladung({required this.von, required this.bis, required this.ende});

  double get tiefe => von - bis;
}

/// Wie warm mit einem Ladegeraet geladen wird.
class Ladewaerme {
  final int typ;
  final double stunden;

  /// Anteil der Ladezeit oberhalb [zuWarmLadenC] (0–1).
  final double warmAnteil;

  const Ladewaerme({
    required this.typ,
    required this.stunden,
    required this.warmAnteil,
  });

  double get warmStunden => stunden * warmAnteil;
}

/// Die Nutzung eines Kalendermonats.
class Nutzungsmonat {
  final DateTime monat;

  /// Laufende Aufzeichnung in Tagen — am Rand des Zeitraums ist der Monat
  /// angeschnitten.
  final double tage;

  final double vollladungen;

  /// Median der Hoechsttemperatur je Ladung.
  final double? tempMaxC;

  /// Anteil der Entladungen, die unter [niedrigerLadestandProzent] endeten.
  final double? tiefAnteil;

  const Nutzungsmonat({
    required this.monat,
    required this.tage,
    required this.vollladungen,
    required this.tempMaxC,
    required this.tiefAnteil,
  });

  double get vollladungenProWoche => vollladungen / tage * 7;
}

/// Wo sich eine Aenderung am ehesten lohnt.
///
/// Umschlag und niedriger Ladestand fehlen mit Absicht: Das eine folgt daraus,
/// wie viel das Geraet benutzt wird, das andere schadet fuer sich genommen
/// kaum.
enum Hebel { waerme, hoherLadestand, entladetiefe, ladeleistung }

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

  /// Kalendertage mit laufender Aufzeichnung, ohne Pausen ab [maxPauseTage].
  final double tage;

  final List<Entladung> entladungen;

  /// Je Ladegeraet, meiste warme Stunden zuerst. Nur mit genug Ladezeit.
  ///
  /// Nicht nach dem Anteil: Ein selten benutztes Ladegeraet mag das waermste
  /// sein, zu aendern gibt es dort trotzdem kaum etwas.
  final List<Ladewaerme> ladewaerme;

  /// Aufsteigend; nur Monate mit mindestens [minTageJeMonat] Tagen.
  final List<Nutzungsmonat> monate;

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
    required this.tage,
    required this.entladungen,
    required this.ladewaerme,
    required this.monate,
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

  double? get medianEntladetiefe => entladungen.isEmpty
      ? null
      : median([for (final e in entladungen) e.tiefe]);

  /// Wie viele Entladungen unter [prozent] endeten.
  int entladungenUnter(double prozent) =>
      entladungen.where((e) => e.bis < prozent).length;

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

// ------------------------------------------------------------ Hebel

extension Hebelwahl on Nutzungsprofil {
  /// Laden gilt als warm, wenn mehr als ein Fuenftel der Ladezeit ueber
  /// [zuWarmLadenC] liegt — dieselbe Grenze wie in der Karte dazu.
  bool get laedtWarm => ladenZuWarmAnteil >= 0.2;

  /// Der auffaelligste Faktor, oder `null`, wenn keiner auffaellt.
  ///
  /// Keine Gewichtung der Faktoren gegeneinander, die waere nicht belegt:
  /// Es zaehlt die schlechteste Einordnung. Bei Gleichstand entscheidet die
  /// Reihenfolge in [Hebel], mit Waerme und hohem Ladestand als den am besten
  /// belegten vorn.
  Hebel? get groessterHebel {
    final stufen = {
      Hebel.waerme: math.max(
        temperaturEinordnung.index,
        laedtWarm ? Einordnung.erhoeht.index : 0,
      ),
      Hebel.hoherLadestand: ladestandEinordnung.index,
      Hebel.entladetiefe: entladetiefeEinordnung?.index ?? 0,
      Hebel.ladeleistung: ladeleistungEinordnung?.index ?? 0,
    };
    Hebel? wahl;
    for (final h in Hebel.values) {
      if (stufen[h]! < Einordnung.erhoeht.index) continue;
      if (wahl == null || stufen[h]! > stufen[wahl]!) wahl = h;
    }
    return wahl;
  }
}

// ------------------------------------------------------------ Berechnung

/// So viele Tage Aufzeichnung braucht ein Monat fuer einen eigenen Wert.
const minTageJeMonat = 7.0;

/// So viele Ladungen bzw. Entladungen braucht ein Monatswert.
const _minJeMonat = 3;

/// So viele Stunden Ladezeit braucht ein Ladegeraet fuer den Vergleich.
const _minStundenJeLadegeraet = 5.0;

/// Ein Punkt des zusammengefuehrten Zeitstrahls.
typedef _Punkt = ({
  DateTime zeit,
  double temp,
  double soc,
  bool laedt,
  int typ,
});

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
      (zeit: p.zeit, temp: p.temp, soc: p.soc, laedt: false, typ: 0),
    for (final s in sessions)
      for (final p in s.punkte)
        (zeit: p.zeit, temp: p.temp, soc: p.soc, laedt: true, typ: s.typ),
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

  final ladeMinJeTyp = <int, double>{};
  final warmMinJeTyp = <int, double>{};
  final tageJeMonat = <DateTime, double>{};

  void ladestandZaehlen(double soc, double min) {
    for (final f in faecher) {
      if (soc >= f.von && soc < f.bis) {
        proFach[f] = proFach[f]! + min;
        break;
      }
    }
  }

  for (var i = 0; i < strahl.length - 1; i++) {
    final a = strahl[i];
    final b = strahl[i + 1];
    final dauer = b.zeit.difference(a.zeit).inSeconds / 60.0;
    if (dauer <= 0) continue;
    if (dauer <= maxPauseTage * 24 * 60) {
      final monat = _monat(a.zeit);
      tageJeMonat[monat] = (tageJeMonat[monat] ?? 0) + dauer / 60 / 24;
    }

    if (dauer > maxIntervallMin) {
      // Mitten in einer Ladung oder mit gestiegenem Ladestand ist offen, was
      // in der Luecke passiert ist.
      if (dauer > maxLueckeRuheMin || a.laedt && b.laedt) continue;
      if (b.soc > a.soc + 1) continue;

      // Nach einer Ladung ist das Geraet nach wenigen Minuten abgekuehlt; der
      // Endwert trifft die Luecke dann besser als das Mittel.
      final anfang = a.laedt ? b.temp : a.temp;
      erfasstMin += dauer;
      tempSumme += (anfang + b.temp) / 2 * dauer;
      rateSumme +=
          (_alterungsrate(anfang) + _alterungsrate(b.temp)) / 2 * dauer;

      // Der Ladestand faellt naeherungsweise gleichmaessig.
      const schritte = 20;
      for (var k = 0; k < schritte; k++) {
        ladestandZaehlen(
          a.soc + (b.soc - a.soc) * (k + 0.5) / schritte,
          dauer / schritte,
        );
      }
      continue;
    }

    erfasstMin += dauer;
    tempSumme += a.temp * dauer;
    rateSumme += _alterungsrate(a.temp) * dauer;
    ladestandZaehlen(a.soc, dauer);

    if (a.laedt) {
      ladeMin += dauer;
      ladeMinJeTyp[a.typ] = (ladeMinJeTyp[a.typ] ?? 0) + dauer;
      if (a.temp < zuKaltLadenC) zuKaltMin += dauer;
      if (a.temp > zuWarmLadenC) {
        zuWarmMin += dauer;
        warmMinJeTyp[a.typ] = (warmMinJeTyp[a.typ] ?? 0) + dauer;
      }
    }
  }

  if (erfasstMin / 60 < minStundenFuerProfil) return null;

  final zeitraumStunden =
      strahl.last.zeit.difference(strahl.first.zeit).inSeconds / 3600.0;

  final zyklen = _zyklen(strahl);
  final tage = tageJeMonat.values.fold(0.0, (s, t) => s + t);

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
    vollladungen: zyklen.geladen.values.fold(0.0, (s, p) => s + p) / 100,
    tage: tage,
    entladungen: zyklen.entladungen,
    ladewaerme: [
      for (final MapEntry(key: typ, value: min) in ladeMinJeTyp.entries)
        if (min / 60 >= _minStundenJeLadegeraet)
          Ladewaerme(
            typ: typ,
            stunden: min / 60,
            warmAnteil: (warmMinJeTyp[typ] ?? 0) / min,
          ),
    ]..sort((a, b) => b.warmStunden.compareTo(a.warmStunden)),
    monate: _monate(tageJeMonat, zyklen, kennzahlen),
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

DateTime _monat(DateTime z) => DateTime(z.year, z.month);

typedef _Zyklen = ({
  /// Hinzugekommene Prozentpunkte je Monat.
  Map<DateTime, double> geladen,
  List<Entladung> entladungen,
});

/// Zerlegt den Ladestand in Auf- und Abstiege.
///
/// Eine Richtung endet erst, wenn es um [_minHubProzent] zurueckgeht. Kleinere
/// Bewegungen sind das Zittern der Anzeige und die Erholung nach Last — sonst
/// zerfiele jede Nacht in ein Dutzend Miniaturzyklen, und jedes Zittern zaehlte
/// als geladen.
///
/// Beim Laden zaehlt nur, was hinzukommt; 100 Prozentpunkte sind eine
/// Vollladung. Zwei Ladungen von 50 auf 100 % zaehlen damit als eine — genau
/// so, wie ein Akku die Belastung sieht. Das gilt auch ueber Luecken hinweg:
/// Ein gestiegener Ladestand wurde geladen, auch wenn kein Punkt davon da ist.
_Zyklen _zyklen(List<_Punkt> strahl) {
  final geladen = <DateTime, double>{};
  final entladungen = <Entladung>[];

  // Hoch- und Tiefpunkt des laufenden Abschnitts.
  var hoch = strahl.first;
  var tief = strahl.first;
  // `null`, solange sich der Ladestand noch nicht nennenswert bewegt hat.
  bool? steigt;

  void anstiegBuchen() {
    final monat = _monat(hoch.zeit);
    geladen[monat] = (geladen[monat] ?? 0) + hoch.soc - tief.soc;
  }

  var vorher = strahl.first;
  for (final p in strahl.skip(1)) {
    final pause = p.zeit.difference(vorher.zeit).inMinutes / 60 / 24;
    vorher = p;
    if (pause > maxPauseTage) {
      // Was ueber eine lange Pause hinweg passiert ist, weiss niemand.
      if (steigt == true) anstiegBuchen();
      hoch = tief = p;
      steigt = null;
      continue;
    }

    if (steigt != false) {
      if (p.soc > hoch.soc) hoch = p;
      if (steigt == null && p.soc < tief.soc) tief = p;
      if (steigt == null && p.soc - tief.soc >= _minHubProzent) {
        steigt = true;
        hoch = p;
      } else if (hoch.soc - p.soc >= _minHubProzent) {
        if (steigt == true) anstiegBuchen();
        steigt = false;
        tief = p;
      }
    } else {
      if (p.soc <= tief.soc) {
        tief = p;
      } else if (p.soc - tief.soc >= _minHubProzent) {
        entladungen.add(
          Entladung(von: hoch.soc, bis: tief.soc, ende: tief.zeit),
        );
        steigt = true;
        hoch = p;
      }
    }
  }
  if (steigt == true) anstiegBuchen();
  // Die letzte, noch laufende Entladung bleibt draussen: Sie ist nicht fertig.
  return (geladen: geladen, entladungen: entladungen);
}

List<Nutzungsmonat> _monate(
  Map<DateTime, double> tage,
  _Zyklen zyklen,
  List<Kennzahlen> kennzahlen,
) {
  final tempMax = <DateTime, List<double>>{};
  for (final k in kennzahlen) {
    (tempMax[_monat(k.start)] ??= []).add(k.tempMax);
  }
  final tiefpunkte = <DateTime, List<double>>{};
  for (final e in zyklen.entladungen) {
    (tiefpunkte[_monat(e.ende)] ??= []).add(e.bis);
  }

  final monate = [
    for (final m in tage.keys)
      if (tage[m]! >= minTageJeMonat) m,
  ]..sort();
  return [
    for (final m in monate)
      Nutzungsmonat(
        monat: m,
        tage: tage[m]!,
        vollladungen: (zyklen.geladen[m] ?? 0) / 100,
        tempMaxC: (tempMax[m]?.length ?? 0) < _minJeMonat
            ? null
            : median(tempMax[m]!),
        tiefAnteil: (tiefpunkte[m]?.length ?? 0) < _minJeMonat
            ? null
            : tiefpunkte[m]!
                      .where((bis) => bis < niedrigerLadestandProzent)
                      .length /
                  tiefpunkte[m]!.length,
      ),
  ];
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
