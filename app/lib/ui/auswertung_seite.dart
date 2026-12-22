import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../analyse/aggregation.dart';
import '../analyse/auswerten.dart';
import '../analyse/konstanten.dart';
import '../analyse/statistik.dart';
import '../model/kennzahlen.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'diagramme/boxplot.dart';
import 'diagramme/linien_diagramm.dart';
import 'diagramme/ruhe_karten.dart';
import 'diagramme/streu_3d.dart';
import 'diagramme/streu_diagramm.dart';
import 'erklaerung.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'nennkapazitaet_dialog.dart';
import 'nutzung_seite.dart';
import 'orte_seite.dart';
import 'tabellen_seite.dart';

/// Die vier Themen der Auswertung.
enum Bereich {
  laden('Laden'),
  waerme('Wärme'),
  akku('Akku'),
  orte('Orte');

  final String name;
  const Bereich(this.name);
}

/// Welche Kennzahl die Boxplots gerade zeigen.
enum BoxKennzahl {
  deltaT('ΔT max', '°C', 1),
  aufheizrate('Aufheizrate', ' °C/min', 2),
  laderate('Laderate', ' %/h', 1),
  ueber40('Zeit > 40 °C', ' min', 0);

  final String titel;
  final String einheit;
  final int dez;
  const BoxKennzahl(this.titel, this.einheit, this.dez);
}

/// Auswertung: erst das Fazit, dann die Details, in vier Themen.
///
/// Frueher stand alles in einer langen Liste von dreizehn Diagrammen. Jetzt
/// beginnt jedes Thema mit dem, was man wissen will (welches Ladegeraet
/// kuehler, welches schneller), und die Diagramme folgen darunter.
class AuswertungSeite extends StatefulWidget {
  final Widget? aktionen;
  const AuswertungSeite({super.key, this.aktionen});

  @override
  State<AuswertungSeite> createState() => _AuswertungSeiteState();
}

class _AuswertungSeiteState extends State<AuswertungSeite> {
  Bereich _bereich = Bereich.laden;
  bool _bandZeigen = false;
  BoxKennzahl _boxKennzahl = BoxKennzahl.deltaT;

  late AppDaten _daten;
  Ergebnis get _ergebnis => _daten.ergebnis!;

  Brightness get _helligkeit => Theme.of(context).brightness;
  String _name(int typ) => _daten.name(typ);
  Color _farbe(int typ) => ladeartFarbe(typ, _helligkeit);
  bool _aktiv(int typ) => _daten.aktiveTypen.contains(typ);

  List<Kennzahlen> get _gefiltert => [
    for (final k in _ergebnis.auswertung.kennzahlen)
      if (_aktiv(k.typ)) k,
  ];

