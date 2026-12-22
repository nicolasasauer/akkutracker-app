import 'package:flutter/material.dart';

import '../analyse/auswerten.dart';
import '../model/kennzahlen.dart';
import '../model/ladeart.dart';
import 'erklaerung.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'session_seite.dart';

/// Zahlenansicht zu den Diagrammen: Mediane je Ladeart und alle Sessions
/// einzeln.
///
/// Ergaenzt die Diagramme um die exakten Werte — und macht die Auswertung
/// zugaenglich, wenn Farben allein nicht unterscheidbar sind.
class TabellenSeite extends StatelessWidget {
  final Ergebnis ergebnis;
  final Set<int> aktiveTypen;
  final Map<int, String> eigeneNamen;

  const TabellenSeite({
    super.key,
    required this.ergebnis,
    required this.aktiveTypen,
    required this.eigeneNamen,
  });

  String _name(int typ) => ladeartFuer(typ, eigeneNamen: eigeneNamen).name;

  /// Oeffnet den Verlauf einer einzelnen Session.
  void _detailsOeffnen(
    BuildContext context,
    Kennzahlen kennzahl,
    Brightness helligkeit,
  ) {
    final session = ergebnis.sessionZu(kennzahl);
    if (session == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SessionSeite(
          kennzahlen: kennzahl,
          session: session,
          name: _name(kennzahl.typ),
          farbe: ladeartFarbe(kennzahl.typ, helligkeit),
          typisch: ergebnis.kurveVon(kennzahl.typ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final helligkeit = Theme.of(context).brightness;

    final sessions = [
      for (final k in ergebnis.auswertung.kennzahlen)
        if (aktiveTypen.contains(k.typ)) k,
    ]..sort((a, b) => b.start.compareTo(a.start));

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Typische Werte je Ladegerät',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: f.tinte,
                            ),
                          ),
                        ),
                        const ErklaerungKnopf(erklaerung: Erklaerung.tabelle),
                      ],
                    ),
                    Text(
                      'Die Erwärmung (ΔT) sagt mehr aus als die absolute '
                      'Temperatur — womit der Akku startet, hängt an der '
                      'Jahreszeit.',
                      style: TextStyle(fontSize: 11.5, color: f.gedaempft),
                    ),
                    const SizedBox(height: 4),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: _Aggregattabelle(
                        ergebnis: ergebnis,
                        aktiveTypen: aktiveTypen,
                        name: _name,
                        helligkeit: helligkeit,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
            child: Text(
              'Alle Ladungen (${ganzzahl(sessions.length)}), neueste zuerst',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: sessions.length,
          itemBuilder: (context, index) => _SessionZeile(
            kennzahlen: sessions[index],
            name: _name(sessions[index].typ),
            farbe: ladeartFarbe(sessions[index].typ, helligkeit),
            aufTippen: () =>
                _detailsOeffnen(context, sessions[index], helligkeit),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _Aggregattabelle extends StatelessWidget {
  final Ergebnis ergebnis;
  final Set<int> aktiveTypen;
  final String Function(int) name;
  final Brightness helligkeit;

  const _Aggregattabelle({
    required this.ergebnis,
    required this.aktiveTypen,
    required this.name,
    required this.helligkeit,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final kopfStil = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: f.gedaempft,
    );
    final zellStil = TextStyle(fontSize: 12, color: f.tinte);

    return DataTable(
      headingRowHeight: 34,
      dataRowMinHeight: 34,
      dataRowMaxHeight: 42,
      horizontalMargin: 0,
      columnSpacing: 18,
      columns: [
        DataColumn(label: Text('Ladegerät', style: kopfStil)),
        DataColumn(label: Text('n', style: kopfStil), numeric: true),
        DataColumn(label: Text('Dauer\n[min]', style: kopfStil), numeric: true),
        DataColumn(label: Text('Strom\n[A]', style: kopfStil), numeric: true),
        DataColumn(label: Text('Rate\n[%/h]', style: kopfStil), numeric: true),
        DataColumn(
          label: Text('T Start\n[°C]', style: kopfStil),
          numeric: true,
        ),
        DataColumn(label: Text('ΔT max\n[°C]', style: kopfStil), numeric: true),
        DataColumn(
          label: Text('Aufheiz.\n[°C/min]', style: kopfStil),
          numeric: true,
        ),
        DataColumn(
          label: Text('> 40 °C\n[min]', style: kopfStil),
          numeric: true,
        ),
      ],
      rows: [
        for (final a in ergebnis.aggregate)
          if (aktiveTypen.contains(a.typ))
            DataRow(
              cells: [
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: ladeartFarbe(a.typ, helligkeit),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(name(a.typ), style: zellStil),
                    ],
                  ),
                ),
                DataCell(Text(ganzzahl(a.sessions), style: zellStil)),
                DataCell(Text(zahl(a.dauerMin, dez: 0), style: zellStil)),
                DataCell(Text(zahl(a.stromA, dez: 2), style: zellStil)),
                DataCell(Text(zahl(a.laderatePctH), style: zellStil)),
                DataCell(Text(zahl(a.tempStart), style: zellStil)),
                DataCell(Text(zahl(a.deltaTMax), style: zellStil)),
                DataCell(Text(zahl(a.aufheizrate, dez: 2), style: zellStil)),
                DataCell(Text(zahl(a.zeitUeber40Min), style: zellStil)),
              ],
            ),
      ],
    );
  }
}

class _SessionZeile extends StatelessWidget {
  final Kennzahlen kennzahlen;
  final String name;
  final Color farbe;
  final VoidCallback aufTippen;

  const _SessionZeile({
    required this.kennzahlen,
    required this.name,
    required this.farbe,
    required this.aufTippen,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final k = kennzahlen;
    return InkWell(
      onTap: aufTippen,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: f.raster)),
        ),
        child: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    datumZeit(k.start),
                    style: TextStyle(fontSize: 13, color: f.tinte),
                  ),
                  Text(
                    '$name · ${zahl(k.dauerMin, dez: 0)} min · '
                    '${zahl(k.socStart, dez: 0)} → ${zahl(k.socEnde, dez: 0)} %',
                    style: TextStyle(fontSize: 11.5, color: f.gedaempft),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${zahl(k.deltaTMax)} °C',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: f.tinte,
                  ),
                ),
                Text(
                  '${zahl(k.laderatePctH)} %/h',
                  style: TextStyle(fontSize: 11.5, color: f.gedaempft),
                ),
              ],
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 18, color: f.gedaempft),
          ],
        ),
      ),
    );
  }
}
