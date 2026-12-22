import 'package:flutter/material.dart';

import '../../analyse/statistik.dart';
import '../achsen.dart';
import '../format.dart';
import '../gestaltung.dart';

/// Die Fuenf-Zahlen-Zusammenfassung einer Ladeart.
class BoxWerte {
  final String name;
  final Color farbe;
  final double q25;
  final double median;
  final double q75;
  final double unten;
  final double oben;
  final int anzahl;

  const BoxWerte({
    required this.name,
    required this.farbe,
    required this.q25,
    required this.median,
    required this.q75,
    required this.unten,
    required this.oben,
    required this.anzahl,
  });

  /// Baut die Kennwerte aus einer Werteliste.
  ///
  /// Die Whisker enden beim letzten Wert innerhalb des 1,5-fachen
  /// Interquartilsabstands (Tukey) — Ausreisser darueber hinaus werden nicht
  /// gezeichnet, weil einzelne extreme Sessions sonst die ganze Skala
  /// stauchen und den Vergleich zwischen den Ladearten unlesbar machen.
  static BoxWerte? aus(String name, Color farbe, Iterable<double> rohwerte) {
    final werte = rohwerte.where((w) => !w.isNaN).toList()..sort();
    if (werte.length < 3) return null;
    final q25 = quantilSortiert(werte, 0.25);
    final q50 = quantilSortiert(werte, 0.5);
    final q75 = quantilSortiert(werte, 0.75);
    final spanne = 1.5 * (q75 - q25);
    var unten = q25, oben = q75;
    for (final w in werte) {
      if (w >= q25 - spanne && w < unten) unten = w;
      if (w <= q75 + spanne && w > oben) oben = w;
    }
    return BoxWerte(
      name: name,
      farbe: farbe,
      q25: q25,
      median: q50,
      q75: q75,
      unten: unten,
      oben: oben,
      anzahl: werte.length,
    );
  }
}

/// Boxplot-Vergleich mehrerer Ladearten.
///
/// Selbst gezeichnet, weil `fl_chart` keine Boxplots kennt — als Zeichnung ist
/// das ueberschaubar und spart eine schwergewichtige zweite
/// Diagrammbibliothek.
class Boxplot extends StatelessWidget {
  final List<BoxWerte> boxen;
  final String einheit;
  final int dez;

