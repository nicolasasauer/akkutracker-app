import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import 'konstanten.dart';
import 'pipeline.dart';
import 'statistik.dart';

/// Aggregationen ueber mehrere Sessions hinweg.
///
/// Portierung von `mittlere_session`, `throttling_bins`, `ladekurve_bins` und
/// `aggregiere` aus `auswertung.py`.

/// Ein Punkt der "mittleren Ladesession" — eine Minute seit Sessionstart.
class Kurvenpunkt {
  final int minute;
  final double deltaTMed;
  final double deltaTQ25;
  final double deltaTQ75;
  final double stromMed;
  final double deltaSocMed;

  /// Anzahl Sessions, die zu dieser Minute beitragen.
  final int n;

  const Kurvenpunkt({
    required this.minute,
    required this.deltaTMed,
    required this.deltaTQ25,
    required this.deltaTQ75,
    required this.stromMed,
    required this.deltaSocMed,
    required this.n,
  });
}

/// Die mittlere Ladesession einer Ladeart.
class Kurve {
  final int typ;
  final List<Kurvenpunkt> punkte;
  const Kurve({required this.typ, required this.punkte});
}

/// Der Verlauf einer einzelnen Ladesession auf dem Minutenraster.
///
/// Wird fuer Ladearten gebraucht, die noch zu wenige Sessions fuer einen
/// belastbaren Median haben — etwa ein gerade erst gekauftes Ladegeraet. Statt
/// einer leeren Flaeche zeigt die Oberflaeche dann die echten Einzelverlaeufe.
class Sessionverlauf {
  final int typ;
  final DateTime start;
  final List<int> minuten;
  final List<double> deltaT;
  final List<double> strom;
  final List<double> deltaSoc;

  const Sessionverlauf({
    required this.typ,
    required this.start,
    required this.minuten,
    required this.deltaT,
    required this.strom,
    required this.deltaSoc,
  });
}

/// Ein Bin der Throttling- oder Ladekurve.
class BinPunkt {
  final double x;
  final double stromMed;
  final int n;
  const BinPunkt({required this.x, required this.stromMed, required this.n});
}

class BinKurve {
  final int typ;
  final List<BinPunkt> punkte;
  const BinKurve({required this.typ, required this.punkte});
}

/// Median-Kennzahlen einer Ladeart (Zeile der Uebersichtstabelle).
class Aggregat {
  final int typ;
  final int sessions;
  final double dauerMin;
  final double stromA;
  final double leistungW;
  final double laderatePctH;
  final double tempStart;
  final double tempMax;
  final double deltaTMax;
  final double aufheizrate;
  final double gleichgewicht;
  final double zeitUeber40Min;

  const Aggregat({
    required this.typ,
    required this.sessions,
    required this.dauerMin,
    required this.stromA,
    required this.leistungW,
    required this.laderatePctH,
    required this.tempStart,
    required this.tempMax,
    required this.deltaTMax,
    required this.aufheizrate,
    required this.gleichgewicht,
    required this.zeitUeber40Min,
  });
}

class _Mittel {
  final double deltaT;
  final double strom;
  final double deltaSoc;
  const _Mittel(this.deltaT, this.strom, this.deltaSoc);
}

double _mittelwert(Iterable<double> werte) {
  var summe = 0.0;
  var anzahl = 0;
  for (final w in werte) {
    summe += w;
    anzahl++;
  }
  return anzahl == 0 ? double.nan : summe / anzahl;
}

