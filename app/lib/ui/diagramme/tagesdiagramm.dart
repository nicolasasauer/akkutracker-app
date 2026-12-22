import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../model/bestand.dart';
import '../format.dart';
import '../gestaltung.dart';
import '../zeitachse.dart';

/// Ein Kalendertag als Verlauf: eine Messgroesse ueber 24 Stunden, Ladungen
/// als farbige Baender in der Farbe ihres Ladegeraets, darunter die Zeiten
/// mit eingeschaltetem Bildschirm.
///
/// Ausschnitt und Zeiger kommen aus einer [Zeitachse], die sich alle
/// Tagesdiagramme einer Seite teilen: Zoomen und Ablesen gelten in allen
/// gleich. Die Gesten beschreibt [ZoomGesten]. Die Werte am Zeiger stehen in
/// einer festen Leiste darueber, damit kein Tooltip unter dem Finger liegt.
class Tagesdiagramm extends StatefulWidget {
  final DateTime tag;
  final List<Tagespunkt> punkte;
  final double Function(Tagespunkt) wert;
  final String einheit;
  final int dez;
  final Color linie;
  final double hoehe;

  /// Gemeinsamer Ausschnitt und Zeiger. Ohne Angabe hat das Diagramm einen
  /// eigenen.
  final Zeitachse? zeit;

  /// Zeiten mit eingeschaltetem Bildschirm zeigen.
  final bool bildschirm;

  const Tagesdiagramm({
    super.key,
    required this.tag,
    required this.punkte,
    required this.wert,
    required this.einheit,
    required this.linie,
    this.zeit,
    this.dez = 1,
    this.hoehe = 180,
    this.bildschirm = true,
  });

  /// Der ganze Tag in Minuten seit Mitternacht.
  static const voll = Bereich(0, 1440);

  /// Kleinster Ausschnitt: zehn Minuten, also rund 20 Messpunkte.
  static const minSpanne = 10.0;

  @override
  State<Tagesdiagramm> createState() => _TagesdiagrammState();
}

class _TagesdiagrammState extends State<Tagesdiagramm> {
  Zeitachse? _eigene;

  Zeitachse get _zeit => widget.zeit ?? (_eigene ??= Zeitachse());

  @override
  void dispose() {
    _eigene?.dispose();
    super.dispose();
  }

  static const _links = 34.0;
  static const _unten = 18.0;

  double _minute(DateTime z) =>
      z
          .difference(
            DateTime(widget.tag.year, widget.tag.month, widget.tag.day),
          )
          .inSeconds /
      60.0;