  @override
  Widget build(BuildContext context) {
    _daten = AppScope.von(context).daten;
    return ListenableBuilder(
      listenable: _daten,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Auswertung'),
          actions: [
            PopupMenuButton<Zeitraum>(
              tooltip: 'Zeitraum',
              initialValue: _daten.zeitraum,
              onSelected: _daten.zeitraumSetzen,
              itemBuilder: (_) => [
                for (final z in Zeitraum.values)
                  PopupMenuItem(value: z, child: Text(z.name)),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Chip(
                  label: Text(_daten.zeitraum.name),
                  avatar: const Icon(Icons.date_range, size: 18),
                ),
              ),
            ),
            ?widget.aktionen,
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(50),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<Bereich>(
                  showSelectedIcon: false,
                  segments: [
                    for (final b in Bereich.values)
                      ButtonSegment(value: b, label: Text(b.name)),
                  ],
                  selected: {_bereich},
                  onSelectionChanged: (a) => setState(() => _bereich = a.first),
                ),
              ),
            ),
          ),
        ),
        body: _inhalt(),
      ),
    );
  }

  Widget _inhalt() {
    final ergebnis = _daten.ergebnis;
    if (ergebnis == null) {
      return _daten.laedt
          ? const Center(child: CircularProgressIndicator())
          : const LeerHinweis(
              symbol: Icons.insights_outlined,
              titel: 'Noch keine Daten',
              text:
                  'Sobald die erste Ladung aufgezeichnet ist, steht hier die '
                  'Auswertung.',
            );
    }
    final liste = switch (_bereich) {
      Bereich.laden => _laden(),
      Bereich.waerme => _waerme(),
      Bereich.akku => null,
      Bereich.orte => null,
    };
    final Widget body = switch (_bereich) {
      Bereich.akku =>
        ergebnis.nutzung == null
            ? const LeerHinweis(
                symbol: Icons.battery_unknown_outlined,
                titel: 'Noch zu wenig Leerlaufdaten',
                text:
                    'Für den Umgang mit dem Akku braucht es ein paar Tage '
                    'Aufzeichnung auch außerhalb der Ladungen.',
              )
            : NutzungSeite(
                profil: ergebnis.nutzung!,
                ruheAn: ergebnis.hatRuhedaten,
                kapazitaet: ergebnis.kapazitaet,
                verbrauch: ergebnis.verbrauch,
                nennMah: _daten.nennkapazitaetMah,
                aufNennkapazitaet: () =>
                    nennkapazitaetErfragen(context, _daten),
                name: _name,
                eingebettet: true,
              ),
      Bereich.orte => OrteSeite(
        orte: ergebnis.orte,
        eigeneNamen: _daten.namen,
        eingebettet: true,
      ),
      _ => RefreshIndicator(
        onRefresh: () => _daten.aktualisieren(erzwingen: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [_filterleiste(), const SizedBox(height: 12), ...liste!],
        ),
      ),
    };
    return Stack(
      children: [
        Positioned.fill(child: body),
        if (_daten.laedt)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }

  Widget _filterleiste() {
    final kennzahlen = _ergebnis.auswertung.kennzahlen;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final typ in _ergebnis.typen)
          FilterChip(
            selected: _aktiv(typ),
            onSelected: (an) {
              final neu = Set<int>.from(_daten.aktiveTypen);
              // Mindestens eines bleibt aktiv, sonst zeigen alle Diagramme
              // nur leere Flaechen.
              if (!an && neu.length == 1) return;
              an ? neu.add(typ) : neu.remove(typ);
              _daten.typenSetzen(neu);
            },
            avatar: Farbpunkt(_farbe(typ)),
            label: Text(
              '${_name(typ)} · ${kennzahlen.where((k) => k.typ == typ).length}',
            ),
          ),
      ],
    );
  }

  // -- Laden ----------------------------------------------------------------

  List<Widget> _laden() {
    final deltaT = _kurvenSerien(
      (p) => p.deltaTMed,
      (v) => v.deltaT,
      mitBand: true,
    );
    return [
      _fazit(),
      const SizedBox(height: 12),
      _erwaermungJeGeraet(),
      Abschnitt(
        titel: 'Temperaturanstieg beim Laden',
        erklaerung: Erklaerung.temperatur,
        hinweis:
            'Der typische Verlauf je Ladegerät, ausgerichtet auf den '
            'Ladebeginn. Die Kurve endet, sobald weniger als '
            '$minSessionsProBin Ladungen beitragen.${_einzelHinweis(deltaT)}',
        kopfzeile: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Band', style: TextStyle(fontSize: 12)),
            Switch(
              value: _bandZeigen,
              onChanged: (an) => setState(() => _bandZeigen = an),
            ),
          ],
        ),
        kind: LinienDiagramm(
          serien: deltaT,
          xAchse: 'Zeit seit Ladebeginn [min]',
          yAchse: 'ΔT [°C]',
          xEinheit: ' min',
          yEinheit: ' °C',
          bandZeigen: _bandZeigen,
        ),
      ),
      _dreiD(),
      Abschnitt(
        titel: 'Ladestrom',
        erklaerung: Erklaerung.strom,
        hinweis: 'Der typische Akkustrom über der Zeit seit Ladebeginn.',
        kind: LinienDiagramm(
          serien: _kurvenSerien((p) => p.stromMed, (v) => v.strom),
          xAchse: 'Zeit seit Ladebeginn [min]',
          yAchse: 'Strom [A]',
          xEinheit: ' min',
          yEinheit: ' A',
          dezY: 2,
        ),
      ),
      Abschnitt(
        titel: 'Ladefortschritt',
        erklaerung: Erklaerung.ladefortschritt,
        hinweis: 'Die typischen Prozentpunkte, die seit Ladebeginn dazukamen.',
        kind: LinienDiagramm(
          serien: _kurvenSerien((p) => p.deltaSocMed, (v) => v.deltaSoc),
          xAchse: 'Zeit seit Ladebeginn [min]',
          yAchse: 'ΔSoC [%-Punkte]',
          xEinheit: ' min',
          yEinheit: ' %P',
          dezY: 0,
        ),
      ),
      Abschnitt(
        titel: 'Ladekurve',
        erklaerung: Erklaerung.ladekurve,
        hinweis:
            'Typischer Ladestrom je 2 % Ladestand — zeigt, ab wann das Handy '
            'langsamer lädt.',
        kind: LinienDiagramm(
          serien: _binSerien(_ergebnis.ladekurve),
          xAchse: 'Ladestand [%]',
          yAchse: 'Strom [A]',
          xEinheit: ' %',
          yEinheit: ' A',
          dezY: 2,
          xToleranz: 3,
          zuWenigDatenText:
              'Noch zu wenig gemessen. Für jeden 2-%-Schritt braucht es '
              'mindestens $minSamplesProBin Messpunkte.',
        ),
      ),
      Abschnitt(
        titel: 'Ladeleistung',
        erklaerung: Erklaerung.leistung,
        hinweis:
            'Was tatsächlich im Akku ankommt — Spannung mal Strom. Nur aus '
            'Ladungen mit gemessener Spannung.',
        kind: LinienDiagramm(
          serien: _binSerien(_ergebnis.leistung),
          xAchse: 'Ladestand [%]',
          yAchse: 'Leistung [W]',
          xEinheit: ' %',
          yEinheit: ' W',
          dezY: 1,
          xToleranz: 3,
          zuWenigDatenText:
              'Dafür braucht es Ladungen mit gemessener Spannung. '
              'Aufzeichnungen vor August 2026 haben sie noch nicht.',
        ),
      ),
      Abschnitt(
        titel: 'Bildschirm beim Laden',
        erklaerung: Erklaerung.bildschirm,
        hinweis:
            'Gemessen wird der Strom in den Akku. Was das Gerät selbst '
            'verbraucht, geht davon ab.',
        kind: BildschirmInhalt(
          vergleiche: _ergebnis.bildschirm,
          aktiv: _aktiv,
          name: _name,
          farbe: _farbe,
        ),
      ),
      Abschnitt(
        titel: 'Kennzahlen im Vergleich',
        erklaerung: Erklaerung.vergleich,
        hinweis:
            'Kasten: mittlere 50 % der Ladungen, Strich darin: Median, '
            'Striche außen: übliche Extremwerte.',
        kind: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final k in BoxKennzahl.values)
                  ChoiceChip(
                    label: Text(k.titel),
                    selected: k == _boxKennzahl,
                    onSelected: (_) => setState(() => _boxKennzahl = k),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Boxplot(
              boxen: _boxen(),
              einheit: _boxKennzahl.einheit,
              dez: _boxKennzahl.dez,
            ),
          ],
        ),
      ),
      Abschnitt(
        titel: 'Alle Ladungen im Zeitverlauf',
        erklaerung: Erklaerung.zeitverlauf,
        hinweis:
            'Ein Punkt je Ladung. Antippen zeigt die Eckdaten, „Verlauf" '
            'öffnet die einzelne Ladung.',
        kind: StreuDiagramm(
          punkte: [for (final k in _gefiltert) StreuPunkt(k, _farbe(k.typ))],
          aufDetails: (k) => ladungOeffnen(context, _daten, kennzahl: k),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: const Text('Kennzahlen als Tabelle'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Kennzahlen')),
                body: TabellenSeite(
                  ergebnis: _ergebnis,
                  aktiveTypen: _daten.aktiveTypen,
                  eigeneNamen: _daten.namen,
                ),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  /// Die beiden Fragen, die man an die Auswertung eigentlich hat.
  Widget _fazit() {
    final k = _gefiltert;
    final jeTyp = <int, List<Kennzahlen>>{};
    for (final x in k) {
      jeTyp.putIfAbsent(x.typ, () => []).add(x);
    }
    // Erst ab drei Ladungen vergleichen — eine einzelne sagt nichts.
    final vergleichbar = {
      for (final e in jeTyp.entries)
        if (e.value.length >= 3) e.key: e.value,
    };
    (int, double)? kuehl;
    (int, double)? schnell;
    for (final MapEntry(key: typ, value: liste) in vergleichbar.entries) {
      final dt = median(liste.map((x) => x.deltaTMax));
      final rate = median(liste.map((x) => x.laderatePctH));
      if (kuehl == null || dt < kuehl.$2) kuehl = (typ, dt);
      if (schnell == null || rate > schnell.$2) schnell = (typ, rate);
    }
    final stunden = k.fold<double>(0, (s, x) => s + x.dauerMin) / 60;
    final ueber40 = k.isEmpty
        ? 0.0
        : 100 * k.where((x) => x.zeitUeber40Min > 0).length / k.length;
    final s = Theme.of(context).colorScheme;

    return KachelRaster(
      kacheln: [
        StatKarte(
          symbol: Icons.ac_unit,
          farbe: kuehl == null ? s.primary : _farbe(kuehl.$1),
          bezeichnung: 'Am kühlsten',
          wert: kuehl == null ? '–' : _name(kuehl.$1),
          zusatz: kuehl == null
              ? 'ab 3 Ladungen je Gerät'
              : 'ΔT ${zahl(kuehl.$2)} °C',
        ),
        StatKarte(
          symbol: Icons.speed,
          farbe: schnell == null ? s.primary : _farbe(schnell.$1),
          bezeichnung: 'Am schnellsten',
          wert: schnell == null ? '–' : _name(schnell.$1),
          zusatz: schnell == null
              ? 'ab 3 Ladungen je Gerät'
              : '${zahl(schnell.$2, dez: 0)} %/h',
        ),
        StatKarte(
          symbol: Icons.battery_charging_full,
          farbe: s.primary,
          bezeichnung: 'Ausgewertete Ladungen',
          wert: ganzzahl(k.length),
          zusatz: '${zahl(stunden, dez: 0)} h Ladezeit',
        ),
        StatKarte(
          symbol: Icons.thermostat,
          farbe: waermeFarbe(context),
          bezeichnung: 'Ladungen über 40 °C',
          wert: '${zahl(ueber40, dez: 0)} %',
          zusatz:
              'typisch ΔT ${zahl(k.isEmpty ? null : median(k.map((x) => x.deltaTMax)))} °C',
        ),
      ],
    );
  }

  /// Median-Erwaermung je Ladegeraet als Balken — der schnelle Vergleich.
  Widget _erwaermungJeGeraet() {
    final zeilen = <(int, double, int)>[];
    for (final typ in _ergebnis.typen) {
      if (!_aktiv(typ)) continue;
      final w = [
        for (final k in _gefiltert)
          if (k.typ == typ) k.deltaTMax,
      ];
      if (w.isEmpty) continue;
      zeilen.add((typ, median(w), w.length));
    }
    if (zeilen.isEmpty) return const SizedBox.shrink();
    zeilen.sort((a, b) => a.$2.compareTo(b.$2));
    final hoechst = zeilen.map((z) => z.$2).reduce(math.max);
    final s = Theme.of(context).colorScheme;
    return Abschnitt(
      titel: 'Erwärmung je Ladegerät',
      hinweis: 'Median des Temperaturanstiegs je Ladung. Kürzer ist kühler.',
      erklaerung: Erklaerung.temperatur,
      kind: Column(
        children: [
          for (final (typ, wert, n) in zeilen)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(
                      _name(typ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, z) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 12,
                          width: hoechst <= 0
                              ? 0
                              : z.maxWidth * (wert / hoechst).clamp(0.02, 1.0),
                          decoration: BoxDecoration(
                            color: _farbe(typ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 72,
                    child: Text(
                      '${zahl(wert)} °C',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  SizedBox(
                    width: 34,
                    child: Text(
                      '$n×',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 11, color: s.outline),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Strom, Temperatur und Ladestand in einem Bild, Farbe = Ladegeraet.
  Widget _dreiD() {
    final punkte = <Scatter3dPoint>[];
    final sessions = _ergebnis.auswertung.sessions;
    var gesamt = 0;
    for (final s in sessions) {
      if (_aktiv(s.typ)) gesamt += s.punkte.length;
    }
    // Fuer Tausende Punkte gedacht, nicht fuer Zehntausende: gleichmaessig
    // ausduennen, damit das Drehen fluessig bleibt.
    final schritt = math.max(1, (gesamt / 4000).ceil());
    var i = 0;
    for (final s in sessions) {
      if (!_aktiv(s.typ)) continue;
      final farbe = _farbe(s.typ);
      for (final p in s.punkte) {
        if (i++ % schritt != 0) continue;
        punkte.add(Scatter3dPoint(p.strom, p.temp, p.soc, color: farbe));
      }
    }
    if (punkte.length < 20) return const SizedBox.shrink();
    return Abschnitt(
      titel: 'Strom, Wärme und Ladestand',
      hinweis:
          'Jeder Punkt ein Messwert beim Laden, die Farbe das Ladegerät. '
          'Ziehen dreht, Antippen öffnet das Vollbild.',
      kind: Scatter3dChart(
        points: punkte,
        axes: (
          Scatter3dAxis('Strom (A)', (v) => zahl(v, dez: 1)),
          Scatter3dAxis('Temperatur (°C)', (v) => zahl(v, dez: 0)),
          Scatter3dAxis('Ladestand (%)', (v) => zahl(v, dez: 0)),
        ),
        labels: const Scatter3dLabels(
          // Achsenpaare ohne Richtung: Nach „90°" liegt die waagerechte
          // Achse senkrecht, „A über B" waere dann falsch. Wie im Auto
          // Tracker.
          front: 'Strom · Temp.',
          top: 'Strom · Ladestand',
          side: 'Ladestand · Temp.',
          tilted: '3D',
          roll: '90°',
          title: 'Strom, Wärme und Ladestand',
        ),
        summary:
            '${ganzzahl(punkte.length)} Messpunkte'
            '${schritt > 1 ? ', jeder $schritt. gezeigt' : ''}.',
        height: 320,
      ),
    );
  }

  // -- Waerme ---------------------------------------------------------------

  List<Widget> _waerme() => [
    Abschnitt(
      titel: 'Wärme nach Ursache',
      erklaerung: Erklaerung.waerme,
      hinweis:
          'Minuten pro Tag über der jeweiligen Schwelle. Liegen Laden und '
          'Gebrauch gleichzeitig an, zählt es als Laden.',
      kind: WaermeInhalt(
        bilanzen: _ergebnis.waerme,
        hatRuhedaten: _ergebnis.hatRuhedaten,
      ),
    ),
    Abschnitt(
      titel: 'Drosseln bei Wärme',
      erklaerung: Erklaerung.throttling,
      hinweis:
          'Typischer Ladestrom je Grad Akkutemperatur, nur unterhalb von '
          '$socTaperGrenze % Ladestand. Fällt der Strom ab einer Schwelle steil '
          'ab, drosselt das Handy wegen der Wärme.',
      kind: LinienDiagramm(
        serien: _binSerien(_ergebnis.throttling),
        xAchse: 'Akkutemperatur [°C]',
        yAchse: 'Strom [A]',
        xEinheit: ' °C',
        yEinheit: ' A',
        dezY: 2,
        punkteZeigen: true,
        xToleranz: 1.5,
        zuWenigDatenText:
            'Noch zu wenig gemessen. Für jedes Grad braucht es mindestens '
            '$minSamplesProBin Messpunkte.',
      ),
    ),
    Abschnitt(
      titel: 'Erwärmung bei gleichem Strom',
      erklaerung: Erklaerung.waermeProStrom,
      hinweis:
          'Der faire Vergleich: Wie warm wird der Akku, wenn beide Ladegeräte '
          'denselben Strom schicken? Senkrecht lesen — bei gleichem Strom '
          'liegt die tiefere Kurve kühler.',
      kind: LinienDiagramm(
        serien: _binSerien(_ergebnis.waermeProStrom),
        xAchse: 'Ladestrom [A]',
        yAchse: 'ΔT [°C]',
        xEinheit: ' A',
        yEinheit: ' °C',
        dezX: 2,
        dezY: 1,
        xToleranz: 0.3,
        zuWenigDatenText:
            'Dafür braucht es Ladungen, die sich im Strom überlappen.',
      ),
    ),
    Abschnitt(
      titel: 'Wie schnell dein Gerät abkühlt',
      erklaerung: Erklaerung.abkuehlung,
      hinweis:
          'Die Zeitkonstante: in dieser Zeit fällt der Abstand zur Umgebung '
          'auf gut ein Drittel. Kleiner ist besser.',
      kind: AbkuehlInhalt(
        kennzahlen: _ergebnis.abkuehlung,
        insgesamt: _ergebnis.abkuehlungInsgesamt,
        hatRuhedaten: _ergebnis.hatRuhedaten,
        aktiv: _aktiv,
        name: _name,
        farbe: _farbe,
      ),
    ),
  ];

  // -- Serien ---------------------------------------------------------------

  /// Serien der "mittleren Ladesession"; Ladegeraete mit zu wenigen Ladungen
  /// fuer einen Median bekommen ihre Einzelverlaeufe.
  List<Serie> _kurvenSerien(
    double Function(Kurvenpunkt) wert,
    List<double> Function(Sessionverlauf) einzelWert, {
    bool mitBand = false,
  }) {
    final serien = <Serie>[];
    for (final typ in _ergebnis.typen) {
      if (!_aktiv(typ)) continue;
      final kurve = _ergebnis.kurveVon(typ);
      if (kurve != null) {
        serien.add(
          Serie(
            typ: typ,
            name: _name(typ),
            farbe: _farbe(typ),
            punkte: [
              for (final p in kurve.punkte)
                FlSpot(p.minute.toDouble(), wert(p)),
            ],
            bandUnten: mitBand
                ? [
                    for (final p in kurve.punkte)
                      FlSpot(p.minute.toDouble(), p.deltaTQ25),
                  ]
                : null,
            bandOben: mitBand
                ? [
                    for (final p in kurve.punkte)
                      FlSpot(p.minute.toDouble(), p.deltaTQ75),
                  ]
                : null,
          ),
        );
        continue;
      }
      final einzel = <List<FlSpot>>[
        for (final v in _ergebnis.einzelverlaeufe)
          if (v.typ == typ)
            [
              for (var i = 0; i < v.minuten.length; i++)
                FlSpot(v.minuten[i].toDouble(), einzelWert(v)[i]),
            ],
      ];
      if (einzel.isEmpty) continue;
      serien.add(
        Serie(
          typ: typ,
          name: _name(typ),
          farbe: _farbe(typ),
          punkte: const [],
          einzel: einzel,
        ),
      );
    }
    return serien;
  }

  String _einzelHinweis(List<Serie> serien) {
    final namen = [
      for (final s in serien)
        if (s.nurEinzel) s.name,
    ];
    if (namen.isEmpty) return '';
    return ' Für ${namen.join(', ')} liegen weniger als $minSessionsProBin '
        'Ladungen vor — dort ist jede einzelne dünn eingezeichnet.';
  }

  /// Eine Serie je ausgewaehltem Ladegeraet, auch ohne Bins — sonst meldete
  /// das Diagramm "nichts ausgewaehlt", obwohl etwas ausgewaehlt ist.
  List<Serie> _binSerien(List<BinKurve> kurven) {
    final proTyp = {for (final k in kurven) k.typ: k};
    return [
      for (final typ in _ergebnis.typen)
        if (_aktiv(typ))
          Serie(
            typ: typ,
            name: _name(typ),
            farbe: _farbe(typ),
            punkte: [
              for (final p in proTyp[typ]?.punkte ?? const <BinPunkt>[])
                FlSpot(p.x, p.stromMed),
            ],
          ),
    ];
  }

  List<BoxWerte> _boxen() {
    final werte = <BoxWerte>[];
    for (final typ in _ergebnis.typen) {
      if (!_aktiv(typ)) continue;
      final passend = _ergebnis.auswertung.kennzahlen.where(
        (k) => k.typ == typ,
      );
      final rohwerte = switch (_boxKennzahl) {
        BoxKennzahl.deltaT => passend.map((k) => k.deltaTMax),
        BoxKennzahl.aufheizrate =>
          passend.map((k) => k.aufheizrateCMin).whereType<double>(),
        BoxKennzahl.laderate => passend.map((k) => k.laderatePctH),
        BoxKennzahl.ueber40 => passend.map((k) => k.zeitUeber40Min),
      };
      final box = BoxWerte.aus(_name(typ), _farbe(typ), rohwerte);
      if (box != null) werte.add(box);
    }
    return werte;
  }
}