/// Bringt alle gueltigen Sessions auf ein gemeinsames 1-Minuten-Raster.
///
/// Wichtig ist die Reihenfolge: **erst** wird pro Session und Minute gemittelt,
/// damit jede Session gleich viel Gewicht hat (unabhaengig davon, wie dicht sie
/// geloggt hat), **dann** wird ueber die Sessions einer Ladeart der Median
/// gebildet. Temperatur und Ladestand gehen als Differenz zum Sessionstart ein,
/// sonst wuerde man Umgebungstemperaturen und Start-Ladestaende vergleichen
/// statt des Ladeverhaltens.
///
/// Eine Minute wird nur ausgegeben, solange mindestens [minSessionsProBin]
/// Sessions beitragen: Nach z. B. 60 Minuten sind nur noch die langen Sessions
/// uebrig, der Median beschriebe dort eine kleine, nicht repraesentative
/// Teilmenge (Survivorship-Bias).
List<Kurve> mittlereSessions(Auswertung a) {
  final proTyp = <int, Map<int, List<_Mittel>>>{};

  for (final session in a.sessions) {
    final t0 = session.punkte.first.temp;
    final soc0 = session.punkte.first.soc;

    // Schritt 1: innerhalb der Session je Minute sammeln ...
    final proMinute = <int, List<_Mittel>>{};
    for (var j = 0; j < session.laenge; j++) {
      final minute = session.tMin[j].toInt();
      proMinute
          .putIfAbsent(minute, () => <_Mittel>[])
          .add(
            _Mittel(
              session.punkte[j].temp - t0,
              session.punkte[j].strom,
              session.punkte[j].soc - soc0,
            ),
          );
    }

    // ... und daraus einen Wert je Minute bilden.
    final zielTyp = proTyp.putIfAbsent(
      session.typ,
      () => <int, List<_Mittel>>{},
    );
    proMinute.forEach((minute, liste) {
      zielTyp
          .putIfAbsent(minute, () => <_Mittel>[])
          .add(
            _Mittel(
              _mittelwert(liste.map((e) => e.deltaT)),
              _mittelwert(liste.map((e) => e.strom)),
              _mittelwert(liste.map((e) => e.deltaSoc)),
            ),
          );
    });
  }

  // Schritt 2: ueber die Sessions aggregieren.
  final kurven = <Kurve>[];
  final typen = proTyp.keys.toList()..sort();
  for (final typ in typen) {
    final minuten = proTyp[typ]!.keys.toList()..sort();
    final punkte = <Kurvenpunkt>[];
    for (final minute in minuten) {
      final liste = proTyp[typ]![minute]!;
      if (liste.length < minSessionsProBin) continue;
      final deltaT = liste.map((e) => e.deltaT).toList()..sort();
      punkte.add(
        Kurvenpunkt(
          minute: minute,
          deltaTMed: quantilSortiert(deltaT, 0.5),
          deltaTQ25: quantilSortiert(deltaT, 0.25),
          deltaTQ75: quantilSortiert(deltaT, 0.75),
          stromMed: median(liste.map((e) => e.strom)),
          deltaSocMed: median(liste.map((e) => e.deltaSoc)),
          n: liste.length,
        ),
      );
    }
    if (punkte.isNotEmpty) kurven.add(Kurve(typ: typ, punkte: punkte));
  }
  return kurven;
}

/// Einzelverlaeufe der Sessions von Ladearten unterhalb der Median-Schwelle.
///
/// Eine Ladeart mit weniger als [minSessionsProBin] Sessions bekommt in
/// [mittlereSessions] keinen einzigen Kurvenpunkt — bei einer brandneuen
/// Ladeart bliebe die Auswertung sonst komplett leer. Hier entstehen
/// stattdessen die Verlaeufe der einzelnen Sessions; die Mittelung je Minute
/// ist dieselbe wie beim Median, nur ohne Zusammenfassung ueber Sessions.
List<Sessionverlauf> einzelverlaeufe(Auswertung a) {
  final anzahlProTyp = <int, int>{};
  for (final k in a.kennzahlen) {
    anzahlProTyp[k.typ] = (anzahlProTyp[k.typ] ?? 0) + 1;
  }

  final verlaeufe = <Sessionverlauf>[];
  for (final session in a.sessions) {
    if ((anzahlProTyp[session.typ] ?? 0) >= minSessionsProBin) continue;

    final t0 = session.punkte.first.temp;
    final soc0 = session.punkte.first.soc;
    final proMinute = <int, List<_Mittel>>{};
    for (var j = 0; j < session.laenge; j++) {
      proMinute
          .putIfAbsent(session.tMin[j].toInt(), () => <_Mittel>[])
          .add(
            _Mittel(
              session.punkte[j].temp - t0,
              session.punkte[j].strom,
              session.punkte[j].soc - soc0,
            ),
          );
    }

    final minuten = proMinute.keys.toList()..sort();
    verlaeufe.add(
      Sessionverlauf(
        typ: session.typ,
        start: session.punkte.first.zeit,
        minuten: minuten,
        deltaT: [
          for (final m in minuten)
            _mittelwert(proMinute[m]!.map((e) => e.deltaT)),
        ],
        strom: [
          for (final m in minuten)
            _mittelwert(proMinute[m]!.map((e) => e.strom)),
        ],
        deltaSoc: [
          for (final m in minuten)
            _mittelwert(proMinute[m]!.map((e) => e.deltaSoc)),
        ],
      ),
    );
  }
  return verlaeufe;
}

