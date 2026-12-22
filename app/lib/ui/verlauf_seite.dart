import 'package:flutter/material.dart';

import '../model/bestand.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'diagramme/tagesdiagramm.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'zeitachse.dart';

/// Ein Tag am Stueck: Temperatur und Ladestand ueber 24 Stunden, Ladungen
/// und Leerlauf zusammen.
///
/// Die Leerlaufaufzeichnung gab es seit 08/2026, zu sehen war sie nur in
/// verdichteter Form (Abkuehlung, Waerme nach Ursache). Hier steht jeder
/// Punkt — man sieht die Fahrt mit Navigation, das Spiel, die Sonne.
class VerlaufSeite extends StatefulWidget {
  final Widget? aktionen;
  const VerlaufSeite({super.key, this.aktionen});

  @override
  State<VerlaufSeite> createState() => _VerlaufSeiteState();
}

class _VerlaufSeiteState extends State<VerlaufSeite> {
  DateTime _tag = _heute();

  /// Ausschnitt und Zeiger, gemeinsam fuer Temperatur und Ladestand.
  final Zeitachse _zeit = Zeitachse();

  @override
  void dispose() {
    _zeit.dispose();
    super.dispose();
  }

  /// Auf einen anderen Tag wechseln. Ausschnitt und Zeiger gehoerten zum
  /// alten Tag und fallen weg.
  void _tagSetzen(DateTime neu) {
    if (neu == _tag) return;
    _zeit.zuruecksetzen();
    setState(() => _tag = neu);
  }

  static DateTime _heute() {
    final j = DateTime.now();
    return DateTime(j.year, j.month, j.day);
  }

  // Zwischenspeicher: Den Tag aus 100.000 Punkten herauszusuchen ist billig,
  // aber nicht bei jedem Neuzeichnen.
  Bestand? _fuerBestand;
  DateTime? _fuerTag;
  List<Tagespunkt> _punkte = const [];

  bool _startGesetzt = false;

  List<Tagespunkt> _punkteVon(Bestand b) {
    // Beim ersten Bestand: Ist heute nichts gemessen, mit dem letzten Tag
    // beginnen, an dem es Daten gibt — statt mit einer leeren Seite.
    if (!_startGesetzt && !b.istLeer) {
      _startGesetzt = true;
      final zeitraum = b.zeitraum;
      if (zeitraum != null && b.tag(_tag).isEmpty) {
        _tag = _tagVon(zeitraum.$2);
      }
    }
    if (!identical(b, _fuerBestand) || _fuerTag != _tag) {
      _fuerBestand = b;
      _fuerTag = _tag;
      _punkte = b.tag(_tag);
    }
    return _punkte;
  }

  void _verschieben(int tage, (DateTime, DateTime)? zeitraum) {
    final neu = _tag.add(Duration(days: tage));
    if (neu.isAfter(_heute())) return;
    if (zeitraum != null && neu.isBefore(_tagVon(zeitraum.$1))) return;
    _tagSetzen(neu);
  }

  double _minuteVon(DateTime z) => z.difference(_tag).inSeconds / 60.0;

  DateTime _tagVon(DateTime z) => DateTime(z.year, z.month, z.day);

  Future<void> _waehlen((DateTime, DateTime)? zeitraum) async {
    final gewaehlt = await showDatePicker(
      context: context,
      initialDate: _tag,
      firstDate: zeitraum == null ? DateTime(2020) : _tagVon(zeitraum.$1),
      lastDate: _heute(),
    );
    if (gewaehlt != null) _tagSetzen(gewaehlt);
  }

