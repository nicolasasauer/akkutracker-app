/// Geschaetzte Kapazitaet des Akkus aus den Ladevorgaengen.
///
/// Der Weg ist die Ladungsbilanz: Wie viele Milliamperestunden sind geflossen,
/// waehrend die Anzeige um wie viele Prozentpunkte gestiegen ist? Hochgerechnet
/// auf 100 % ergibt das die nutzbare Kapazitaet.
///
/// ## Wie belastbar das ist
///
/// Strom und Ladestand kommen beide aus der Fuel Gauge des Geraets. Ein
/// konstanter Messfehler oder eine Reserve hinter der Prozentanzeige verschiebt
/// deshalb **jede** Schaetzung gleich — der absolute Wert ist unsicher, der
/// Verlauf deutlich weniger, solange das Geraet seine Anzeige nicht neu
/// kalibriert. Eine einzelne Ladung taugt nicht: Ueber neun Monate echter
/// Daten streuten sie mit rund 125 mAh um 3100, und schnelles Laden ergibt
/// systematisch etwas mehr als langsames. Ausgewiesen wird darum immer ein
/// Median mit Quartilen.
library;

import '../model/messpunkt.dart';
import 'statistik.dart';

/// Kleinster Zuwachs in Prozentpunkten, der eine Schaetzung ergibt.
const kapazitaetMinHub = 30.0;

/// So viele der juengsten Ladungen bilden den aktuellen Wert.
const kapazitaetFenster = 20;

/// Darunter wird kein aktueller Wert ausgewiesen.
const kapazitaetMinLadungen = 5;

/// Darunter bekommt ein Monat keinen Punkt im Verlauf.
const kapazitaetMinJeMonat = 3;

/// Laengste Messluecke, ueber die der Strom noch integriert wird.
///
/// Strenger als die Sessiontrennung: Dort geht es um Temperaturen, hier wuerde
/// jede Minute mit unbekanntem Strom unmittelbar als Ladung mitgezaehlt.
const kapazitaetMaxLueckeS = 180;

/// Schaetzung aus einer einzelnen Ladung.
typedef Kapazitaetsmessung = ({DateTime zeit, double mah, double hub});

/// Median und Quartile der Ladungen eines Kalendermonats.
typedef Kapazitaetsmonat = ({
  DateTime monat,
  double median,
  double q25,
  double q75,
  int anzahl,
});

class Kapazitaet {
  /// Alle brauchbaren Ladungen, aelteste zuerst.
  final List<Kapazitaetsmessung> messungen;

  /// Monate mit genug Ladungen, aeltester zuerst.
  final List<Kapazitaetsmonat> monate;

  /// Median der juengsten Ladungen; `null`, solange es zu wenige sind.
  final double? aktuellMah;
  final double? q25;
  final double? q75;

  const Kapazitaet({
    required this.messungen,
    required this.monate,
    this.aktuellMah,
    this.q25,
    this.q75,
  });

  static const leer = Kapazitaet(messungen: [], monate: []);

  /// Wie viele Ladungen im aktuellen Wert stecken.
  int get verwendet => messungen.length < kapazitaetFenster
      ? messungen.length
      : kapazitaetFenster;

  /// Anteil an der Nennkapazitaet in Prozent — der SOH.
  double? sohProzent(int? nennMah) {
    final mah = aktuellMah;
    if (mah == null || nennMah == null || nennMah <= 0) return null;
    return mah / nennMah * 100;
  }
}

Kapazitaet schaetzeKapazitaet(List<Session> sessions) {
  final messungen = [for (final s in sessions) ..._messungen(s.punkte)]
    ..sort((a, b) => a.zeit.compareTo(b.zeit));

  final jeMonat = <DateTime, List<double>>{};
  for (final m in messungen) {
    (jeMonat[DateTime(m.zeit.year, m.zeit.month)] ??= []).add(m.mah);
  }
  final monate = <Kapazitaetsmonat>[
    for (final MapEntry(key: monat, value: werte) in jeMonat.entries)
      if (werte.length >= kapazitaetMinJeMonat)
        (
          monat: monat,
          median: median(werte),
          q25: quantil(werte, 0.25),
          q75: quantil(werte, 0.75),
          anzahl: werte.length,
        ),
  ];

  if (messungen.length < kapazitaetMinLadungen) {
    return Kapazitaet(messungen: messungen, monate: monate);
  }
  final ab = messungen.length > kapazitaetFenster
      ? messungen.length - kapazitaetFenster
      : 0;
  final juengste = [for (final m in messungen.skip(ab)) m.mah];
  return Kapazitaet(
    messungen: messungen,
    monate: monate,
    aktuellMah: median(juengste),
    q25: quantil(juengste, 0.25),
    q75: quantil(juengste, 0.75),
  );
}

/// Schaetzungen einer Session, eine je lueckenlosem Abschnitt.
Iterable<Kapazitaetsmessung> _messungen(List<Messpunkt> punkte) sync* {
  var von = 0;
  for (var i = 1; i <= punkte.length; i++) {
    final ende =
        i == punkte.length ||
        punkte[i].zeit.difference(punkte[i - 1].zeit).inSeconds >
            kapazitaetMaxLueckeS;
    if (!ende) continue;
    final m = _messung(punkte, von, i);
    if (m != null) yield m;
    von = i;
  }
}

/// Ladungsbilanz ueber `punkte[von..bis)`.
///
/// Gerechnet wird vom ersten bis zum letzten Sprung der Anzeige um genau einen
/// Prozentpunkt. Der Ladestand kommt in ganzen Prozent; wo innerhalb eines
/// Prozents eine Aufzeichnung beginnt, weiss niemand. Im Moment des Sprungs
/// dagegen ist er bis auf ein Messintervall genau bekannt.
Kapazitaetsmessung? _messung(List<Messpunkt> punkte, int von, int bis) {
  int? start;
  var ende = von;
  var ah = 0.0; // seit dem ersten Sprung
  var ahAmEnde = 0.0; // Stand beim letzten Sprung
  for (var i = von + 1; i < bis; i++) {
    final a = punkte[i - 1];
    final b = punkte[i];
    if (start != null) {
      final stunden = b.zeit.difference(a.zeit).inMilliseconds / 3600000.0;
      ah += (a.strom + b.strom) / 2 * stunden;
    }
    if (b.soc - a.soc == 1) {
      start ??= i;
      ende = i;
      ahAmEnde = ah;
    }
  }
  if (start == null) return null;
  final hub = punkte[ende].soc - punkte[start].soc;
  if (hub < kapazitaetMinHub || ahAmEnde <= 0) return null;
  return (zeit: punkte[start].zeit, mah: ahAmEnde / hub * 100000, hub: hub);
}