/// Median-Ladestrom je 1-Grad-Temperatur-Bin.
///
/// Samples ab [socTaperGrenze] Prozent Ladestand fliegen raus: Dort faellt der
/// Strom wegen des normalen Lade-Taperings, was sonst faelschlich wie
/// thermisches Throttling aussaehe.
List<BinKurve> throttlingBins(Auswertung a) {
  return _binKurven(
    a,
    filter: (p) => p.soc < socTaperGrenze,
    binWert: (p) => rundeHalbZuGerade(p.temp),
  );
}

/// Median-Ladestrom je 2-Prozent-Ladestand-Bin.
List<BinKurve> ladekurveBins(Auswertung a) {
  return _binKurven(
    a,
    filter: (p) => true,
    binWert: (p) => (p.soc / 2).floorToDouble() * 2,
  );
}

/// Median-**Leistung** je 2-Prozent-Ladestand-Bin, in Watt.
///
/// Der Ladestrom allein sagt wenig, solange die Spannung mitwandert: Bei
/// gleichem Strom kommt bei 4,2 V mehr an als bei 3,6 V. Erst die Leistung
/// macht zwei Ladegeraete wirklich vergleichbar.
///
/// Nur Messpunkte mit Spannung zaehlen — ohne sie waere die Leistung geraten,
/// und geschaetzte und gemessene Werte duerfen sich in einer Kurve nicht
/// mischen. Dateien vor 08/2026 tragen keine Spannung und fallen deshalb hier
/// heraus.
List<BinKurve> leistungBins(Auswertung a) {
  return _binKurven(
    a,
    filter: (p) => p.spannung != null,
    binWert: (p) => (p.soc / 2).floorToDouble() * 2,
    wert: (p) => p.strom * p.spannung!,
  );
}

/// Median-**Erwaermung** je Ladestrom-Bin.
///
/// Die Frage dahinter: Heizt ein Ladegeraet bei **gleichem Strom** staerker
/// als ein anderes? Der Vergleich der Temperaturkurven ueber der Zeit
/// beantwortet das nicht, weil ein schnelleres Geraet mehr Strom schickt und
/// deshalb natuerlich waermer wird. Erst wenn der Strom auf der x-Achse steht,
/// vergleicht man gleiches mit gleichem: Was uebrig bleibt, ist der
/// Unterschied in Kuehlung und Wirkungsgrad.
///
/// Gemessen wird die Erwaermung seit Ladebeginn, nicht die absolute
/// Temperatur — womit der Akku startet, haengt an der Jahreszeit.
///
/// Die Aufheiz**rate** waere die sauberere Groesse, weil sie den Einfluss der
/// bereits angesammelten Waerme herausnimmt. Sie ist aber nicht messbar: Die
/// Temperatur kommt in Zehntelgrad, gemessen wird alle 30 Sekunden, also ist
/// jede Rate ein Vielfaches von 0,2 °C/min. An den Testdaten landete der
/// Median in fast jedem Bin auf 0,00, mit wechselnden Vorzeichen. Deshalb
/// bleibt es bei der aufsummierten Erwaermung — mit dem Hinweis in der
/// Oberflaeche, dass die Kurven senkrecht zu vergleichen sind.
///
/// Nur Entladung ausgeschlossen und nur Punkte unterhalb der Taper-Grenze: Ab
/// etwa 80 % faellt der Strom von selbst, waehrend die Waerme noch im Geraet
/// steckt. Diese Punkte lieferten kleine Stroeme mit grossem Delta T und
/// wuerden die linke Haelfte der Kurve verfaelschen.
List<BinKurve> waermeProStromBins(Auswertung a) {
  return _binKurven(
    a,
    filter: (p) => p.strom > 0.05 && p.soc < socTaperGrenze,
    binWert: (p) => (p.strom / stromBinA).floorToDouble() * stromBinA,
    wertMitSession: (p, s) => p.temp - s.punkte.first.temp,
  );
}