  @override
  Widget build(BuildContext context) {
    final daten = AppScope.von(context).daten;
    return ListenableBuilder(
      listenable: daten,
      builder: (context, _) {
        final zeitraum = daten.bestand.zeitraum;
        final punkte = _punkteVon(daten.bestand);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Verlauf'),
            actions: [
              IconButton(
                tooltip: 'Datum wählen',
                icon: const Icon(Icons.calendar_month_outlined),
                onPressed: () => _waehlen(zeitraum),
              ),
              ?widget.aktionen,
            ],
            bottom: punkte.isEmpty
                ? null
                : ZoomLeiste(
                    zeit: _zeit,
                    voll: Tagesdiagramm.voll,
                    ganz: 'Ganzer Tag',
                    wahl: const [
                      (name: '3 h', laenge: 180),
                      (name: '1 h', laenge: 60),
                      (name: '10 min', laenge: 10),
                    ],
                    format: uhrzeitAusMinuten,
                    // Heute endet der Tag beim letzten Messpunkt, nicht um
                    // Mitternacht.
                    ende: _minuteVon(punkte.last.punkt.zeit),
                  ),
          ),
          body: GestureDetector(
            // Wischen ausserhalb der Diagramme wechselt den Tag.
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() < 300) return;
              _verschieben(v > 0 ? -1 : 1, zeitraum);
            },
            child: RefreshIndicator(
              onRefresh: () => daten.aktualisieren(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                children: [
                  _Tagwahl(
                    tag: _tag,
                    zurueck: () => _verschieben(-1, zeitraum),
                    vor: _tag.isBefore(_heute())
                        ? () => _verschieben(1, zeitraum)
                        : null,
                  ),
                  const SizedBox(height: 8),
                  if (punkte.isEmpty)
                    const SizedBox(
                      height: 320,
                      child: LeerHinweis(
                        symbol: Icons.timeline,
                        titel: 'An diesem Tag nichts gemessen',
                        text:
                            'Die Leerlaufaufzeichnung lässt sich in den '
                            'Einstellungen einschalten.',
                      ),
                    )
                  else
                    ..._inhalt(context, daten, punkte),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _inhalt(
    BuildContext context,
    AppDaten daten,
    List<Tagespunkt> punkte,
  ) {
    final s = Theme.of(context).colorScheme;
    final bilanz = _Tagesbilanz.aus(punkte);
    final ladungen = <int?, int>{};
    for (final p in punkte) {
      if (p.laedt) ladungen[p.ladungId] = p.typ;
    }

    return [
      Abschnitt(
        titel: 'Akkutemperatur',
        kind: Tagesdiagramm(
          tag: _tag,
          zeit: _zeit,
          punkte: punkte,
          wert: (p) => p.punkt.temp,
          einheit: ' °C',
          linie: s.primary,
        ),
      ),
      Row(
        children: [
          Expanded(
            child: _Wert(titel: 'Max', wert: '${zahl(bilanz.max)} °C'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Wert(titel: 'Über 35 °C', wert: _dauer(bilanz.ueber35Min)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Wert(titel: 'Ladungen', wert: '${ladungen.length}'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (bilanz.ueber35Min > 0) _Ursachen(bilanz: bilanz),
      Abschnitt(
        titel: 'Ladestand',
        kind: Tagesdiagramm(
          tag: _tag,
          zeit: _zeit,
          punkte: punkte,
          wert: (p) => p.punkt.soc,
          einheit: ' %',
          dez: 0,
          linie: s.tertiary,
          hoehe: 130,
          bildschirm: false,
        ),
      ),
      if (ladungen.isNotEmpty)
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final typ in ladungen.values.toSet())
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Farbpunkt(ladeartFarbe(typ, Theme.of(context).brightness)),
                  const SizedBox(width: 6),
                  Text(daten.name(typ), style: const TextStyle(fontSize: 12)),
                ],
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 14,
                  height: 5,
                  decoration: BoxDecoration(
                    color: s.onSurfaceVariant.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                const Text('Bildschirm an', style: TextStyle(fontSize: 12)),
              ],
            ),
          ],
        ),
    ];
  }

  String _dauer(double minuten) {
    if (minuten < 1) return '–';
    final h = minuten ~/ 60;
    final m = (minuten % 60).round();
    return h == 0 ? '$m min' : '$h h ${m.toString().padLeft(2, '0')}';
  }
}

/// Wie lange es ueber 35 °C war und woran es lag — zeitgewichtet, ein
/// Intervall zaehlt hoechstens zehn Minuten (darueber ist es eine Luecke).
class _Tagesbilanz {
  final double max;
  final double ueber35Min;
  final double laden;
  final double bildschirm;
  final double ruhe;

  const _Tagesbilanz(
    this.max,
    this.ueber35Min,
    this.laden,
    this.bildschirm,
    this.ruhe,
  );

  factory _Tagesbilanz.aus(List<Tagespunkt> punkte) {
    var max = double.negativeInfinity;
    var laden = 0.0, bildschirm = 0.0, ruhe = 0.0;
    for (var i = 0; i < punkte.length; i++) {
      final p = punkte[i];
      if (p.punkt.temp > max) max = p.punkt.temp;
      if (p.punkt.temp < 35 || i + 1 >= punkte.length) continue;
      final dt =
          punkte[i + 1].punkt.zeit.difference(p.punkt.zeit).inSeconds / 60.0;
      final min = dt.clamp(0, 10).toDouble();
      if (p.laedt) {
        laden += min;
      } else if (p.punkt.bildschirmAn == true) {
        bildschirm += min;
      } else {
        ruhe += min;
      }
    }
    return _Tagesbilanz(
      max,
      laden + bildschirm + ruhe,
      laden,
      bildschirm,
      ruhe,
    );
  }
}

class _Ursachen extends StatelessWidget {
  final _Tagesbilanz bilanz;
  const _Ursachen({required this.bilanz});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final teile = [
      ('Laden', bilanz.laden, s.primary),
      ('Bildschirm', bilanz.bildschirm, waermeFarbe(context)),
      ('Ruhe', bilanz.ruhe, s.outlineVariant),
    ];
    final summe = bilanz.ueber35Min;
    return Abschnitt(
      titel: 'Wärme nach Ursache',
      hinweis: 'Woher die Zeit über 35 °C an diesem Tag kam.',
      kind: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (final (_, wert, farbe) in teile)
                    if (wert > 0)
                      Expanded(
                        flex: (wert / summe * 1000).round().clamp(1, 1000),
                        child: Container(color: farbe),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            [
              for (final (name, wert, _) in teile)
                '$name ${zahl(100 * wert / summe, dez: 0)} %',
            ].join(' · '),
            style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Tagwahl extends StatelessWidget {
  final DateTime tag;
  final VoidCallback zurueck;
  final VoidCallback? vor;

  const _Tagwahl({required this.tag, required this.zurueck, this.vor});

  static const _wochentage = [
    'Montag',
    'Dienstag',
    'Mittwoch',
    'Donnerstag',
    'Freitag',
    'Samstag',
    'Sonntag',
  ];
  static const _monate = [
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ];

  @override
  Widget build(BuildContext context) {
    final heute = DateTime.now();
    final istHeute =
        tag.year == heute.year &&
        tag.month == heute.month &&
        tag.day == heute.day;
    return Row(
      children: [
        IconButton(
          tooltip: 'Vortag',
          icon: const Icon(Icons.chevron_left),
          onPressed: zurueck,
        ),
        Expanded(
          child: Text(
            istHeute
                ? 'Heute'
                : '${_wochentage[tag.weekday - 1]}, ${tag.day}. ${_monate[tag.month - 1]}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton(
          tooltip: 'Nächster Tag',
          icon: const Icon(Icons.chevron_right),
          onPressed: vor,
        ),
      ],
    );
  }
}

class _Wert extends StatelessWidget {
  final String titel;
  final String wert;
  const _Wert({required this.titel, required this.wert});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titel,
              style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(wert, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
