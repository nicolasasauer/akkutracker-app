import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../analyse/nutzung.dart';
import 'diagramme/linien_diagramm.dart';
import 'format.dart';
import 'gestaltung.dart';

enum _Groesse {
  umschlag('Umschlag', 'Vollladungen je Woche', '', 1),
  waerme('Wärme', 'Höchsttemperatur einer typischen Ladung', ' °C', 1),
  tief('Tiefstände', 'Entladungen, die unter 20 % endeten', ' %', 0);

  final String knopf;
  final String text;
  final String einheit;
  final int dez;

  const _Groesse(this.knopf, this.text, this.einheit, this.dez);

  double? wert(Nutzungsmonat m) => switch (this) {
    umschlag => m.vollladungenProWoche,
    waerme => m.tempMaxC,
    tief => m.tiefAnteil == null ? null : m.tiefAnteil! * 100,
  };
}

/// Wie sich die Nutzung von Monat zu Monat entwickelt.
class MonatsKarte extends StatefulWidget {
  final List<Nutzungsmonat> monate;

  const MonatsKarte({super.key, required this.monate});

  @override
  State<MonatsKarte> createState() => _MonatsKarteState();
}

class _MonatsKarteState extends State<MonatsKarte> {
  _Groesse _groesse = _Groesse.umschlag;

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final punkte = [
      for (final m in widget.monate)
        if (_groesse.wert(m) != null)
          FlSpot(
            (m.monat.year * 12 + m.monat.month - 1).toDouble(),
            _groesse.wert(m)!,
          ),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Entwicklung pro Monat',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Groesse>(
                showSelectedIcon: false,
                segments: [
                  for (final g in _Groesse.values)
                    ButtonSegment(value: g, label: Text(g.knopf)),
                ],
                selected: {_groesse},
                onSelectionChanged: (w) => setState(() => _groesse = w.first),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _groesse.text,
              style: TextStyle(fontSize: 12, color: f.gedaempft),
            ),
            const SizedBox(height: 6),
            if (punkte.length < 2)
              Text(
                'Noch zu wenig Daten.',
                style: TextStyle(fontSize: 12.5, color: f.gedaempft),
              )
            else
              LinienDiagramm(
                // Der Messcursor gehoert zur gewaehlten Groesse.
                key: ValueKey(_groesse),
                serien: [
                  Serie(
                    typ: 0,
                    name: _groesse.knopf,
                    farbe: Theme.of(context).colorScheme.primary,
                    punkte: punkte,
                  ),
                ],
                xAchse: 'Monat',
                yAchse: _groesse.einheit.trim(),
                yEinheit: _groesse.einheit,
                dezY: _groesse.dez,
                xText: monatsachse,
                xToleranz: 0.5,
                punkteZeigen: true,
                nullLinieZeigen: _groesse != _Groesse.waerme,
              ),
          ],
        ),
      ),
    );
  }
}