  const Boxplot({
    super.key,
    required this.boxen,
    this.einheit = '',
    this.dez = 1,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    if (boxen.isEmpty) {
      // Ein Boxplot braucht mindestens drei Sessions — sonst beschreibt er nur
      // Rauschen. Das gehoert erklaert, sonst wirkt die leere Flaeche wie ein
      // Fehler.
      return SizedBox(
        height: 160,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Für einen Vergleich braucht es mindestens drei Sessions je '
              'Ladeart. Die Einzelwerte stehen in der Tabellenansicht.',
              textAlign: TextAlign.center,
              style: TextStyle(color: f.gedaempft),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 46.0 * boxen.length + 26,
      child: CustomPaint(
        size: Size.infinite,
        painter: _BoxplotMaler(
          boxen: boxen,
          flaechen: f,
          einheit: einheit,
          dez: dez,
          textRichtung: Directionality.of(context),
        ),
      ),
    );
  }
}

/// Zeichnet die Boxen liegend — auf einem schmalen Handydisplay ist das die
/// einzige Anordnung, bei der die Namen der Ladearten lesbar bleiben.
class _BoxplotMaler extends CustomPainter {
  final List<BoxWerte> boxen;
  final Flaechen flaechen;
  final String einheit;
  final int dez;
  final TextDirection textRichtung;

  _BoxplotMaler({
    required this.boxen,
    required this.flaechen,
    required this.einheit,
    required this.dez,
    required this.textRichtung,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const linksBreite = 104.0;
    const rechtsRand = 8.0;
    final plotLinks = linksBreite;
    final plotBreite = size.width - linksBreite - rechtsRand;
    if (plotBreite <= 0) return;

    var min = double.infinity, max = -double.infinity;
    for (final b in boxen) {
      if (b.unten < min) min = b.unten;
      if (b.oben > max) max = b.oben;
    }
    if (min > 0) min = 0;
    if (max == min) max = min + 1;
    final polster = (max - min) * 0.05;
    min -= polster;
    max += polster;

    double x(double wert) =>
        plotLinks + (wert - min) / (max - min) * plotBreite;

    final rasterStift = Paint()
      ..color = flaechen.raster
      ..strokeWidth = 1;
    final achsenStift = Paint()
      ..color = flaechen.achse
      ..strokeWidth = 1;

    // Achsenbeschriftung unten — auf runde Zahlen gerastert, nicht einfach den
    // Wertebereich in vier Teile geschnitten.
    final unterkante = size.height - 20;
    final schritt = schrittweite(max - min, maxAbschnitte: 5);
    for (final wert in rasterwerte(min, max, schritt)) {
      final px = x(wert);
      canvas.drawLine(Offset(px, 0), Offset(px, unterkante), rasterStift);
      _text(
        canvas,
        zahl(wert, dez: dezFuer(schritt)),
        Offset(px, unterkante + 4),
        farbe: flaechen.gedaempft,
        groesse: 10,
        ausrichtung: _Ausrichtung.mitte,
      );
    }
    if (min < 0 && max > 0) {
      canvas.drawLine(Offset(x(0), 0), Offset(x(0), unterkante), achsenStift);
    }

    for (var i = 0; i < boxen.length; i++) {
      final b = boxen[i];
      final mitte = 23.0 + i * 46.0;
      final hoehe = 18.0;

      // Name und Anzahl links
      _text(
        canvas,
        b.name,
        Offset(0, mitte - 12),
        farbe: flaechen.tinte,
        groesse: 11,
        maxBreite: linksBreite - 8,
      );
      _text(
        canvas,
        'n=${b.anzahl}',
        Offset(0, mitte + 1),
        farbe: flaechen.gedaempft,
        groesse: 10,
        maxBreite: linksBreite - 8,
      );

      // Whisker
      final whiskerStift = Paint()
        ..color = flaechen.gedaempft
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(x(b.unten), mitte),
        Offset(x(b.q25), mitte),
        whiskerStift,
      );
      canvas.drawLine(
        Offset(x(b.q75), mitte),
        Offset(x(b.oben), mitte),
        whiskerStift,
      );
      for (final wert in [b.unten, b.oben]) {
        canvas.drawLine(
          Offset(x(wert), mitte - 5),
          Offset(x(wert), mitte + 5),
          whiskerStift,
        );
      }

      // Box
      final kasten = Rect.fromLTRB(
        x(b.q25),
        mitte - hoehe / 2,
        x(b.q75),
        mitte + hoehe / 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(kasten, const Radius.circular(3)),
        Paint()..color = b.farbe.withValues(alpha: 0.35),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(kasten, const Radius.circular(3)),
        Paint()
          ..color = b.farbe
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );

      // Median
      canvas.drawLine(
        Offset(x(b.median), mitte - hoehe / 2),
        Offset(x(b.median), mitte + hoehe / 2),
        Paint()
          ..color = flaechen.tinte
          ..strokeWidth = 2,
      );

      // Medianwert neben die Box schreiben - bevorzugt rechts. Reicht der
      // Platz dort nicht, wandert er nach links: Sonst bliebe ausgerechnet der
      // groesste Wert, der am weitesten rechts liegt, ohne Beschriftung.
      final beschriftung = '${zahl(b.median, dez: dez)}$einheit';
      if (x(b.oben) + 46 < size.width) {
        _text(
          canvas,
          beschriftung,
          Offset(x(b.oben) + 6, mitte - 7),
          farbe: flaechen.tinteZweit,
          groesse: 11,
        );
      } else {
        _text(
          canvas,
          beschriftung,
          Offset(x(b.unten) - 6, mitte - 7),
          farbe: flaechen.tinteZweit,
          groesse: 11,
          ausrichtung: _Ausrichtung.rechts,
        );
      }
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset position, {
    required Color farbe,
    required double groesse,
    double? maxBreite,
    _Ausrichtung ausrichtung = _Ausrichtung.links,
  }) {
    final maler = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: farbe, fontSize: groesse),
      ),
      textDirection: textRichtung,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxBreite ?? double.infinity);
    final versatz = switch (ausrichtung) {
      _Ausrichtung.links => position,
      _Ausrichtung.mitte => Offset(position.dx - maler.width / 2, position.dy),
      _Ausrichtung.rechts => Offset(position.dx - maler.width, position.dy),
    };
    maler.paint(canvas, versatz);
  }

  @override
  bool shouldRepaint(_BoxplotMaler alt) =>
      alt.boxen != boxen || alt.flaechen != flaechen;
}

enum _Ausrichtung { links, mitte, rechts }
