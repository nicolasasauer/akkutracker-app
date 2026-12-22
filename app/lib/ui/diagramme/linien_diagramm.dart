import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../analyse/statistik.dart';
import '../achsen.dart';
import '../format.dart';
import '../gestaltung.dart';
import '../zeitachse.dart';

/// Eine Datenreihe im Liniendiagramm.
class Serie {
  final int typ;
  final String name;
  final Color farbe;
  final List<FlSpot> punkte;

  /// Optionales Quartilband (25–75 %).
  final List<FlSpot>? bandUnten;
  final List<FlSpot>? bandOben;

  /// Einzelne Sessionverlaeufe, duenn und halbtransparent gezeichnet.
  ///
  /// Wird bei Ladearten genutzt, die noch zu wenige Sessions fuer einen Median
  /// haben — dort ist [punkte] leer.
  final List<List<FlSpot>> einzel;

  /// Eigene Einheit und Nachkommastellen fuer die Ableseleiste.
  ///
  /// Nur noetig, wenn mehrere Groessen in einem Diagramm liegen — sonst gilt
  /// die Angabe am Diagramm selbst.
  final String? einheit;
  final int? dez;

  /// Rechnet einen gezeichneten y-Wert in den echten Messwert zurueck.
  ///
  /// Liegen Groessen mit verschiedenen Einheiten in einem Diagramm, muessen
  /// sie auf eine gemeinsame Skala normiert werden, sonst waere die eine
  /// Kurve ein Strich am oberen Rand und die andere einer am unteren. Beim
  /// Ablesen soll aber der echte Wert stehen — dafuer dieser Rueckweg.
  final double Function(double)? zurueck;

  const Serie({
    required this.typ,
    required this.name,
    required this.farbe,
    required this.punkte,
    this.bandUnten,
    this.bandOben,
    this.einzel = const [],
    this.einheit,
    this.dez,
    this.zurueck,
  });

  /// Hat die Serie ueberhaupt etwas zu zeichnen?
  bool get hatDaten => punkte.isNotEmpty || einzel.any((e) => e.isNotEmpty);

  /// Nur Einzelverlaeufe, kein Median.
  bool get nurEinzel => punkte.isEmpty && einzel.isNotEmpty;
}

/// Liniendiagramm mit Messcursor statt Tooltip.
///
/// Auf einem Touchscreen taugt ein schwebender Tooltip nichts — er liegt unter
/// dem Finger. Stattdessen wandert beim Tippen und Ziehen eine senkrechte Linie
/// durch das Diagramm, und die Werte aller sichtbaren Ladearten erscheinen in
/// einer festen Leiste darueber. Die Leiste hat immer dieselbe Hoehe, damit das
/// Layout beim Ablesen nicht springt.
///
/// Zoomen und Schieben sind bewusst auf die x-Achse beschraenkt
/// ([FlScaleAxis.horizontal]): Sonst wuerde die Geste mit dem vertikalen
/// Scrollen der Seite kollidieren.
class LinienDiagramm extends StatefulWidget {
  final List<Serie> serien;
  final String xAchse;
  final String yAchse;
  final String xEinheit;
  final String yEinheit;
  final int dezY;
  final int dezX;

  /// Eigene Beschriftung der x-Werte, etwa Monate statt Zahlen. Ein leerer
  /// Text laesst die Achsenmarke weg.
  final String Function(double)? xText;
  final bool punkteZeigen;
  final bool bandZeigen;

  /// Wie weit ein Kurvenpunkt vom Cursor entfernt sein darf, um noch abgelesen
  /// zu werden. Verhindert, dass eine frueh endende Kurve ihren letzten Wert
  /// weiter anzeigt.
  final double xToleranz;

  /// Was steht da, wenn Ladegeraete ausgewaehlt sind, aber noch keine Kurve
  /// zustande kommt? Ohne Begruendung sucht der Nutzer den Fehler bei sich.
  final String? zuWenigDatenText;

  /// Muss die Nulllinie im Bild sein?
  ///
  /// Richtig fuer Groessen, bei denen die Null etwas bedeutet — eine
  /// Temperaturdifferenz, ein Strom mit Vorzeichen. Falsch fuer absolute
  /// Groessen: Eine Akkuspannung bewegt sich zwischen 3,6 und 4,3 V, und eine
  /// Achse von 0 bis 4 macht daraus einen Strich am oberen Rand, auf dem man
  /// nichts mehr erkennt. Dasselbe gilt fuer die absolute Temperatur.
  final bool nullLinieZeigen;