List<BinKurve> _binKurven(
  Auswertung a, {
  required bool Function(Messpunkt punkt) filter,
  required double Function(Messpunkt punkt) binWert,
  double Function(Messpunkt punkt)? wert,

  /// Wert mit Sessionbezug — noetig fuer alles, was sich auf den Sessionstart
  /// bezieht, etwa die Erwaermung seit Ladebeginn.
  double Function(Messpunkt punkt, Session session)? wertMitSession,
}) {
  final groesse = wert ?? (Messpunkt p) => p.strom;
  final proTyp = <int, Map<double, List<double>>>{};
  for (final session in a.sessions) {
    final ziel = proTyp.putIfAbsent(
      session.typ,
      () => <double, List<double>>{},
    );
    for (final punkt in session.punkte) {
      if (!filter(punkt)) continue;
      ziel
          .putIfAbsent(binWert(punkt), () => <double>[])
          .add(
            wertMitSession != null
                ? wertMitSession(punkt, session)
                : groesse(punkt),
          );
    }
  }

  final kurven = <BinKurve>[];
  final typen = proTyp.keys.toList()..sort();
  for (final typ in typen) {
    final bins = proTyp[typ]!.keys.toList()..sort();
    final punkte = <BinPunkt>[];
    for (final bin in bins) {
      final werte = proTyp[typ]![bin]!;
      if (werte.length < minSamplesProBin) continue;
      punkte.add(BinPunkt(x: bin, stromMed: median(werte), n: werte.length));
    }
    if (punkte.isNotEmpty) kurven.add(BinKurve(typ: typ, punkte: punkte));
  }
  return kurven;
}

/// Median-Kennzahlen je Ladeart. Nicht berechenbare Einzelwerte (z. B. die
/// Aufheizrate kurzer Sessions) werden uebersprungen, nicht als Null gewertet.
List<Aggregat> aggregiere(List<Kennzahlen> kennzahlen) {
  final proTyp = <int, List<Kennzahlen>>{};
  for (final k in kennzahlen) {
    proTyp.putIfAbsent(k.typ, () => <Kennzahlen>[]).add(k);
  }

  double medOderNaN(List<Kennzahlen> liste, double? Function(Kennzahlen) f) {
    final werte = <double>[];
    for (final k in liste) {
      final w = f(k);
      if (w != null && !w.isNaN) werte.add(w);
    }
    return werte.isEmpty ? double.nan : median(werte);
  }

  final typen = proTyp.keys.toList()..sort();
  return [
    for (final typ in typen)
      Aggregat(
        typ: typ,
        sessions: proTyp[typ]!.length,
        dauerMin: medOderNaN(proTyp[typ]!, (k) => k.dauerMin),
        stromA: medOderNaN(proTyp[typ]!, (k) => k.stromMittelA),
        leistungW: medOderNaN(proTyp[typ]!, (k) => k.leistungMittelW),
        laderatePctH: medOderNaN(proTyp[typ]!, (k) => k.laderatePctH),
        tempStart: medOderNaN(proTyp[typ]!, (k) => k.tempStart),
        tempMax: medOderNaN(proTyp[typ]!, (k) => k.tempMax),
        deltaTMax: medOderNaN(proTyp[typ]!, (k) => k.deltaTMax),
        aufheizrate: medOderNaN(proTyp[typ]!, (k) => k.aufheizrateCMin),
        gleichgewicht: medOderNaN(proTyp[typ]!, (k) => k.gleichgewichtTemp),
        zeitUeber40Min: medOderNaN(proTyp[typ]!, (k) => k.zeitUeber40Min),
      ),
  ];
}
