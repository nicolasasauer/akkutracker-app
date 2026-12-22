/// Auswertung der Aufzeichnung ausserhalb von Ladevorgaengen.
///
/// Waerme laesst den Akku altern, geladen wird aber nur zwei bis vier Stunden
/// am Tag. Erst mit dieser Reihe deckt "Zeit ueber 40 Grad" einen ganzen Tag
/// ab — und erst mit ihr laesst sich beantworten, ob das Laden ueberhaupt der
/// Hauptverursacher ist.
///
/// Die Dateien heissen `Ruhe_<MM>_<JJJJ>.csv` und tragen keine Ladeart im
/// Namen: Es wird ja gerade nicht geladen. Markerzeilen gibt es ebenfalls
/// nicht, weil es im Leerlauf keine Sessions gibt.
library;

import '../model/messpunkt.dart';
import 'konstanten.dart';
import 'parser.dart';
import 'statistik.dart';

final RegExp _ruheMuster = RegExp(r'^Ruhe_(\d{2})_(\d{4})\.csv$');

/// Gehoert der Dateiname zur Leerlaufreihe?
bool istRuheDatei(String name) => _ruheMuster.hasMatch(name);

/// Liest alle Leerlaufdateien zu einer nach Zeit sortierten Punktliste.
///
/// Die Ladeart bleibt 0 — im Leerlauf haengt kein Geraet dran. Welches
/// Ladegeraet vorher benutzt wurde, ergibt sich erst aus der Verknuepfung mit
/// den Ladesessions in [abkuehlungen].
List<Messpunkt> ruhePunkte(Map<String, String> dateien) {
  final punkte = <Messpunkt>[];
  final namen = dateien.keys.where(istRuheDatei).toList()..sort();
  for (final name in namen) {
    for (final zeile in dateien[name]!.split('\n')) {
      if (zeile.trim().isEmpty || zeile.startsWith('---')) continue;
      final punkt = parseZeile(zeile, 0);
      if (punkt != null) punkte.add(punkt);
    }
  }
  punkte.sort((a, b) => a.zeit.compareTo(b.zeit));
  return punkte;
}

// --------------------------------------------------------------- Abkuehlung

/// Ein ausgewertetes Abkuehlsegment nach einem Ladevorgang.
class Abkuehlung {
  /// Ladeart, die davor geladen hat. 0, wenn sich keine zuordnen liess.
  final int typ;

  final DateTime start;

  /// Temperatur zu Beginn des Segments.
  final double startTempC;

  /// Dauer des ausgewerteten Abschnitts in Minuten.
  final double dauerMin;

  /// Thermische Zeitkonstante in Minuten: die Zeit, in der der Abstand zur
  /// Umgebung auf etwa 37 % faellt. Klein heisst schnelle Abkuehlung.
  final double tauMin;

  /// Temperatur, der sich der Akku annaehert — praktisch die Umgebung.
  final double umgebungC;

  const Abkuehlung({
    required this.typ,
    required this.start,
    required this.startTempC,
    required this.dauerMin,
    required this.tauMin,
    required this.umgebungC,
  });
}

/// Wie lange nach dem Abstecken ein Segment noch beginnen darf.
///
/// Die Abkuehlung faengt selten sofort an: Wer absteckt, benutzt das Geraet
/// meist noch, und gemessen wird erst ab ausgeschaltetem Bildschirm. Eine
/// halbe Stunde deckt das ab. Laenger waere sinnlos — nach Stunden hat die
/// Abkuehlung mit dem Ladegeraet nichts mehr zu tun.
const _anschlussMin = 30.0;

/// Groesste Luecke, ueber die hinweg ein Segment noch zusammenhaengt.
///
/// Im Doze unterdrueckt Android sowohl den Broadcast als auch den Puls; in
/// echten Aufzeichnungen sind Luecken von zehn bis zwanzig Minuten die Regel,
/// nicht die Ausnahme. Mit den urspruenglichen sieben Minuten — an simulierten
/// Daten kalibriert, die solche Luecken gar nicht kennen — zerfiel fast jede
/// Abkuehlphase in unbrauchbare Stuecke.
const _maxLueckeMin = 25.0;

