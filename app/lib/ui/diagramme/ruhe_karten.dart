/// Darstellungen der Auswertungen, die auf den Leerlaufdaten aufbauen.
///
/// Bewusst keine Liniendiagramme: Abkuehlung und Waermebilanz vergleichen je
/// Ladegeraet eine einzelne Zahl. Nebeneinandergelegte Balken liest man dafuer
/// schneller als vier uebereinanderliegende Kurven.
///
/// Die Widgets liefern nur den Inhalt einer Karte, nicht die Karte selbst —
/// Titel, Erklaerung und Hinweis setzt `dashboard_seite.dart`, damit alle
/// Karten gleich aussehen.
library;

import 'package:flutter/material.dart';

import '../../analyse/ruhe.dart';
import '../format.dart';
import '../gestaltung.dart';

/// Zeitkonstante der Abkuehlung je Ladegeraet.
class AbkuehlInhalt extends StatelessWidget {
  final List<Abkuehlkennzahl> kennzahlen;

  /// Ueber alle Phasen hinweg — die Hauptaussage.
  final Abkuehlkennzahl? insgesamt;

  /// Liegen ueberhaupt Leerlaufdaten vor? Entscheidet, welcher Hinweis
  /// erscheint, wenn nichts zu zeigen ist.
  final bool hatRuhedaten;

  final bool Function(int typ) aktiv;
  final String Function(int typ) name;
  final Color Function(int typ) farbe;

  const AbkuehlInhalt({
    super.key,
    required this.kennzahlen,
    required this.insgesamt,
    required this.hatRuhedaten,
    required this.aktiv,
    required this.name,
    required this.farbe,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final sichtbar = [
      for (final k in kennzahlen)
        if (aktiv(k.typ)) k,
    ];

    final gesamt = insgesamt;
    if (gesamt == null) {
      return KeineDaten(
        text: hatRuhedaten
            ? 'Noch keine auswertbaren Abkühlphasen. Es braucht mindestens '
                  '$minAbkuehlungenGesamt Gelegenheiten, bei denen das Gerät '
                  'warm ist, der Bildschirm aus und eine halbe Stunde Ruhe '
                  'ist. Das dauert erfahrungsgemäß ein bis zwei Wochen.'
            : 'Dafür muss „Auch ohne Ladung aufzeichnen" eingeschaltet sein — '
                  'die Abkühlung passiert ja erst nach dem Abstecken.',
      );
    }

    final groesstes = sichtbar.isEmpty
        ? gesamt.tauMedianMin
        : sichtbar.map((e) => e.tauMedianMin).reduce((a, b) => a > b ? a : b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Kennwert(
          wert: '${zahl(gesamt.tauMedianMin)} min',
          unterzeile:
              'aus ${gesamt.n} Abkühlungen, im Mittel ab '
              '${zahl(gesamt.startTempMedianC)} °C',
          tinte: f.tinte,
          gedaempft: f.gedaempft,
        ),
        const SizedBox(height: 14),
        // Der ehrliche Hinweis, und er gehoert sichtbar hierher: Was hier
        // gemessen wird, ist die Zeitkonstante des Geraets. Das Ladepad ist
        // zu diesem Zeitpunkt abgesteckt, sein Luefter also ohne Wirkung.
        Text(
          'Das ist eine Eigenschaft deines Geräts, nicht des Ladegeräts — '
          'nach dem Abstecken liegt es ja nicht mehr auf dem Pad. Zum '
          'Vergleich der Ladegeräte taugen die Karten zur Temperatur '
          'während des Ladens.',
          style: TextStyle(fontSize: 12, color: f.gedaempft, height: 1.45),
        ),
        if (sichtbar.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Nach welchem Ladegerät',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: f.tinteZweit,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Unterschiede hier heißen eher, dass eine Ladeart das Gerät '
            'wärmer zurücklässt, als dass sie schneller kühlt.',
            style: TextStyle(fontSize: 11.5, color: f.gedaempft, height: 1.4),
          ),
          const SizedBox(height: 10),
          for (final k in sichtbar)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _Balken(
                name: name(k.typ),
                unterzeile:
                    '${k.n} Abkühlungen · ab '
                    '${zahl(k.startTempMedianC)} °C',
                anzeige: '${zahl(k.tauMedianMin)} min',
                anteil: groesstes <= 0 ? 0 : k.tauMedianMin / groesstes,
                farbe: farbe(k.typ),
                tinte: f.tinte,
                gedaempft: f.gedaempft,
              ),
            ),
        ],
      ],
    );
  }
}

