/// Kennzahlen einer einzelnen Ladesession.
///
/// Die Felder entsprechen den Spalten von `session_kennzahlen.csv` aus der
/// Python-Auswertung. Felder, die nur unter Bedingungen berechnet werden
/// koennen, sind nullable statt NaN — das macht die Auswertung in der
/// Oberflaeche eindeutiger.
class Kennzahlen {
  final int typ;
  final DateTime start;
  final double dauerMin;
  final int nSamples;

  final double socStart;
  final double socEnde;
  final double deltaSoc;

  /// Auf eine Stunde hochgerechnete Laderate in Prozentpunkten.
  final double laderatePctH;

  /// Zeitgewichteter Mittelwert des Akkustroms.
  final double stromMittelA;

  /// Zeitgewichtete mittlere Ladeleistung.
  ///
  /// Enthaelt die Session Spannungswerte, ist das der Mittelwert der
  /// tatsaechlichen Momentanleistung U·I. Fehlt die Spannung (alle Dateien im
  /// Fuenf-Spalten-Format), bleibt es die Schaetzung ueber eine feste
  /// Zellspannung — [leistungGemessen] sagt, was von beidem gilt.
  final double leistungMittelW;

  /// Spitzenleistung als 95-%-Quantil der Momentanleistung.
  ///
  /// Kein Maximum: Ein einzelner Ausreisser waere die Decke des Rauschens,
  /// nicht die Leistungsfaehigkeit des Ladegeraets.
  final double leistungSpitzeW;

  /// Ob [leistungMittelW] gemessen (`true`) oder geschaetzt (`false`) ist.
  final bool leistungGemessen;

  /// Zeitgewichtete mittlere Akkuspannung; `null` ohne Spannungsdaten.
  final double? spannungMittelV;

  final double tempStart;

  /// Temperatur am Sessionende — zeigt, wie warm das Geraet uebergeben wird.
  final double tempEnde;

  final double tempMax;

  /// Anstieg ueber die Starttemperatur. Fairer als [tempMax], weil die
  /// Starttemperatur als Proxy fuer die Umgebungstemperatur wirkt.
  final double deltaTMax;
  final double zeitBisTmaxMin;

  /// Steigung der Ausgleichsgeraden ueber die erste Phase der Session.
  /// `null`, wenn die Session zu kurz oder zu duenn abgetastet war.
  final double? aufheizrateCMin;

  /// Temperaturplateau im letzten Drittel langer Sessions; `null` bei kurzen.
  final double? gleichgewichtTemp;
  final double? deltaTGleichgewicht;

  /// Aufsummierte Zeit oberhalb der kritischen Temperatur — Mass fuer die
  /// thermische Belastung des Akkus.
  final double zeitUeber40Min;

  /// Zeit unterhalb bzw. ab der Phasengrenze von 80 % Ladestand.
  final double dauerUnter80Min;
  final double dauerAb80Min;

  /// Laderate je Phase. `null`, wenn die Phase zu kurz war oder kein Zuwachs
  /// messbar ist — eine Rate aus zwei Minuten waere geraten.
  final double? laderateUnter80PctH;
  final double? laderateAb80PctH;

  /// Widersprechen sich Ladestand und Strom?
  ///
  /// Der Akku kann nicht gleichzeitig voller werden und entladen. Tritt das
  /// auf, sind die Stromwerte dieser Ladung unbrauchbar — Temperatur und
  /// Ladestand bleiben davon unberuehrt.
  ///
  /// Bekannte Ursache: Geraete, die den Strom in Mikroampere melden, wurden
  /// bis August 2026 bei kleinen Stroemen um Faktor 1000 zu gross gelesen.
  /// Das faellt genau dann auf, wenn ein Geraet den Ladestand haelt (etwa bei
  /// 80 %) und der Strom gegen null geht. Abgeleitet statt gespeichert: Die
  /// Regel gilt fuer alle Daten, auch fuer die bereits geschriebenen.
  bool get stromWidersprichtLadestand => deltaSoc > 0 && stromMittelA < 0;

  const Kennzahlen({
    required this.typ,
    required this.start,
    required this.dauerMin,
    required this.nSamples,
    required this.socStart,
    required this.socEnde,
    required this.deltaSoc,
    required this.laderatePctH,
    required this.stromMittelA,
    required this.leistungMittelW,
    required this.leistungSpitzeW,
    required this.leistungGemessen,
    required this.spannungMittelV,
    required this.tempStart,
    required this.tempEnde,
    required this.tempMax,
    required this.deltaTMax,
    required this.zeitBisTmaxMin,
    required this.aufheizrateCMin,
    required this.gleichgewichtTemp,
    required this.deltaTGleichgewicht,
    required this.zeitUeber40Min,
    required this.dauerUnter80Min,
    required this.dauerAb80Min,
    required this.laderateUnter80PctH,
    required this.laderateAb80PctH,
  });
}