  /// Beschriftung der y-Achse anzeigen?
  ///
  /// Aus, wenn mehrere Groessen normiert uebereinanderliegen: Dann haette eine
  /// Zahl an der Achse keine Bedeutung mehr. Die echten Werte stehen in der
  /// Ableseleiste.
  final bool yAchseZeigen;

  /// Gemeinsamer Ausschnitt und Zeiger mehrerer Diagramme.
  ///
  /// Mit Angabe laesst sich die x-Achse mit zwei Fingern zoomen, gezoomt
  /// verschieben, und der Zeiger gilt in allen Diagrammen derselben
  /// [Zeitachse] (Gesten siehe [ZoomGesten]). Ohne Angabe bleibt es beim
  /// Messcursor ohne Zoom — die Auswertung vergleicht ganze Kurven, dort
  /// wuerde ein Ausschnitt mehr verstecken als zeigen.
  final Zeitachse? zeit;

  /// Kleinster Ausschnitt in x-Einheiten, nur mit [zeit].
  final double minSpanne;

  const LinienDiagramm({
    super.key,
    required this.serien,
    required this.xAchse,
    required this.yAchse,
    this.xEinheit = '',
    this.yEinheit = '',
    this.dezY = 1,
    this.dezX = 0,
    this.xText,
    this.punkteZeigen = false,
    this.bandZeigen = false,
    this.xToleranz = 2.5,
    this.zuWenigDatenText,
    this.yAchseZeigen = true,
    this.nullLinieZeigen = true,
    this.zeit,
    this.minSpanne = 3,
  });

  @override
  State<LinienDiagramm> createState() => _LinienDiagrammState();
}

class _LinienDiagrammState extends State<LinienDiagramm> {
  double? _eigenerCursor;

  double? get _cursorX => widget.zeit?.zeiger.value ?? _eigenerCursor;

  @override
  void initState() {
    super.initState();
    widget.zeit?.aenderungen.addListener(_neu);
  }

  @override
  void didUpdateWidget(LinienDiagramm alt) {
    super.didUpdateWidget(alt);
    if (alt.zeit != widget.zeit) {
      alt.zeit?.aenderungen.removeListener(_neu);
      widget.zeit?.aenderungen.addListener(_neu);
    }
  }

  @override
  void dispose() {
    widget.zeit?.aenderungen.removeListener(_neu);
    super.dispose();
  }

  void _neu() {
    if (mounted) setState(() {});
  }