/// Eine grosse Zahl mit Erlaeuterung darunter.
class _Kennwert extends StatelessWidget {
  final String wert;
  final String unterzeile;
  final Color tinte;
  final Color gedaempft;

  const _Kennwert({
    required this.wert,
    required this.unterzeile,
    required this.tinte,
    required this.gedaempft,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        wert,
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w300,
          color: tinte,
          height: 1.1,
        ),
      ),
      const SizedBox(height: 2),
      Text(unterzeile, style: TextStyle(fontSize: 12, color: gedaempft)),
    ],
  );
}

/// Waerme ueber den Tag, aufgeteilt nach Ursache.
class WaermeInhalt extends StatelessWidget {
  final List<Waermebilanz> bilanzen;
  final bool hatRuhedaten;

  const WaermeInhalt({
    super.key,
    required this.bilanzen,
    required this.hatRuhedaten,
  });

  static const _bezeichnung = {
    Waermequelle.laden: 'beim Laden',
    Waermequelle.gebrauch: 'bei Gebrauch',
    Waermequelle.umgebung: 'ohne beides',
  };

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final farben = Theme.of(context).colorScheme;
    final farbeJe = {
      Waermequelle.laden: farben.primary,
      Waermequelle.gebrauch: farben.error,
      Waermequelle.umgebung: f.gedaempft,
    };