/// Laengstes Intervall, das noch als Stuetzstelle taugt.
///
/// Getrennt von [_maxLueckeMin], und das ist der Kern: Ein Segment darf ueber
/// eine Doze-Pause hinweg zusammenhaengen, aber die Steigung ueber zwanzig
/// Minuten hinweg ist keine Momentanaenderung mehr. Bei einer Zeitkonstante um
/// zwoelf Minuten verzerrt so ein Intervall den Fit erheblich.
const _maxFitIntervallMin = 6.0;

/// Mindestanforderungen an ein verwertbares Segment.
const _minDauerMin = 20.0;
const _minAbfallC = 3.0;
const _minPunkte = 6;

/// Mindestzahl brauchbarer Stuetzstellen fuer die Ausgleichsgerade.
const _minStuetzstellen = 5;

/// Sucht die Abkuehlphasen nach Ladevorgaengen und bestimmt ihre Zeitkonstante.
///
/// **Warum die Ableitung und kein Fit von ln(T − T∞):** Fuer den Logarithmus
/// muesste die Endtemperatur T∞ bekannt sein. Sie zu raten verzerrt das
/// Ergebnis erheblich — mit einer um 0,3 Grad zu niedrigen Schaetzung kam auf
/// den Testdaten 18,6 min statt der eingebauten 11,8 min heraus. Newtons
/// Abkuehlungsgesetz laesst sich stattdessen direkt linear schreiben:
///
///     dT/dt = −(T − T∞)/τ  =  (−1/τ)·T + T∞/τ
///
/// Eine gewoehnliche Ausgleichsgerade von dT/dt ueber T liefert damit **beide**
/// Groessen: τ aus der Steigung, T∞ aus dem Achsenabschnitt. Auf denselben
/// Testdaten ergibt das 11,6 min.
///
/// [sessions] dient nur der Zuordnung: Ein Segment gehoert zu dem Ladegeraet,
/// dessen Ladung kurz davor endete.
List<Abkuehlung> abkuehlungen(List<Messpunkt> ruhe, List<Session> sessions) {
  if (ruhe.length < _minPunkte) return const [];

  // Sessionenden mit ihrer Ladeart, aufsteigend — daran wird zugeordnet.
  final enden = <({DateTime zeit, int typ})>[];
  for (final s in sessions) {
    if (s.punkte.isEmpty) continue;
    enden.add((zeit: s.punkte.last.zeit, typ: s.typ));
  }
  enden.sort((a, b) => a.zeit.compareTo(b.zeit));

  int typFuer(DateTime beginn) {
    var treffer = 0;
    for (final ende in enden) {
      if (ende.zeit.isAfter(beginn)) break;
      final abstand = beginn.difference(ende.zeit).inMinutes;
      treffer = abstand <= _anschlussMin ? ende.typ : 0;
    }
    return treffer;
  }

  final ergebnis = <Abkuehlung>[];
  var i = 0;
  while (i < ruhe.length - _minPunkte) {
    // Ein Segment beginnt nur bei ausgeschaltetem Bildschirm: Wird das Geraet
    // benutzt, heizt es sich selbst, und die Abkuehlung waere nicht mehr die
    // des Ladegeraets.
    if (ruhe[i].bildschirmAn != false) {
      i++;
      continue;
    }

    var j = i;
    while (j + 1 < ruhe.length) {
      final naechster = ruhe[j + 1];
      final luecke = naechster.zeit.difference(ruhe[j].zeit).inSeconds / 60.0;
      if (naechster.bildschirmAn != false) break;
      if (luecke > _maxLueckeMin) break;
      // Kleine Anstiege sind Rauschen; ein echter Anstieg beendet die Phase.
      if (naechster.temp > ruhe[j].temp + 0.15) break;
      j++;
    }

    final dauer = ruhe[j].zeit.difference(ruhe[i].zeit).inSeconds / 60.0;
    final abfall = ruhe[i].temp - ruhe[j].temp;
    if (j - i + 1 >= _minPunkte &&
        dauer >= _minDauerMin &&
        abfall >= _minAbfallC) {
      final passung = _ausgleichsgerade(ruhe, i, j);
      if (passung != null) {
        ergebnis.add(
          Abkuehlung(
            typ: typFuer(ruhe[i].zeit),
            start: ruhe[i].zeit,
            startTempC: ruhe[i].temp,
            dauerMin: dauer,
            tauMin: passung.tau,
            umgebungC: passung.umgebung,
          ),
        );
      }
    }
    i = j + 1;
  }
  return ergebnis;
}

