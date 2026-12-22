import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../model/kennzahlen.dart';
import '../achsen.dart';
import '../format.dart';
import '../gestaltung.dart';

/// Ein Punkt im Streudiagramm samt der Session dahinter.
class StreuPunkt {
  final Kennzahlen kennzahlen;
  final Color farbe;
  const StreuPunkt(this.kennzahlen, this.farbe);
}

/// Streudiagramm: eine Session je Punkt ueber der Kalenderzeit.
///
/// Macht Saisoneffekte und Geraetewechsel sichtbar — und weil jeder Punkt eine
/// echte Ladesession ist, laesst sich per Antippen nachsehen, welche.
class StreuDiagramm extends StatefulWidget {
  final List<StreuPunkt> punkte;

  /// Oeffnet den Verlauf der angetippten Session.
  final void Function(Kennzahlen)? aufDetails;

  const StreuDiagramm({super.key, required this.punkte, this.aufDetails});

  @override
  State<StreuDiagramm> createState() => _StreuDiagrammState();
}

class _StreuDiagrammState extends State<StreuDiagramm> {
  int? _gewaehlt;

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    if (widget.punkte.isEmpty) {
      return SizedBox(
        height: 200,
        child: Center(
          child: Text(
            'Kein Ladegerät ausgewählt',
            style: TextStyle(color: f.gedaempft),
          ),
        ),
      );
    }

    final werte = [
      for (final p in widget.punkte)
        (
          x: p.kennzahlen.start.millisecondsSinceEpoch.toDouble(),
          y: p.kennzahlen.deltaTMax,
          farbe: p.farbe,
        ),
    ];
    final minX = werte.map((w) => w.x).reduce((a, b) => a < b ? a : b);
    final maxX = werte.map((w) => w.x).reduce((a, b) => a > b ? a : b);
    final maxY = werte.map((w) => w.y).reduce((a, b) => a > b ? a : b);

    final schrittX = _zeitSchritt(minX, maxX);
    // Unter einem Monat Schrittweite waere "08/26" fuer jede Marke dasselbe.
    final tagesraster = schrittX < _monatMs * 0.9;
    final schrittY = schrittweite(maxY * 1.08);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 38,
          child: _Auslese(
            index: _gewaehlt,
            punkte: widget.punkte,
            aufDetails: widget.aufDetails,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 230,
          child: ScatterChart(
            ScatterChartData(
              minX: minX,
              maxX: maxX,
              minY: 0,
              maxY: maxY * 1.08,
              clipData: const FlClipData.all(),
              scatterSpots: [
                for (var i = 0; i < werte.length; i++)
                  ScatterSpot(
                    werte[i].x,
                    werte[i].y,
                    dotPainter: FlDotCirclePainter(
                      radius: _gewaehlt == i ? 5.5 : 3,
                      color: werte[i].farbe.withValues(
                        alpha: _gewaehlt == i ? 1 : 0.65,
                      ),
                      strokeWidth: 0,
                    ),
                  ),
              ],
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: schrittY,
                getDrawingHorizontalLine: (_) =>
                    FlLine(color: f.raster, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  axisNameWidget: Text(
                    'ΔT max [°C]',
                    style: TextStyle(fontSize: 11, color: f.tinteZweit),
                  ),
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 36,
                    interval: schrittY,
                    getTitlesWidget: (wert, meta) {
                      if (krummerRand(wert, meta.min, meta.max, schrittY)) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        zahl(wert, dez: dezFuer(schrittY)),
                        style: TextStyle(fontSize: 10, color: f.gedaempft),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30,
                    interval: schrittX,
                    getTitlesWidget: (wert, meta) {
                      // Den Randwert nicht beschriften: Er liegt dicht am
                      // letzten Rasterwert und faellt oft in denselben Monat,
                      // sodass zwei gleiche Beschriftungen uebereinander
                      // stehen.
                      if ((wert - meta.max).abs() < schrittX * 0.9) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          (tagesraster ? tagMonatKurz : monatJahrKurz)(
                            DateTime.fromMillisecondsSinceEpoch(wert.toInt()),
                          ),
                          style: TextStyle(fontSize: 10, color: f.gedaempft),
                        ),
                      );
                    },
                  ),
                ),
              ),
              scatterTouchData: ScatterTouchData(
                enabled: true,
                handleBuiltInTouches: false,
                touchTooltipData: ScatterTouchTooltipData(
                  getTooltipColor: (_) => Colors.transparent,
                  getTooltipItems: (_) => null,
                ),
                touchCallback: (ereignis, antwort) {
                  final index = antwort?.touchedSpot?.spotIndex;
                  if (index == null) return;
                  setState(() => _gewaehlt = index);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Ein Monat in Millisekunden, im Mittel.
  static const _monatMs = 30.44 * 24 * 3600 * 1000;

  /// Achsenabstand in Millisekunden.
  ///
  /// Auf einem schmalen Display passen hoechstens rund fuenf Beschriftungen
  /// nebeneinander — bei monatlichem Raster ueberlappten sie sonst zu einem
  /// unlesbaren Band.
  double _zeitSchritt(double minX, double maxX) {
    // Feste Monatsschritte waren der Fehler: Bei acht Tagen Spanne lag jede
    // Marke innerhalb von 0,9 Monaten am Rand und wurde unterdrueckt -- ein
    // Zeitdiagramm ganz ohne Zeitangabe. Die Leiter reicht deshalb von einem
    // Tag bis zu einem Jahr, und gewaehlt wird der kleinste Schritt, der
    // hoechstens fuenf Marken ergibt.
    const tag = 24.0 * 3600 * 1000;
    const leiter = <double>[
      tag,
      2 * tag,
      7 * tag,
      14 * tag,
      _monatMs,
      2 * _monatMs,
      3 * _monatMs,
      6 * _monatMs,
      12 * _monatMs,
    ];
    final spanne = maxX - minX;
    for (final schritt in leiter) {
      if (spanne / schritt <= 5) return schritt;
    }
    return leiter.last;
  }
}

class _Auslese extends StatelessWidget {
  final int? index;
  final List<StreuPunkt> punkte;
  final void Function(Kennzahlen)? aufDetails;

  const _Auslese({required this.index, required this.punkte, this.aufDetails});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    if (index == null || index! >= punkte.length) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Punkt antippen für die Eckdaten dieser Ladung',
          style: TextStyle(fontSize: 11.5, color: f.gedaempft),
        ),
      );
    }
    final p = punkte[index!];
    final k = p.kennzahlen;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: p.farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              datumZeit(k.start),
              style: TextStyle(fontSize: 12, color: f.tinteZweit),
            ),
            const SizedBox(width: 12),
            _Wert(beschriftung: 'ΔT', wert: '${zahl(k.deltaTMax)} °C'),
            const SizedBox(width: 12),
            _Wert(
              beschriftung: 'Dauer',
              wert: '${zahl(k.dauerMin, dez: 0)} min',
            ),
            const SizedBox(width: 12),
            _Wert(
              beschriftung: 'Laderate',
              wert: '${zahl(k.laderatePctH)} %/h',
            ),
            if (aufDetails != null) ...[
              const SizedBox(width: 10),
              TextButton(
                onPressed: () => aufDetails!(k),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Verlauf', style: TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Wert extends StatelessWidget {
  final String beschriftung;
  final String wert;
  const _Wert({required this.beschriftung, required this.wert});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$beschriftung ',
          style: TextStyle(fontSize: 11, color: f.gedaempft),
        ),
        Text(
          wert,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: f.tinte,
          ),
        ),
      ],
    );
  }
}