  double? _wertBei(Serie serie, double x) {
    // Ohne Median wird der erste Einzelverlauf abgelesen — bei einer neuen
    // Ladeart mit genau einer Session ist das genau ihr Wert.
    final quelle = serie.punkte.isNotEmpty
        ? serie.punkte
        : (serie.einzel.isEmpty ? const <FlSpot>[] : serie.einzel.first);
    if (quelle.isEmpty) return null;

    var bester = quelle.first;
    var abstand = (bester.x - x).abs();
    for (final punkt in quelle) {
      final d = (punkt.x - x).abs();
      if (d < abstand) {
        abstand = d;
        bester = punkt;
      }
    }
    return abstand <= widget.xToleranz ? bester.y : null;
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final sichtbar = widget.serien.where((s) => s.hatDaten).toList();

    if (sichtbar.isEmpty) {
      // Zwischen "nichts ausgewaehlt" und "ausgewaehlt, aber noch zu wenig
      // gemessen" unterscheiden — sonst wirkt eine duenne Datenlage wie ein
      // Fehler in der App. Der zweite Fall braucht ausserdem eine Begruendung,
      // sonst sucht der Nutzer den Fehler bei sich.
      final text = widget.serien.isEmpty
          ? 'Kein Ladegerät ausgewählt'
          : widget.zuWenigDatenText ??
                'Für diese Darstellung liegen noch keine Daten vor';
      return SizedBox(
        height: 200,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: f.gedaempft),
            ),
          ),
        ),
      );
    }

    // Wertebereich ueber alle Serien (inklusive Baendern, falls gezeigt).
    // Erst die x-Achse ueber alles, dann die y-Achse nur ueber den sichtbaren
    // Ausschnitt: Gezoomt soll eine kleine Schwankung nicht platt bleiben,
    // nur weil anderswo in der Ladung groessere Werte stehen.
    var minX = double.infinity, maxX = -double.infinity;
    for (final serie in sichtbar) {
      for (final p in [...serie.punkte, ...serie.einzel.expand((e) => e)]) {
        if (p.x < minX) minX = p.x;
        if (p.x > maxX) maxX = p.x;
      }
    }
    // Eigene Beschriftungen wie "07/26" sind breiter als Zahlen und wuerden am
    // Rand abgeschnitten.
    if (widget.xText != null) {
      final rand = (maxX - minX) * 0.05;
      minX -= rand;
      maxX += rand;
    }
    final voll = Bereich(minX, maxX);
    final ausschnitt = widget.zeit?.ausschnitt.value.sichtbar(voll) ?? voll;
    bool imBild(FlSpot p) => p.x >= ausschnitt.von && p.x <= ausschnitt.bis;

    var minY = double.infinity, maxY = -double.infinity;
    void beruecksichtigen(FlSpot p) {
      if (!imBild(p)) return;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }

    for (final serie in sichtbar) {
      serie.punkte.forEach(beruecksichtigen);
      for (final linie in serie.einzel) {
        linie.forEach(beruecksichtigen);
      }
      if (widget.bandZeigen) {
        serie.bandUnten?.forEach(beruecksichtigen);
        serie.bandOben?.forEach(beruecksichtigen);
      }
    }
    // Ein einzelner Ausreisser darf die Skalierung nicht bestimmen. In echten
    // Daten stand einmal ein Stromwert von -7 A zwischen lauter Werten um
    // 1 A; danach lief die Achse von -5 bis 1,5 und alle Kurven klebten in der
    // obersten Zeile. Weichen die Raender stark vom robusten Bereich ab, gilt
    // der robuste — die Ausreisserspitze laeuft dann sichtbar aus dem Bild,
    // statt alles andere platt zu druecken.
    final alleY = <double>[];
    Iterable<double> ys(Iterable<FlSpot> ps) =>
        ps.where(imBild).map((p) => p.y);
    for (final serie in sichtbar) {
      alleY.addAll(ys(serie.punkte));
      for (final linie in serie.einzel) {
        alleY.addAll(ys(linie));
      }
      if (widget.bandZeigen) {
        alleY.addAll(ys(serie.bandUnten ?? const []));
        alleY.addAll(ys(serie.bandOben ?? const []));
      }
    }
    if (!minY.isFinite) {
      // Nichts im Ausschnitt — kann nur bei einer Luecke passieren.
      minY = 0;
      maxY = 1;
    }
    if (alleY.length >= 20) {
      final unten = quantil(alleY, 0.01);
      final oben = quantil(alleY, 0.99);
      final robust = oben - unten;
      if (robust > 0 && (maxY - minY) > robust * 4) {
        minY = unten;
        maxY = oben;
      }
    }

    if (widget.nullLinieZeigen) {
      if (minY > 0) minY = 0; // Nulllinie gehoert bei dieser Groesse ins Bild
      if (maxY < 0) maxY = 0;
    }
    if (maxY <= minY) maxY = minY + 1; // entartete Faelle abfangen
    final polster = (maxY - minY) * 0.08;
    minY -= polster;
    maxY += polster;

    // Reihenfolge der Balken: erst die unsichtbaren Bandgrenzen (damit die
    // Flaechen hinter den Linien liegen), dann die Medianlinien.
    final balken = <LineChartBarData>[];
    final zwischen = <BetweenBarsData>[];
    if (widget.bandZeigen) {
      for (final serie in sichtbar) {
        if (serie.bandUnten == null || serie.bandOben == null) continue;
        final index = balken.length;
        balken.add(_unsichtbar(serie.bandUnten!));
        balken.add(_unsichtbar(serie.bandOben!));
        zwischen.add(
          BetweenBarsData(
            fromIndex: index,
            toIndex: index + 1,
            color: serie.farbe.withValues(alpha: 0.15),
          ),
        );
      }
    }
    // Einzelverlaeufe zuerst und duenner, damit sie hinter den Medianlinien
    // liegen und nicht mit ihnen verwechselt werden.
    for (final serie in sichtbar) {
      for (final linie in serie.einzel) {
        if (linie.isEmpty) continue;
        balken.add(
          LineChartBarData(
            spots: linie,
            isCurved: false,
            color: serie.farbe.withValues(alpha: 0.55),
            barWidth: 1.2,
            dotData: const FlDotData(show: false),
          ),
        );
      }
    }
    for (final serie in sichtbar) {
      if (serie.punkte.isEmpty) continue;
      balken.add(
        LineChartBarData(
          spots: serie.punkte,
          isCurved: false,
          color: serie.farbe,
          barWidth: 2,
          dotData: FlDotData(
            show: widget.punkteZeigen,
            getDotPainter: (spot, prozent, bar, index) => FlDotCirclePainter(
              radius: 2.5,
              color: serie.farbe,
              strokeWidth: 0,
            ),
          ),
        ),
      );
    }

    final schrittY = schrittweite(maxY - minY);
    final schrittX = schrittweite(ausschnitt.spanne);
    final dezX = widget.zeit == null
        ? widget.dezX
        : math.max(widget.dezX, dezFuer(schrittX));
    final zeit = widget.zeit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Ableseleiste(
          cursorX: _cursorX,
          serien: sichtbar,
          wertBei: _wertBei,
          xEinheit: widget.xEinheit,
          yEinheit: widget.yEinheit,
          dezX: dezX,
          xText: widget.xText,
          dezY: widget.dezY,
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 230,
          child: _gesten(
            zeit,
            voll,
            LineChart(
              // Kein Zoom: Sobald eine Skalierungsachse gesetzt ist, legt
              // fl_chart einen InteractiveViewer ueber das Diagramm, und dessen
              // Gestenerkennung beansprucht das Ziehen fuer sich — der
              // Messcursor bekaeme es nie zu sehen und liesse sich nur durch
              // erneutes Antippen versetzen. Beides auf derselben
              // Einfinger-Geste geht nicht, und das Ablesen ist hier das
              // wichtigere Werkzeug.
              transformationConfig: const FlTransformationConfig(
                scaleAxis: FlScaleAxis.none,
              ),
              LineChartData(
                minX: ausschnitt.von,
                maxX: ausschnitt.bis,
                minY: minY,
                maxY: maxY,
                lineBarsData: balken,
                betweenBarsData: zwischen,
                clipData: const FlClipData.all(),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: schrittY,
                  getDrawingHorizontalLine: (_) =>
                      FlLine(color: f.raster, strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    if (minY < 0 && maxY > 0)
                      HorizontalLine(y: 0, color: f.achse, strokeWidth: 1),
                  ],
                  verticalLines: [
                    if (_cursorX != null)
                      VerticalLine(
                        x: _cursorX!,
                        color: f.gedaempft,
                        strokeWidth: 1,
                        dashArray: const [4, 3],
                      ),
                  ],
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    // Ohne Achsenwerte auch keine Achsenbeschriftung: Sie wuerde
                    // sonst in den schmalen Rand laufen und abgeschnitten.
                    // FittedBox statt blankem Text: Reicht der Platz nicht,
                    // wird die Beschriftung kleiner statt abgeschnitten. Vorher
                    // stand da "Leistung [W" mit fehlender Klammer.
                    axisNameWidget: widget.yAchseZeigen
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.yAchse,
                              style: TextStyle(
                                fontSize: 11,
                                color: f.tinteZweit,
                              ),
                            ),
                          )
                        : null,
                    axisNameSize: widget.yAchseZeigen ? 16 : 0,
                    sideTitles: SideTitles(
                      showTitles: widget.yAchseZeigen,
                      reservedSize: widget.yAchseZeigen ? 44 : 8,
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
                    axisNameWidget: Text(
                      widget.xAchse,
                      style: TextStyle(fontSize: 11, color: f.tinteZweit),
                    ),
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: schrittX,
                      getTitlesWidget: (wert, meta) {
                        if (krummerRand(wert, meta.min, meta.max, schrittX)) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            widget.xText?.call(wert) ?? zahl(wert, dez: dezX),
                            style: TextStyle(fontSize: 10, color: f.gedaempft),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  // Mit Zeitachse uebernimmt ZoomGesten Tippen und Ziehen.
                  enabled: zeit == null,
                  // Der eingebaute Tooltip wird nicht gebraucht — die Werte
                  // stehen in der Leiste ueber dem Diagramm.
                  handleBuiltInTouches: false,
                  touchSpotThreshold: 24,
                  touchCallback: (ereignis, antwort) {
                    final treffer = antwort?.lineBarSpots;
                    // Der Cursor bleibt nach dem Loslassen stehen. Wuerde er
                    // beim Abheben des Fingers verschwinden, waere der Wert
                    // genau dann weg, wenn man ihn ablesen will.
                    if (treffer == null || treffer.isEmpty) return;
                    setState(() => _eigenerCursor = treffer.first.x);
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Mit Zeitachse die Zoom- und Zeigergesten um das Diagramm legen.
  Widget _gesten(Zeitachse? zeit, Bereich voll, Widget diagramm) {
    if (zeit == null) return diagramm;
    return ZoomGesten(
      zeit: zeit,
      voll: voll,
      minSpanne: widget.minSpanne,
      // Breite der linken Achse wie unten in leftTitles: Name + Werte.
      links: widget.yAchseZeigen ? 16 + 44 : 8,
      child: diagramm,
    );
  }

  LineChartBarData _unsichtbar(List<FlSpot> punkte) => LineChartBarData(
    spots: punkte,
    isCurved: false,
    barWidth: 0,
    color: Colors.transparent,
    dotData: const FlDotData(show: false),
  );
}

/// Feste Leiste ueber dem Diagramm, die die Werte am Cursor zeigt.
class _Ableseleiste extends StatelessWidget {
  final double? cursorX;
  final List<Serie> serien;
  final double? Function(Serie, double) wertBei;
  final String xEinheit;
  final String yEinheit;
  final int dezX;
  final int dezY;
  final String Function(double)? xText;

  const _Ableseleiste({
    required this.cursorX,
    required this.serien,
    required this.wertBei,
    required this.xEinheit,
    required this.yEinheit,
    required this.dezX,
    required this.dezY,
    this.xText,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);

    // Ohne Cursor dient die Leiste als Legende, mit Cursor zeigt sie zusaetzlich
    // die Werte. So ist immer erkennbar, welche Farbe zu welcher Ladeart
    // gehoert, ohne dass das Diagramm zusaetzliche Hoehe kostet oder die
    // Kurven direkt beschriftet werden muessten.
    final eintraege = <Widget>[];
    for (final serie in serien) {
      final wert = cursorX == null ? null : wertBei(serie, cursorX!);
      if (cursorX != null && wert == null) continue;
      eintraege.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: serie.farbe,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              kurzname(serie.name),
              style: TextStyle(fontSize: 11.5, color: f.tinteZweit),
            ),
            if (wert != null) ...[
              const SizedBox(width: 5),
              Text(
                '${zahl(serie.zurueck?.call(wert) ?? wert, dez: serie.dez ?? dezY)}'
                '${serie.einheit ?? yEinheit}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: f.tinte,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: 38,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            cursorX == null
                ? 'Tippen & ziehen'
                : xText?.call(cursorX!) ??
                      '${zahl(cursorX, dez: dezX)}$xEinheit',
            style: TextStyle(
              fontSize: 11.5,
              color: f.gedaempft,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Container(
            width: 1,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: f.raster,
          ),
          Expanded(
            // Verlauf am rechten Rand: Die Leiste laesst sich wischen, wenn
            // mehr Eintraege da sind als hineinpassen -- das sah man ihr
            // vorher nicht an, bei vier Ladegeraeten fehlte das vierte
            // scheinbar einfach. Passt alles hinein, liegt der Verlauf ueber
            // leerem Grund und ist unsichtbar.
            child: ShaderMask(
              shaderCallback: (flaeche) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Colors.white, Colors.white, Colors.transparent],
                stops: [0, 0.9, 1],
              ).createShader(flaeche),
              blendMode: BlendMode.dstIn,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < eintraege.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      eintraege[i],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