/// Legt die Gerade dT/dt = m·T + b durch das Segment und rechnet sie um.
({double tau, double umgebung})? _ausgleichsgerade(
  List<Messpunkt> punkte,
  int von,
  int bis,
) {
  final x = <double>[];
  final y = <double>[];
  for (var k = von; k < bis; k++) {
    final dt = punkte[k + 1].zeit.difference(punkte[k].zeit).inSeconds / 60.0;
    // Zu lange Intervalle ueberspringen: Ihre mittlere Steigung ist keine
    // Momentanaenderung mehr und wuerde die Zeitkonstante zu gross machen.
    if (dt <= 0 || dt > _maxFitIntervallMin) continue;
    // Mittlere Temperatur des Intervalls gegen die dort gemessene Steigung —
    // beides auf dieselbe Stelle bezogen, sonst entstuende ein Versatz.
    x.add((punkte[k].temp + punkte[k + 1].temp) / 2);
    y.add((punkte[k + 1].temp - punkte[k].temp) / dt);
  }
  if (x.length < _minStuetzstellen) return null;

  final steigung = steigungKleinsteQuadrate(x, y);
  if (steigung.isNaN || steigung >= -1e-4) return null;

  final mittelX = x.reduce((a, b) => a + b) / x.length;
  final mittelY = y.reduce((a, b) => a + b) / y.length;
  final abschnitt = mittelY - steigung * mittelX;

  final tau = -1 / steigung;
  final umgebung = -abschnitt / steigung;
  // Grenzen gegen Unsinn aus verrauschten Abschnitten.
  if (tau < 1 || tau > 240) return null;
  if (umgebung < -20 || umgebung > 60) return null;
  return (tau: tau, umgebung: umgebung);
}

/// Median-Zeitkonstante je Ladeart, mit Anzahl der Segmente.
class Abkuehlkennzahl {
  final int typ;
  final int n;
  final double tauMedianMin;
  final double startTempMedianC;

  const Abkuehlkennzahl({
    required this.typ,
    required this.n,
    required this.tauMedianMin,
    required this.startTempMedianC,
  });
}

/// Mindestzahl an Abkuehlphasen, ab der ein Median gezeigt wird.
///
/// Niedriger als bei den Ladekennzahlen, und das mit Absicht: Verwertbare
/// Abkuehlphasen sind selten. Sie brauchen einen warmen Akku, einen dunklen
/// Bildschirm und eine halbe Stunde Ruhe am Stueck — in acht Tagen Messung
/// kamen sechs zusammen. Bei fuenf je Ladegeraet bliebe die Auswertung auf
/// Dauer leer.
const minAbkuehlungenProTyp = 3;

/// Mindestzahl fuer die Gesamtangabe ueber alle Phasen hinweg.
const minAbkuehlungenGesamt = 3;

