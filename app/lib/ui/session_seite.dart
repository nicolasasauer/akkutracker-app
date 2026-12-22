import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../analyse/aggregation.dart';
import '../analyse/konstanten.dart';
import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import 'diagramme/linien_diagramm.dart';
import 'erklaerung.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'zeitachse.dart';

/// Der Verlauf einer einzelnen Ladesession.
///
/// Die Übersichtsdiagramme zeigen den Median über viele Sessions — der ist gut
/// für den Vergleich der Ladearten, verwischt aber, was in einer konkreten
/// Ladung passiert ist. Diese Seite zeigt die Rohmesspunkte einer Session und
/// stellt ihnen den **typischen Verlauf derselben Ladeart** gegenüber. Erst
/// dadurch lässt sich beurteilen, ob eine Ladung auffällig war oder normal.
class SessionSeite extends StatefulWidget {
  final Kennzahlen kennzahlen;
  final Session session;
  final String name;
  final Color farbe;

  /// Mittlere Kurve der Ladeart, falls vorhanden.
  final Kurve? typisch;

  /// Ueberschrift der Seite. Abweichend nur fuer die laufende Ladung.
  final String titel;

  /// Zusatz ueber dem Kopf, etwa der Vorlaeufigkeitshinweis der laufenden
  /// Ladung. Ohne Angabe erscheint nichts.
  final String? hinweis;

  const SessionSeite({
    super.key,
    required this.kennzahlen,
    required this.session,
    required this.name,
    required this.farbe,
    required this.typisch,
    this.titel = 'Einzelne Ladung',
    this.hinweis,
  });

  @override
  State<SessionSeite> createState() => _SessionSeiteState();
}

/// Haelt die [Zeitachse], damit Ausschnitt und Zeiger erhalten bleiben, wenn
/// die laufende Ladung alle 30 s mit einem neuen Punkt neu gebaut wird.
/// Gezoomt am rechten Ende gleitet der Ausschnitt dabei mit.
class _SessionSeiteState extends State<SessionSeite> {
  final Zeitachse _zeit = Zeitachse();

  Kennzahlen get kennzahlen => widget.kennzahlen;
  Session get session => widget.session;
  Kurve? get typisch => widget.typisch;

  @override
  void dispose() {
    _zeit.dispose();
    super.dispose();
  }

