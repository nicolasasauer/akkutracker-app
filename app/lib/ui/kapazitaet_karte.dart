import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../analyse/kapazitaet.dart';
import 'diagramme/linien_diagramm.dart';
import 'format.dart';
import 'gestaltung.dart';

/// Geschaetzte Kapazitaet mit Streuung, SOH und Monatsverlauf.
class KapazitaetKarte extends StatefulWidget {
  final Kapazitaet kapazitaet;

  /// Vom Nutzer eingetragen; ohne sie gibt es keinen SOH.
  final int? nennMah;
  final VoidCallback aufNennkapazitaet;

  const KapazitaetKarte({
    super.key,
    required this.kapazitaet,
    required this.nennMah,
    required this.aufNennkapazitaet,
  });

  @override
  State<KapazitaetKarte> createState() => _KapazitaetKarteState();
}

class _KapazitaetKarteState extends State<KapazitaetKarte> {
  bool _offen = false;

  /// Auf Zehner gerundet: Mehr Stellen gibt die Streuung nicht her.
  static String _mah(double wert) => ganzzahl((wert / 10).round() * 10);

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final k = widget.kapazitaet;
    final mah = k.aktuellMah;
    final soh = k.sohProzent(widget.nennMah);
    final klein = TextStyle(fontSize: 12, color: f.gedaempft, height: 1.4);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Geschätzte Kapazität',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              mah == null ? '–' : 'ca. ${_mah(mah)} mAh',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w300,
                color: f.tinte,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 2),
            if (mah == null)
              Text(
                'Noch zu wenig Daten: ${k.messungen.length} von '
                '$kapazitaetMinLadungen Ladungen. Es zählen nur Ladungen am '
                'Stück über mindestens ${zahl(kapazitaetMinHub, dez: 0)} '
                'Prozentpunkte.',
                style: klein,
              )
            else
              Text(
                'Median der letzten ${k.verwendet} Ladungen · mittlere '
                'Hälfte ${_mah(k.q25!)}–${_mah(k.q75!)}\u00a0mAh',
                style: klein,
              ),
            if (soh != null) ...[
              const SizedBox(height: 10),
              Text(
                'Gesundheitszustand (SOH) ca. ${zahl(soh, dez: 0)} %',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: f.tinte,
                ),
              ),
              Text(
                soh > 105
                    ? 'von ${ganzzahl(widget.nennMah!)} mAh Nennkapazität — '
                          'mehr als neu ist nicht möglich, stimmt der '
                          'eingetragene Wert?'
                    : 'von ${ganzzahl(widget.nennMah!)} mAh Nennkapazität',
                style: klein,
              ),
            ] else if (mah != null && widget.nennMah == null)
              TextButton.icon(
                onPressed: widget.aufNennkapazitaet,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Nennkapazität eintragen für den SOH'),
              ),
            // Zwei Punkte sind noch kein Verlauf.
            if (k.monate.length >= 3) ...[
              const SizedBox(height: 10),
              _verlauf(k.monate),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _offen = !_offen),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                icon: Icon(
                  _offen ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                ),
                label: const Text('Wie genau ist das?'),
              ),
            ),
            if (_offen)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Gerechnet wird, wie viel Strom geflossen ist, während die '
                  'Anzeige um wie viele Prozent gestiegen ist.\n\n'
                  'Der absolute Wert ist unsicher: Strom und Ladestand misst '
                  'das Gerät selbst. Ein Messfehler oder eine Reserve hinter '
                  'der Prozentanzeige verschiebt ihn dauerhaft. Ein SOH von '
                  '80 % heißt deshalb nicht zwingend, dass 20 % verloren '
                  'sind.\n\n'
                  'Aussagekräftiger ist der Verlauf, weil sich ein '
                  'gleichbleibender Fehler dort weitgehend heraushebt. Er '
                  'kann aber springen, wenn das Gerät seine Anzeige neu '
                  'kalibriert, und schnelles Laden ergibt etwas höhere Werte '
                  'als langsames — ein neues Ladegerät kann ihn also '
                  'verschieben.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: f.tinteZweit,
                    height: 1.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _verlauf(List<Kapazitaetsmonat> monate) {
    // Durchgezaehlte Monate statt Millisekunden: So faellt das Raster von
    // selbst auf Monatsanfaenge.
    double x(Kapazitaetsmonat m) =>
        (m.monat.year * 12 + m.monat.month - 1).toDouble();
    return LinienDiagramm(
      serien: [
        Serie(
          typ: 0,
          name: 'Monatsmedian',
          farbe: Theme.of(context).colorScheme.primary,
          punkte: [for (final m in monate) FlSpot(x(m), m.median)],
          bandUnten: [for (final m in monate) FlSpot(x(m), m.q25)],
          bandOben: [for (final m in monate) FlSpot(x(m), m.q75)],
        ),
      ],
      xAchse: 'Monat · Band: mittlere Hälfte der Ladungen',
      yAchse: 'Kapazität [mAh]',
      yEinheit: ' mAh',
      dezY: 0,
      xText: (wert) {
        final n = wert.round();
        if ((wert - n).abs() > 1e-6) return '';
        return monatJahrKurz(DateTime(n ~/ 12, n % 12 + 1));
      },
      xToleranz: 0.5,
      punkteZeigen: true,
      bandZeigen: true,
      // Eine Alterung um wenige Prozent waere auf einer Achse ab null
      // unsichtbar.
      nullLinieZeigen: false,
    );
  }
}