/// Die Zeitkonstante des Geraets ueber **alle** Phasen, auch die ohne
/// Zuordnung.
///
/// Das ist die ehrlichere Zahl, und sie ist die Hauptaussage der Karte. Was
/// nach dem Abstecken gemessen wird, ist eine Eigenschaft des Geraets und
/// seiner Umgebung, nicht des Ladegeraets: Der Luefter eines Pads laeuft
/// waehrend des Ladens, und danach liegt das Geraet nicht mehr darauf. Die
/// Aufteilung nach Ladegeraet steht deshalb bewusst nur daneben — sie zeigt
/// hoechstens, ob eine Ladeart das Geraet waermer zuruecklaesst.
Abkuehlkennzahl? abkuehlungGesamt(List<Abkuehlung> phasen) {
  if (phasen.length < minAbkuehlungenGesamt) return null;
  return Abkuehlkennzahl(
    typ: 0,
    n: phasen.length,
    tauMedianMin: median([for (final p in phasen) p.tauMin]),
    startTempMedianC: median([for (final p in phasen) p.startTempC]),
  );
}

List<Abkuehlkennzahl> abkuehlungJeTyp(List<Abkuehlung> phasen) {
  final proTyp = <int, List<Abkuehlung>>{};
  for (final phase in phasen) {
    if (phase.typ <= 0) continue; // ohne Zuordnung nicht vergleichbar
    proTyp.putIfAbsent(phase.typ, () => []).add(phase);
  }

  final typen = proTyp.keys.toList()..sort();
  return [
    for (final typ in typen)
      if (proTyp[typ]!.length >= minAbkuehlungenProTyp)
        Abkuehlkennzahl(
          typ: typ,
          n: proTyp[typ]!.length,
          tauMedianMin: median([for (final p in proTyp[typ]!) p.tauMin]),
          startTempMedianC: median([
            for (final p in proTyp[typ]!) p.startTempC,
          ]),
        ),
  ];
}

// ----------------------------------------------------- Waerme nach Ursache

/// Woher die Waerme kam, waehrend der Akku ueber einer Schwelle lag.
enum Waermequelle { laden, gebrauch, umgebung }

/// Minuten ueber einer Temperaturschwelle, aufgeteilt nach Ursache.
class Waermebilanz {
  final double schwelleC;

  /// Minuten je Ursache ueber den gesamten ausgewerteten Zeitraum.
  final Map<Waermequelle, double> minuten;

  /// Ausgewerteter Zeitraum in Tagen — daraus werden die Minuten je Tag.
  final double tage;

  const Waermebilanz({
    required this.schwelleC,
    required this.minuten,
    required this.tage,
  });

  double get gesamtMin =>
      minuten.values.fold(0.0, (summe, wert) => summe + wert);

  double proTag(Waermequelle quelle) =>
      tage <= 0 ? 0 : (minuten[quelle] ?? 0) / tage;

  double get gesamtProTag => tage <= 0 ? 0 : gesamtMin / tage;
}

/// Groesste Luecke, die noch als durchgehend gemessen gilt.
///
/// Im Doze schweigt der Broadcast; eine halbe Stunde ohne Messpunkt darf nicht
/// als "war die ganze Zeit warm" gezaehlt werden.
const _maxIntervallMin = 10.0;