  Tagespunkt? _naechster(double minute) {
    Tagespunkt? best;
    var abstand = double.infinity;
    for (final p in widget.punkte) {
      final d = (_minute(p.punkt.zeit) - minute).abs();
      if (d < abstand) {
        abstand = d;
        best = p;
      }
    }
    return abstand <= 20 ? best : null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _zeit.aenderungen,
      builder: (context, _) => _bauen(context),
    );
  }

  Widget _bauen(BuildContext context) {
    final f = Flaechen.von(context);
    final hell = Theme.of(context).brightness;
    final cursor = _zeit.zeiger.value;
    final sichtbar = _zeit.ausschnitt.value.sichtbar(Tagesdiagramm.voll);
    final treffer = cursor == null ? null : _naechster(cursor);

    // Kleinster und groesster Wert im sichtbaren Ausschnitt, rechts in der
    // Kopfzeile — beim Hineinzoomen der wichtigere Rahmen als der ganze Tag.
    double? lo, hi;
    for (final p in widget.punkte) {
      if (!sichtbar.enthaelt(_minute(p.punkt.zeit))) continue;
      final w = widget.wert(p);
      lo = lo == null ? w : math.min(lo, w);
      hi = hi == null ? w : math.max(hi, w);
    }

    final zahlen = TextStyle(
      fontSize: 12,
      color: f.tinte,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final leiste = treffer == null
        ? Text(
            widget.punkte.isEmpty
                ? 'Keine Messwerte an diesem Tag'
                : 'Antippen zum Ablesen',
            style: TextStyle(fontSize: 12, color: f.gedaempft),
          )
        : Text(
            '${uhrzeitAusMinuten(_minute(treffer.punkt.zeit))} · '
            '${zahl(widget.wert(treffer), dez: widget.dez)}${widget.einheit}'
            '${treffer.laedt ? ' · lädt' : ''}'
            '${treffer.punkt.bildschirmAn == true ? ' · Bildschirm an' : ''}',
            style: zahlen.copyWith(color: widget.linie),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 18,
          child: Row(
            children: [
              Expanded(child: leiste),
              if (lo != null && hi != null)
                Text(
                  '${zahl(lo, dez: widget.dez)} … '
                  '${zahl(hi, dez: widget.dez)}${widget.einheit}',
                  style: zahlen.copyWith(fontSize: 11, color: f.gedaempft),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        ZoomGesten(
          zeit: _zeit,
          voll: Tagesdiagramm.voll,
          minSpanne: Tagesdiagramm.minSpanne,
          links: _links,
          child: CustomPaint(
            size: Size(double.infinity, widget.hoehe),
            painter: _Maler(
              punkte: widget.punkte,
              minute: _minute,
              wert: widget.wert,
              linie: widget.linie,
              flaechen: f,
              farbe: (typ) => ladeartFarbe(typ, hell),
              cursor: cursor,
              sichtbar: sichtbar,
              bildschirm: widget.bildschirm,
              dez: widget.dez,
            ),
          ),
        ),
      ],
    );
  }
}

class _Maler extends CustomPainter {
  final List<Tagespunkt> punkte;
  final double Function(DateTime) minute;
  final double Function(Tagespunkt) wert;
  final Color linie;
  final Flaechen flaechen;
  final Color Function(int) farbe;
  final double? cursor;
  final Bereich sichtbar;
  final bool bildschirm;
  final int dez;

  _Maler({
    required this.punkte,
    required this.minute,
    required this.wert,
    required this.linie,
    required this.flaechen,
    required this.farbe,
    required this.cursor,
    required this.sichtbar,
    required this.bildschirm,
    required this.dez,
  });

  /// Groesster Abstand, ueber den die Linie noch verbunden wird.
  static const _lueckeMin = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    const links = _TagesdiagrammState._links;
    const unten = _TagesdiagrammState._unten;
    final balken = bildschirm ? 8.0 : 0.0;
    final plotOben = 4.0;
    final plotUnten = size.height - unten - balken - (bildschirm ? 4 : 0);
    final breite = size.width - links;
    double x(double min) => links + sichtbar.anteilVon(min) * breite;

    // Wertebereich auf runde Zahlen — nur ueber den sichtbaren Ausschnitt,
    // damit eine kleine Schwankung beim Hineinzoomen nicht platt bleibt.
    var lo = double.infinity, hi = double.negativeInfinity;
    for (final p in punkte) {
      if (!sichtbar.enthaelt(minute(p.punkt.zeit))) continue;
      final w = wert(p);
      lo = math.min(lo, w);
      hi = math.max(hi, w);
    }
    if (!lo.isFinite) {
      lo = 0;
      hi = 1;
    }
    final spanne = math.max(hi - lo, 2.0);
    final schritt = spanne > 40 ? 20.0 : (spanne > 12 ? 5.0 : 2.0);
    lo = (lo / schritt).floor() * schritt;
    hi = math.max(lo + schritt, (hi / schritt).ceil() * schritt);
    double y(double w) =>
        plotUnten - (w - lo) / (hi - lo) * (plotUnten - plotOben);

    final raster = Paint()
      ..color = flaechen.raster
      ..strokeWidth = 1;
    final schrift = TextStyle(fontSize: 10, color: flaechen.gedaempft);

    // Waagerechtes Raster mit Beschriftung
    for (var w = lo; w <= hi + 1e-9; w += schritt) {
      canvas.drawLine(Offset(links, y(w)), Offset(size.width, y(w)), raster);
      _text(
        canvas,
        zahl(w, dez: 0),
        Offset(0, y(w) - 6),
        schrift,
        links - 4,
        rechts: true,
      );
    }
    // Zeitraster: ganzer Tag alle sechs Stunden, gezoomt feiner.
    final ganz = sichtbar.spanne >= 1440 - 1e-6;
    final schrittMin = _zeitschritt(sichtbar.spanne);
    final erste = (sichtbar.von / schrittMin).ceil() * schrittMin;
    for (var m = erste; m <= sichtbar.bis + 1e-6; m += schrittMin) {
      final px = x(m.toDouble());
      canvas.drawLine(Offset(px, plotOben), Offset(px, plotUnten), raster);
      final text = ganz
          ? (m == 0 ? '0 Uhr' : '${m ~/ 60}')
          : uhrzeitAusMinuten(m.toDouble());
      final tp = TextPainter(
        text: TextSpan(text: text, style: schrift),
        textDirection: TextDirection.ltr,
      )..layout();
      // Am Rand nach innen schieben statt abschneiden.
      final lx = (px - tp.width / 2).clamp(links, size.width - tp.width);
      tp.paint(canvas, Offset(lx, size.height - unten + 4));
    }

    // Alles Weitere nur in der Zeichenflaeche: Gezoomt liegen Teile der
    // Linie links und rechts ausserhalb.
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(links, 0, size.width, size.height));

    // Ladungen als Baender — je zusammenhaengender Ladung eines.
    int? aktuelleLadung;
    int? aktuellerTyp;
    double? start;
    double? ende;
    void bandZeichnen() {
      final von = start, bis = ende, typ = aktuellerTyp;
      if (von == null || bis == null || typ == null) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            x(von),
            plotOben,
            math.max(x(bis), x(von) + 2),
            plotUnten,
          ),
          const Radius.circular(4),
        ),
        Paint()..color = farbe(typ).withValues(alpha: 0.16),
      );
    }

    for (final p in punkte) {
      final m = minute(p.punkt.zeit);
      final schluessel = p.laedt ? p.ladungId : null;
      if (schluessel != aktuelleLadung ||
          (ende != null && m - ende > _lueckeMin)) {
        bandZeichnen();
        aktuelleLadung = schluessel;
        aktuellerTyp = p.laedt ? p.typ : null;
        start = p.laedt ? m : null;
      }
      ende = m;
    }
    bandZeichnen();

    // Bildschirm an
    if (bildschirm) {
      final stift = Paint()
        ..color = flaechen.tinteZweit.withValues(alpha: 0.55);
      final bOben = plotUnten + 4;
      for (var i = 0; i < punkte.length; i++) {
        if (punkte[i].punkt.bildschirmAn != true) continue;
        final von = minute(punkte[i].punkt.zeit);
        final bis = i + 1 < punkte.length
            ? math.min(minute(punkte[i + 1].punkt.zeit), von + 10)
            : von + 1;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              x(von),
              bOben,
              math.max(x(bis), x(von) + 1.5),
              bOben + balken,
            ),
            const Radius.circular(2),
          ),
          stift,
        );
      }
    }

    // Linie, an Luecken unterbrochen
    final pfad = Path();
    double? vorher;
    for (final p in punkte) {
      final m = minute(p.punkt.zeit);
      final o = Offset(x(m), y(wert(p)));
      if (vorher == null || m - vorher > _lueckeMin) {
        pfad.moveTo(o.dx, o.dy);
      } else {
        pfad.lineTo(o.dx, o.dy);
      }
      vorher = m;
    }
    canvas.drawPath(
      pfad,
      Paint()
        ..color = linie
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();

    // Cursor
    final c = cursor;
    if (c != null && sichtbar.enthaelt(c)) {
      canvas.drawLine(
        Offset(x(c), plotOben),
        Offset(x(c), plotUnten),
        Paint()
          ..color = flaechen.tinte.withValues(alpha: 0.6)
          ..strokeWidth = 1,
      );
    }
  }

  /// Abstand der Zeitmarken in Minuten, passend zur sichtbaren Spanne.
  static int _zeitschritt(double spanne) {
    if (spanne > 12 * 60) return 360;
    if (spanne > 6 * 60) return 120;
    if (spanne > 3 * 60) return 60;
    if (spanne > 90) return 30;
    if (spanne > 45) return 15;
    if (spanne > 20) return 5;
    return 2;
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    TextStyle stil,
    double breite, {
    bool rechts = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: stil),
      textDirection: TextDirection.ltr,
      textAlign: rechts ? TextAlign.right : TextAlign.left,
    )..layout(minWidth: rechts ? breite : 0, maxWidth: breite);
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_Maler alt) =>
      alt.punkte != punkte ||
      alt.cursor != cursor ||
      alt.sichtbar != sichtbar ||
      alt.flaechen != flaechen ||
      alt.linie != linie;
}