    final zeigbar = [
      for (final b in bilanzen)
        if (b.gesamtMin > 0) b,
    ];
    if (zeigbar.isEmpty) {
      return KeineDaten(
        text: hatRuhedaten
            ? 'Der Akku lag im ausgewerteten Zeitraum nie über den Schwellen — '
                  'das ist die gute Nachricht.'
            : 'Dafür muss „Auch ohne Ladung aufzeichnen" eingeschaltet sein — '
                  'sonst deckt die Messung nur die Ladezeit ab.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final bilanz in zeigbar)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'über ${zahl(bilanz.schwelleC, dez: 0)} °C · '
                  '${zahl(bilanz.gesamtProTag, dez: 0)} min am Tag',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: f.tinte,
                  ),
                ),
                const SizedBox(height: 6),
                _Anteilsbalken(
                  anteile: [
                    for (final quelle in Waermequelle.values)
                      (bilanz.proTag(quelle), farbeJe[quelle]!),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 14,
                  runSpacing: 3,
                  children: [
                    for (final quelle in Waermequelle.values)
                      _Legende(
                        farbe: farbeJe[quelle]!,
                        text:
                            '${_bezeichnung[quelle]} '
                            '${zahl(bilanz.proTag(quelle), dez: 0)} min',
                        tinte: f.tinteZweit,
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Ladestrom mit und ohne eingeschalteten Bildschirm.
class BildschirmInhalt extends StatelessWidget {
  final List<Bildschirmvergleich> vergleiche;
  final bool Function(int typ) aktiv;
  final String Function(int typ) name;
  final Color Function(int typ) farbe;

  const BildschirmInhalt({
    super.key,
    required this.vergleiche,
    required this.aktiv,
    required this.name,
    required this.farbe,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final sichtbar = [
      for (final v in vergleiche)
        if (aktiv(v.typ)) v,
    ];

    if (sichtbar.isEmpty) {
      return const KeineDaten(
        text:
            'Dafür braucht es Ladungen, die mit dieser App aufgezeichnet '
            'wurden — der Bildschirmzustand steht erst seit August 2026 in '
            'den Dateien.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              const SizedBox(width: 16),
              Expanded(
                child: Text('', style: TextStyle(color: f.gedaempft)),
              ),
              Text(
                'aus → an',
                style: TextStyle(fontSize: 11.5, color: f.gedaempft),
              ),
            ],
          ),
        ),
        for (final v in sichtbar)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                _Punkt(farbe: farbe(v.typ)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name(v.typ),
                    style: TextStyle(fontSize: 13, color: f.tinte),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${zahl(v.stromAusA, dez: 2)} → ${zahl(v.stromAnA, dez: 2)} A',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: f.tinte,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 62,
                  child: Text(
                    // Das Vorzeichen bringt der Wert selbst mit. Ein fest
                    // vorangestelltes Minus ergab bei negativem Verlust
                    // "−-1,00 A" -- und inhaltlich war es dann ohnehin kein
                    // Verlust, sondern ein Gewinn.
                    '${v.verlustA > 0 ? '−' : '+'}'
                    '${zahl(v.verlustA.abs(), dez: 2)} A',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      color: v.verlustA > 0
                          ? Theme.of(context).colorScheme.error
                          : Flaechen.von(context).gedaempft,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Einheitlicher Hinweis, wenn eine Auswertung noch nichts zeigen kann.
///
/// Wichtig ist der **Grund**: "keine Daten" allein laesst den Nutzer den Fehler
/// bei sich suchen.
class KeineDaten extends StatelessWidget {
  final String text;

  const KeineDaten({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: Flaechen.von(context).gedaempft, height: 1.45),
      ),
    );
  }
}

// ------------------------------------------------------------- Bausteine

class _Balken extends StatelessWidget {
  final String name;
  final String unterzeile;
  final String anzeige;
  final double anteil;
  final Color farbe;
  final Color tinte;
  final Color gedaempft;

  const _Balken({
    required this.name,
    required this.unterzeile,
    required this.anzeige,
    required this.anteil,
    required this.farbe,
    required this.tinte,
    required this.gedaempft,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _Punkt(farbe: farbe),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                style: TextStyle(fontSize: 13, color: tinte),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              anzeige,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tinte,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: anteil.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: farbe.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation(farbe),
          ),
        ),
        const SizedBox(height: 3),
        Text(unterzeile, style: TextStyle(fontSize: 11, color: gedaempft)),
      ],
    );
  }
}

/// Ein Balken, den sich mehrere Anteile teilen.
class _Anteilsbalken extends StatelessWidget {
  final List<(double, Color)> anteile;

  const _Anteilsbalken({required this.anteile});

  @override
  Widget build(BuildContext context) {
    final summe = anteile.fold(0.0, (s, a) => s + a.$1);
    if (summe <= 0) {
      return Container(
        height: 10,
        decoration: BoxDecoration(
          color: Flaechen.von(context).achse,
          borderRadius: BorderRadius.circular(5),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      // Volle Breite ausdruecklich: In einer Column mit
      // CrossAxisAlignment.start bekommen Kinder nur lose Constraints, und
      // ohne diese Angabe schrumpfte der Balken auf null.
      child: SizedBox(
        width: double.infinity,
        height: 10,
        child: Row(
          // Ohne stretch bekaemen die farbigen Flaechen die Hoehe null: Eine
          // ColoredBox ohne Kind hat keine eigene Groesse, und die Row richtet
          // ihre Kinder sonst mittig aus, statt sie zu dehnen.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (wert, farbe) in anteile)
              if (wert > 0)
                Expanded(
                  // Ganzzahlige Gewichte in Promille: Flex kennt keine
                  // Bruchteile, tausend Stufen reichen fuer die Genauigkeit.
                  flex: (wert / summe * 1000).round().clamp(1, 1000),
                  child: ColoredBox(color: farbe),
                ),
          ],
        ),
      ),
    );
  }
}

class _Legende extends StatelessWidget {
  final Color farbe;
  final String text;
  final Color tinte;

  const _Legende({
    required this.farbe,
    required this.text,
    required this.tinte,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Punkt(farbe: farbe, groesse: 8),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 11.5, color: tinte)),
      ],
    );
  }
}

class _Punkt extends StatelessWidget {
  final Color farbe;
  final double groesse;

  const _Punkt({required this.farbe, this.groesse = 9});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: groesse,
      height: groesse,
      decoration: BoxDecoration(color: farbe, shape: BoxShape.circle),
    );
  }
}
