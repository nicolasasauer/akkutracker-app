/// Filter- und Analyseparameter.
///
/// Diese Werte sind 1:1 aus `auswertung.py` uebernommen und muessen mit ihr
/// synchron bleiben — der Golden-Test in `test/pipeline_test.dart` schlaegt
/// sonst fehl. Die Begruendung fuer jeden Wert steht im BERICHT.md, den das
/// Python-Skript pro Auswertung erzeugt.
library;

/// Sessions kuerzer als das gehen nicht in die Kennzahlen ein.
const int minDauerMin = 5;

/// Mindestanzahl Messpunkte pro Session.
const int minSamples = 8;

/// Luecke groesser als das => Session wird an der Stelle geteilt.
const int gapSplitMin = 10;

/// Fenster fuer die Aufheizrate (linearer Fit).
const int aufheizFensterMin = 10;

/// Gleichgewichtstemperatur nur fuer Sessions ab dieser Dauer.
const int plateauMinDauer = 20;

/// "Kritische" Temperatur in Grad Celsius.
const double tempSchwelle = 40.0;

/// Medianekurve nur zeigen, solange mindestens so viele Sessions beitragen.
const int minSessionsProBin = 8;

/// Throttling-/Ladekurve: Mindestsamples pro Bin.
const int minSamplesProBin = 30;

/// Naeherung fuer die Leistungsschaetzung P = U * I.
const double akkuSpannungV = 3.85;

/// Samples ab diesem Ladestand aus dem Throttling-Diagramm ausschliessen.
const int socTaperGrenze = 90;

/// Trennt die schnelle von der langsamen Ladephase.
///
/// Unterhalb laedt der Akku mit vollem Strom, darueber regelt das Handy ab —
/// genau der Unterschied, den man beim Vergleich zweier Ladegeraete sehen will.
const int socPhasengrenze = 80;

/// Kuerzere Phasen ergeben keine belastbare Laderate.
const int phaseMinDauerMin = 2;

/// Quantil fuer die Spitzenleistung.
///
/// Bewusst kein Maximum: Der Ladestrom rauscht von Sample zu Sample, und ein
/// einzelner Ausreisser waere die Decke des Rauschens statt der
/// Leistungsfaehigkeit des Geraets.
const double leistungSpitzeQ = 0.95;

/// Breite eines Strom-Bins in Ampere.
///
/// Ein Viertelampere: fein genug, um ein schwaches von einem starken
/// Ladegeraet zu trennen, grob genug, dass je Bin genug Messpunkte
/// zusammenkommen.
const double stromBinA = 0.25;