  /// Temperatur, Leistung und Ladestand in einem Diagramm.
  ///
  /// Drei Groessen mit drei Einheiten passen nur uebereinander, wenn jede auf
  /// ihren eigenen Wertebereich normiert wird — sonst waere die eine Kurve ein
  /// Strich oben und die andere einer unten. Sichtbar wird dadurch der
  /// **zeitliche Zusammenhang**: wann die Leistung einbricht, waehrend die
  /// Temperatur steigt. Die echten Zahlen liefert die Ableseleiste.
  List<Serie> _verbundserien(BuildContext context) {
    final farben = Theme.of(context).colorScheme;
    final punkte = session.punkte;
    if (punkte.isEmpty) return const [];

    Serie? bauen({
      required String name,
      required Color farbe,
      required String einheit,
      required int dez,
      required double? Function(Messpunkt) wert,
    }) {
      final rohe = <double>[];
      final zeiten = <double>[];
      for (var i = 0; i < punkte.length; i++) {
        final w = wert(punkte[i]);
        // Eine lueckenhafte Kurve waere irrefuehrend.
        if (w == null) return null;
        rohe.add(w);
        zeiten.add(session.tMin[i]);
      }
      if (rohe.isEmpty) return null;

      var min = rohe.first;
      var max = rohe.first;
      for (final w in rohe) {
        if (w < min) min = w;
        if (w > max) max = w;
      }
      final spanne = max - min;
      // Eine konstante Groesse bekommt die Mittellinie statt einer Division
      // durch null.
      double hin(double w) => spanne <= 0 ? 0.5 : (w - min) / spanne;
      double zurueck(double y) => spanne <= 0 ? min : y * spanne + min;

      return Serie(
        typ: 0,
        name: name,
        farbe: farbe,
        einheit: einheit,
        dez: dez,
        zurueck: zurueck,
        punkte: [
          for (var i = 0; i < rohe.length; i++) FlSpot(zeiten[i], hin(rohe[i])),
        ],
      );
    }

    return [
      ?bauen(
        name: 'Temperatur',
        farbe: Theme.of(context).colorScheme.error,
        einheit: ' °C',
        dez: 1,
        wert: (p) => p.temp,
      ),
      ?bauen(
        name: 'Leistung',
        farbe: farben.primary,
        einheit: ' W',
        dez: 1,
        // Ohne Spannung waere es eine Schaetzung mit fester Zellspannung —
        // in einem Diagramm neben gemessenen Groessen waere das irrefuehrend.
        wert: (p) => p.spannung == null ? null : p.strom * p.spannung!,
      ),
      ?bauen(
        name: 'Ladestand',
        farbe: const Color(0xFF1B8F5A),
        einheit: ' %',
        dez: 0,
        wert: (p) => p.soc,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final vergleichsfarbe = f.gedaempft;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.titel),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 8),
            child: ErklaerungKnopf(erklaerung: Erklaerung.einzelsession),
          ),
        ],
        bottom: session.tMin.isEmpty
            ? null
            : ZoomLeiste(
                zeit: _zeit,
                voll: Bereich(session.tMin.first, session.tMin.last),
                ganz: 'Ganze Ladung',
                wahl: const [
                  (name: '30 min', laenge: 30),
                  (name: '10 min', laenge: 10),
                ],
                format: (m) => '${zahl(m, dez: 1)} min',
                zeitraum: (b) =>
                    '${zahl(b.von, dez: 0)} – ${zahl(b.bis, dez: 0)} min',
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          if (widget.hinweis != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                widget.hinweis!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: f.gedaempft,
                  height: 1.45,
                ),
              ),
            ),
          ],
          _Kopf(kennzahlen: kennzahlen, name: widget.name, farbe: widget.farbe),
          const SizedBox(height: 12),
          _Kennzahlen(kennzahlen: kennzahlen),
          if (kennzahlen.stromWidersprichtLadestand) ...[
            const SizedBox(height: 12),
            _Stromwarnung(),
          ],
          const SizedBox(height: 12),

          _Karte(
            titel: 'Alles auf einer Zeitachse',
            hinweis:
                'Temperatur, Leistung und Ladestand übereinander. Jede Kurve '
                'ist auf ihren eigenen Wertebereich normiert — die echten '
                'Werte stehen beim Antippen oben.',
            kind: LinienDiagramm(
              zeit: _zeit,
              serien: _verbundserien(context),
              xAchse: 'Zeit seit Ladebeginn [min]',
              yAchse: 'auf eigenen Bereich normiert',
              xEinheit: ' min',
              yAchseZeigen: false,
              zuWenigDatenText:
                  'Für diese Ladung fehlen die Werte, die sich vergleichen '
                  'ließen.',
            ),
          ),

          _Karte(
            titel: 'Temperatur',
            hinweis: typisch == null
                ? 'Gemessene Akkutemperatur über die Ladedauer.'
                : 'Gemessene Akkutemperatur, dazu grau der typische Verlauf '
                      'dieses Ladegeräts — auf die Starttemperatur dieser Ladung '
                      'gelegt, damit beide vergleichbar sind.',
            kind: LinienDiagramm(
              zeit: _zeit,
              serien: [
                Serie(
                  typ: kennzahlen.typ,
                  name: 'Diese Ladung',
                  farbe: widget.farbe,
                  punkte: _punkte((p) => p.temp),
                ),
                if (typisch != null)
                  Serie(
                    typ: -1,
                    name: 'typisch',
                    farbe: vergleichsfarbe,
                    punkte: [
                      for (final p in typisch!.punkte)
                        if (p.minute <= kennzahlen.dauerMin)
                          FlSpot(
                            p.minute.toDouble(),
                            kennzahlen.tempStart + p.deltaTMed,
                          ),
                    ],
                  ),
              ],
              xAchse: 'Zeit seit Ladebeginn [min]',
              yAchse: '°C',
              // Absolute Temperatur, kein Unterschied: Alles spielt sich
              // zwischen 22 und 45 Grad ab, die Null gehoert nicht ins Bild.
              nullLinieZeigen: false,
              xEinheit: ' min',
              yEinheit: ' °C',
            ),
          ),

          _Karte(
            titel: 'Ladestrom',
            hinweis:
                'Negative Werte heißen, dass das Gerät mehr zieht, als '
                'der Lader liefert.',
            kind: LinienDiagramm(
              zeit: _zeit,
              serien: [
                Serie(
                  typ: kennzahlen.typ,
                  name: 'Diese Ladung',
                  farbe: widget.farbe,
                  punkte: _punkte((p) => p.strom),
                ),
                if (typisch != null)
                  Serie(
                    typ: -1,
                    name: 'typisch',
                    farbe: vergleichsfarbe,
                    punkte: [
                      for (final p in typisch!.punkte)
                        if (p.minute <= kennzahlen.dauerMin)
                          FlSpot(p.minute.toDouble(), p.stromMed),
                    ],
                  ),
              ],
              xAchse: 'Zeit seit Ladebeginn [min]',
              yAchse: 'A',
              xEinheit: ' min',
              yEinheit: ' A',
              dezY: 2,
            ),
          ),

          _Karte(
            titel: 'Ladestand',
            hinweis: 'Ladefortschritt über die Dauer dieser Ladung.',
            kind: LinienDiagramm(
              zeit: _zeit,
              serien: [
                Serie(
                  typ: kennzahlen.typ,
                  name: 'Diese Ladung',
                  farbe: widget.farbe,
                  punkte: _punkte((p) => p.soc),
                ),
              ],
              xAchse: 'Zeit seit Ladebeginn [min]',
              yAchse: '%',
              xEinheit: ' min',
              yEinheit: ' %',
              dezY: 0,
            ),
          ),

          if (session.punkte.any((p) => p.spannung != null))
            _Karte(
              titel: 'Akkuspannung',
              hinweis:
                  'Steigt beim Laden von rund 3,6 V auf über 4,3 V. Nur '
                  'mit ihr ist die Ladeleistung gemessen statt geschätzt.',
              kind: LinienDiagramm(
                zeit: _zeit,
                serien: [
                  Serie(
                    typ: kennzahlen.typ,
                    name: 'Diese Ladung',
                    farbe: widget.farbe,
                    punkte: [
                      for (var i = 0; i < session.laenge; i++)
                        if (session.punkte[i].spannung != null)
                          FlSpot(session.tMin[i], session.punkte[i].spannung!),
                    ],
                  ),
                ],
                xAchse: 'Zeit seit Ladebeginn [min]',
                yAchse: 'V',
                xEinheit: ' min',
                yEinheit: ' V',
                dezY: 3,
                // Eine Akkuspannung faengt nicht bei null an. Mit Nulllinie
                // liefe die Achse von 0 bis 4 und die Kurve waere ein Strich
                // am oberen Rand.
                nullLinieZeigen: false,
              ),
            ),
        ],
      ),
    );
  }

  List<FlSpot> _punkte(double Function(Messpunkt) wert) => [
    for (var i = 0; i < session.laenge; i++)
      FlSpot(session.tMin[i], wert(session.punkte[i])),
  ];
}

