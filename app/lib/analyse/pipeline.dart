import 'dart:math' as math;

import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import 'konstanten.dart';
import 'statistik.dart';

/// Bereinigung der Sessions und Berechnung der Kennzahlen.
///
/// Portierung von `bereinige_sessions` und `session_kennzahlen` aus
/// `auswertung.py`. Jede Filterregel ist dort im erzeugten BERICHT.md
/// begruendet; die Kurzfassung steht jeweils am Code.

/// Ergebnis der Bereinigung: gueltige Sessions und ihre Kennzahlen.
/// Beide Listen sind parallel — Index `i` bezeichnet dieselbe Session.
class Auswertung {
  final List<Session> sessions;
  final List<Kennzahlen> kennzahlen;

  /// Anzahl verworfener Kurz-Sessions (nur zur Anzeige).
  final int verworfen;

  const Auswertung({
    required this.sessions,
    required this.kennzahlen,
    required this.verworfen,
  });

  static const leer = Auswertung(sessions: [], kennzahlen: [], verworfen: 0);
}

/// Teilt Sessions an Messluecken und entfernt fuehrende Entladepunkte.
///
/// 1. Das Logging-Intervall betraegt rund 30 s. Eine deutlich groessere Luecke
///    bedeutet, dass der Logger pausiert hat (Handy abgenommen, App beendet) —
///    davor und danach sind physikalisch getrennte Vorgaenge.
/// 2. Der erste Messpunkt einer Session zeigt fast immer einen negativen Strom:
///    noch der Entladestrom des laufenden Betriebs, bevor die Ladeelektronik
///    angesprungen ist. Negative Stroeme *mitten* in einer Session bleiben
///    dagegen erhalten — die sind echtes Verhalten.
List<Session> bereinigeSessions(List<Session> roh) {
  final ergebnis = <Session>[];

  for (final session in roh) {
    // 1) An grossen Luecken teilen
    final bloecke = <List<Messpunkt>>[];
    var block = <Messpunkt>[];
    for (final punkt in session.punkte) {
      if (block.isNotEmpty) {
        final luecke = punkt.zeit.difference(block.last.zeit).inSeconds;
        if (luecke > gapSplitMin * 60) {
          bloecke.add(block);
          block = <Messpunkt>[];
        }
      }
      block.add(punkt);
    }
    if (block.isNotEmpty) bloecke.add(block);

    for (final teil in bloecke) {
      // 2) Fuehrende nicht-positive Stroeme abschneiden
      final start = teil.indexWhere((p) => p.strom > 0);
      if (start < 0) continue; // nie geladen -> ganze Session verwerfen
      final punkte = teil.sublist(start);

      // 3) Relativzeit in Minuten seit Sessionstart
      final t0 = punkte.first.zeit;
      final tMin = punkte
          .map((p) => p.zeit.difference(t0).inMicroseconds / 60000000.0)
          .toList(growable: false);

      // Die Ladeart kommt vom ersten verbliebenen Punkt: Eine Session, die
      // ueber eine Dateigrenze lief und hier getrennt wird, gehoert danach zu
      // der Datei, in der ihr neuer Anfang liegt.
      ergebnis.add(
        Session(
          typ: punkte.first.typ,
          punkte: punkte,
          tMin: tMin,
          id: session.id,
        ),
      );
    }
  }

  return ergebnis;
}