/// Rechnet aus, wie viele Minuten der Akku ueber [schwellen] lag — getrennt
/// danach, ob dabei geladen wurde, der Bildschirm an war oder keines von
/// beidem.
///
/// Das ist die Zahl, die die These der App ueberhaupt erst pruefbar macht: Ist
/// das Laden der Hauptverursacher, oder faellt daneben viel mehr Waerme durch
/// Gebrauch an?
List<Waermebilanz> waermeNachUrsache(
  List<Messpunkt> ruhe,
  List<Session> sessions, {
  List<double> schwellen = const [35, 40, 45],
}) {
  // Beide Reihen zu einem Zeitstrahl zusammenfuehren. Die Ladepunkte tragen
  // ihre Ladeart, die Ruhepunkte die 0 — daran haengt die Ursache.
  final strahl =
      <({DateTime zeit, double temp, bool laedt, bool bildschirm})>[];
  for (final punkt in ruhe) {
    strahl.add((
      zeit: punkt.zeit,
      temp: punkt.temp,
      laedt: false,
      bildschirm: punkt.bildschirmAn ?? false,
    ));
  }
  for (final session in sessions) {
    for (final punkt in session.punkte) {
      strahl.add((
        zeit: punkt.zeit,
        temp: punkt.temp,
        laedt: true,
        bildschirm: punkt.bildschirmAn ?? false,
      ));
    }
  }
  if (strahl.length < 2) return const [];
  strahl.sort((a, b) => a.zeit.compareTo(b.zeit));

  final ergebnis = <Waermebilanz>[];
  for (final schwelle in schwellen) {
    final minuten = {for (final q in Waermequelle.values) q: 0.0};
    var erfasstMin = 0.0;

    for (var i = 0; i < strahl.length - 1; i++) {
      final dauer =
          strahl[i + 1].zeit.difference(strahl[i].zeit).inSeconds / 60.0;
      if (dauer <= 0 || dauer > _maxIntervallMin) continue;
      erfasstMin += dauer;
      if (strahl[i].temp < schwelle) continue;

      // Laden schlaegt Gebrauch: Liegt beides an, ist das Laden die Ursache,
      // die man mit einem anderen Ladegeraet aendern koennte.
      final quelle = strahl[i].laedt
          ? Waermequelle.laden
          : (strahl[i].bildschirm
                ? Waermequelle.gebrauch
                : Waermequelle.umgebung);
      minuten[quelle] = minuten[quelle]! + dauer;
    }

    ergebnis.add(
      Waermebilanz(
        schwelleC: schwelle,
        minuten: minuten,
        tage: erfasstMin / (60 * 24),
      ),
    );
  }
  return ergebnis;
}

// ------------------------------------------------- Bildschirm beim Laden

/// Vergleich einer Kennzahl bei eingeschaltetem und ausgeschaltetem Bildschirm.
class Bildschirmvergleich {
  final int typ;
  final int nAn;
  final int nAus;

  /// Median-Ladestrom bei Bildschirm an bzw. aus.
  final double stromAnA;
  final double stromAusA;

  const Bildschirmvergleich({
    required this.typ,
    required this.nAn,
    required this.nAus,
    required this.stromAnA,
    required this.stromAusA,
  });

  /// Wie viel Strom der eingeschaltete Bildschirm kostet.
  double get verlustA => stromAusA - stromAnA;
}

/// Wie stark ein eingeschalteter Bildschirm den Ladestrom druckt.
///
/// Erklaert die negativen Stromwerte, die in den Bestandsdaten am
/// Sessionanfang stehen: Da zog das Geraet mehr, als das Pad liefern konnte.
List<Bildschirmvergleich> bildschirmBeimLaden(List<Session> sessions) {
  final an = <int, List<double>>{};
  final aus = <int, List<double>>{};

  for (final session in sessions) {
    for (final punkt in session.punkte) {
      final zustand = punkt.bildschirmAn;
      if (zustand == null) continue; // alte Dateien ohne siebte Spalte
      // Nur unterhalb der Tapergrenze vergleichen, sonst mischt sich das
      // Abregeln gegen Ende hinein.
      if (punkt.soc >= socTaperGrenze) continue;
      (zustand ? an : aus).putIfAbsent(session.typ, () => []).add(punkt.strom);
    }
  }

  final typen = {...an.keys, ...aus.keys}.toList()..sort();
  return [
    for (final typ in typen)
      if ((an[typ]?.length ?? 0) >= minSamplesProBin &&
          (aus[typ]?.length ?? 0) >= minSamplesProBin)
        Bildschirmvergleich(
          typ: typ,
          nAn: an[typ]!.length,
          nAus: aus[typ]!.length,
          stromAnA: median(an[typ]!),
          stromAusA: median(aus[typ]!),
        ),
  ];
}