/// Warnt, wenn Ladestand und Strom sich widersprechen.
///
/// Ohne diesen Hinweis wirken die Zahlen wie eine echte Messung — dabei sind
/// sie in dieser Ladung unbrauchbar.
class _Stromwarnung extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final farben = Theme.of(context).colorScheme;
    return Card(
      color: farben.errorContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_outlined, size: 20, color: farben.error),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stromwerte unbrauchbar',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: f.tinte,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Der Ladestand ist gestiegen, der Strom zeigt im Mittel '
                    'trotzdem nach unten — beides zusammen ist unmöglich. '
                    'Betroffen sind Aufzeichnungen vor August 2026 auf '
                    'Geräten, die den Strom in Mikroampere melden. Temperatur '
                    'und Ladestand dieser Ladung stimmen.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: f.tinteZweit,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Kopf extends StatelessWidget {
  final Kennzahlen kennzahlen;
  final String name;
  final Color farbe;

  const _Kopf({
    required this.kennzahlen,
    required this.name,
    required this.farbe,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: f.tinte,
                    ),
                  ),
                  Text(
                    '${datumZeit(kennzahlen.start)} · '
                    '${zahl(kennzahlen.dauerMin, dez: 0)} min · '
                    '${kennzahlen.nSamples} Messpunkte',
                    style: TextStyle(fontSize: 12.5, color: f.gedaempft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Die Kennzahlen dieser Session als Kacheln.
class _Kennzahlen extends StatelessWidget {
  final Kennzahlen kennzahlen;

  const _Kennzahlen({required this.kennzahlen});

  @override
  Widget build(BuildContext context) {
    final k = kennzahlen;
    final werte = <(String, String)>[
      ('${zahl(k.deltaTMax)} °C', 'ΔT max'),
      // Start, Spitze und Ende in einer Kachel: Der Unterschied zwischen
      // Spitze und Ende zeigt, wie viel Wärme noch im Gerät steckt, wenn man
      // es abnimmt.
      (
        '${zahl(k.tempStart)} → ${zahl(k.tempMax)} → ${zahl(k.tempEnde)} °C',
        'Temperatur Start/Spitze/Ende',
      ),
      (
        '${zahl(k.socStart, dez: 0)} → ${zahl(k.socEnde, dez: 0)} %',
        'Ladestand',
      ),
      ('${zahl(k.laderatePctH)} %/h', 'Laderate'),
      ('${zahl(k.stromMittelA, dez: 2)} A', 'Strom im Mittel'),
      (
        '${zahl(k.leistungMittelW)} W',
        k.leistungGemessen ? 'Leistung (gemessen)' : 'Leistung (geschätzt)',
      ),
      ('${zahl(k.leistungSpitzeW)} W', 'Spitzenleistung'),
      if (k.laderateUnter80PctH != null)
        (
          '${zahl(k.laderateUnter80PctH)} %/h',
          'Tempo bis 80 % · ${zahl(k.dauerUnter80Min, dez: 0)} min',
        ),
      if (k.laderateAb80PctH != null)
        (
          '${zahl(k.laderateAb80PctH)} %/h',
          'Tempo ab 80 % · ${zahl(k.dauerAb80Min, dez: 0)} min',
        ),
      if (k.spannungMittelV != null)
        ('${zahl(k.spannungMittelV, dez: 3)} V', 'Spannung im Mittel'),
      if (k.aufheizrateCMin != null)
        ('${zahl(k.aufheizrateCMin, dez: 2)} °C/min', 'Aufheizrate'),
      if (k.gleichgewichtTemp != null)
        ('${zahl(k.gleichgewichtTemp)} °C', 'Plateau'),
      // zahl() statt der rohen Zahl: "$tempSchwelle" ergibt "40.0" mit
      // Punkt, waehrend die App sonst durchgehend Komma schreibt.
      (
        '${zahl(k.zeitUeber40Min, dez: 0)} min',
        'über ${zahl(tempSchwelle, dez: 0)} °C',
      ),
    ];

    return LayoutBuilder(
      builder: (context, zwaenge) {
        final spalten = zwaenge.maxWidth > 560 ? 4 : 2;
        final breite = (zwaenge.maxWidth - (spalten - 1) * 8) / spalten;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (wert, beschriftung) in werte)
              SizedBox(
                width: breite,
                child: _Kachel(wert: wert, beschriftung: beschriftung),
              ),
          ],
        );
      },
    );
  }
}

class _Kachel extends StatelessWidget {
  final String wert;
  final String beschriftung;

  const _Kachel({required this.wert, required this.beschriftung});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              wert,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            Text(
              beschriftung,
              style: TextStyle(fontSize: 11.5, color: f.gedaempft),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }
}

class _Karte extends StatelessWidget {
  final String titel;
  final String hinweis;
  final Widget kind;

  const _Karte({
    required this.titel,
    required this.hinweis,
    required this.kind,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titel,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: f.tinte,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                hinweis,
                style: TextStyle(fontSize: 11.5, color: f.gedaempft),
              ),
              const SizedBox(height: 8),
              kind,
            ],
          ),
        ),
      ),
    );
  }
}