/// Berechnet die Kennzahlen aller Sessions, die lang und dicht genug sind.
///
/// Kurzes Auflegen oder Verrutschen erzeugt viele Mini-Sessions ohne
/// thermische Aussagekraft; die wuerden Verteilungen und Mediane verrauschen
/// und fliegen deshalb hier raus.
Auswertung berechneKennzahlen(List<Session> sessions) {
  final gueltige = <Session>[];
  final werte = <Kennzahlen>[];
  var verworfen = 0;

  for (final session in sessions) {
    final dauer = session.dauerMin;
    if (dauer < minDauerMin || session.laenge < minSamples) {
      verworfen++;
      continue;
    }

    final t = session.tMin;
    final temp = session.punkte.map((p) => p.temp).toList(growable: false);
    final strom = session.punkte.map((p) => p.strom).toList(growable: false);
    final soc = session.punkte.map((p) => p.soc).toList(growable: false);

    // Zeitgewichte: Intervall bis zum naechsten Sample. Fuer den letzten Punkt
    // gibt es keines mehr, daher das Median-Intervall der Session. Ohne diese
    // Gewichtung wuerden ungleichmaessige Logging-Abstaende die Mittelwerte
    // verzerren.
    final abstaende = <double>[];
    for (var i = 1; i < session.laenge; i++) {
      abstaende.add(
        session.punkte[i].zeit
                .difference(session.punkte[i - 1].zeit)
                .inMicroseconds /
            1000000.0,
      );
    }
    final gewichte = List<double>.from(abstaende)
      ..add(abstaende.isEmpty ? 30.0 : median(abstaende));

    // Aufheizrate ueber das Anfangsfenster
    double? aufheizrate;
    if (dauer >= aufheizFensterMin) {
      final xs = <double>[];
      final ys = <double>[];
      for (var i = 0; i < t.length; i++) {
        if (t[i] <= aufheizFensterMin) {
          xs.add(t[i]);
          ys.add(temp[i]);
        }
      }
      if (xs.length >= 5) aufheizrate = steigungKleinsteQuadrate(xs, ys);
    }

    // Gleichgewichtstemperatur: Nach der Aufheizphase pendelt sich ein
    // Gleichgewicht aus Waermeeintrag und -abfuhr ein. Der Median des letzten
    // Drittels schaetzt dieses Plateau robust.
    double? gleichgewicht;
    if (dauer >= plateauMinDauer) {
      final grenze = dauer * 2 / 3;
      final spaet = <double>[];
      for (var i = 0; i < t.length; i++) {
        if (t[i] >= grenze) spaet.add(temp[i]);
      }
      if (spaet.isNotEmpty) gleichgewicht = median(spaet);
    }

    // Momentanleistung je Sample - dieselbe Quelle wie der Mittelwert unten.
    // Erst hier berechnet, weil dafuer feststehen muss, ob gemessen oder
    // geschaetzt wird.
    final tempMax = maximum(temp);
    final idxMax = temp.indexOf(tempMax); // erstes Auftreten, wie numpy.argmax

    double ueber40 = 0;
    for (var i = 0; i < temp.length; i++) {
      if (temp[i] > tempSchwelle) ueber40 += gewichte[i];
    }

    final stromMittel = gewichteterMittelwert(strom, gewichte);

    // Leistung nur dann als Messung ausweisen, wenn wirklich jeder Punkt der
    // Session eine Spannung hat. Eine halb gemessene, halb geschaetzte Groesse
    // waere schlechter als eine sauber deklarierte Schaetzung — und Sessions
    // koennen ueber eine Dateigrenze laufen, also auch ueber einen
    // Formatwechsel hinweg.
    final spannungen = [for (final p in session.punkte) p.spannung];
    final vollstaendig = !spannungen.any((s) => s == null);
    double? spannungMittel;
    double leistungMittel;
    if (vollstaendig) {
      final werte = [for (final s in spannungen) s!];
      spannungMittel = gewichteterMittelwert(werte, gewichte);
      leistungMittel = gewichteterMittelwert([
        for (var i = 0; i < werte.length; i++) werte[i] * strom[i],
      ], gewichte);
    } else {
      leistungMittel = stromMittel * akkuSpannungV;
    }

    final momentanleistung = vollstaendig
        ? [for (var i = 0; i < strom.length; i++) spannungen[i]! * strom[i]]
        : [for (final i in strom) i * akkuSpannungV];
    final leistungSpitze = quantil(momentanleistung, leistungSpitzeQ);

    // Die beiden Ladephasen. Unter 80 % laedt der Akku mit vollem Strom,
    // darueber regelt das Handy ab.
    var dauerUnter = 0.0;
    var dauerAb = 0.0;
    for (var i = 0; i < soc.length; i++) {
      if (soc[i] < socPhasengrenze) {
        dauerUnter += gewichte[i];
      } else {
        dauerAb += gewichte[i];
      }
    }
    dauerUnter /= 60.0;
    dauerAb /= 60.0;

    // Zuwachs je Phase ueber die Phasengrenze gerechnet, nicht ueber die
    // Samples: So zaehlt der Uebergangs-Sample nicht doppelt.
    double? rate(double zuwachs, double dauerPhase) {
      if (dauerPhase < phaseMinDauerMin || zuwachs <= 0) return null;
      return zuwachs / dauerPhase * 60;
    }

    const grenze = socPhasengrenze * 1.0;
    final zuwachsUnter =
        math.min(soc.last, grenze) - math.min(soc.first, grenze);
    final zuwachsAb = math.max(soc.last, grenze) - math.max(soc.first, grenze);

    gueltige.add(session);
    werte.add(
      Kennzahlen(
        typ: session.typ,
        start: session.punkte.first.zeit,
        dauerMin: dauer,
        nSamples: session.laenge,
        socStart: soc.first,
        socEnde: soc.last,
        deltaSoc: soc.last - soc.first,
        laderatePctH: (soc.last - soc.first) / dauer * 60,
        stromMittelA: stromMittel,
        leistungMittelW: leistungMittel,
        leistungSpitzeW: leistungSpitze,
        leistungGemessen: vollstaendig,
        spannungMittelV: spannungMittel,
        tempStart: temp.first,
        tempEnde: temp.last,
        tempMax: tempMax,
        deltaTMax: tempMax - temp.first,
        zeitBisTmaxMin: t[idxMax],
        aufheizrateCMin: aufheizrate,
        gleichgewichtTemp: gleichgewicht,
        deltaTGleichgewicht: gleichgewicht == null
            ? null
            : gleichgewicht - temp.first,
        zeitUeber40Min: ueber40 / 60.0,
        dauerUnter80Min: dauerUnter,
        dauerAb80Min: dauerAb,
        laderateUnter80PctH: rate(zuwachsUnter, dauerUnter),
        laderateAb80PctH: rate(zuwachsAb, dauerAb),
      ),
    );
  }

  return Auswertung(
    sessions: gueltige,
    kennzahlen: werte,
    verworfen: verworfen,
  );
}
