import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../analyse/aggregation.dart';
import '../analyse/live_ladung.dart';
import '../model/messpunkt.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'diagramme/linien_diagramm.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'laufende_seite.dart';

/// Welcher Ausschnitt der Ladung in den Diagrammen steht.
enum Zeitfenster {
  min5('5 min', 5),
  min30('30 min', 30),
  gesamt('Gesamt', null);

  final String name;
  final int? minuten;
  const Zeitfenster(this.name, this.minuten);
}

/// Dashboard der laufenden Ladung, ab der ersten Sekunde.
///
/// Gespeichert wird weiterhin alle 30 s. Fuer diese Ansicht kommen zusaetzlich
/// Sekundenwerte aus dem Arbeitsspeicher des Dienstes (`Feinpuffer.kt`) ueber
/// den Livestrom. Was vor dem Puffer liegt — etwa weil der Dienst mitten in
/// der Ladung neu gestartet ist —, fuellen die 30-Sekunden-Punkte aus der
/// Datenbank auf.
class LadedashboardSeite extends StatefulWidget {
  final int ladungId;
  const LadedashboardSeite({super.key, required this.ladungId});

  @override
  State<LadedashboardSeite> createState() => _LadedashboardSeiteState();
}

class _LadedashboardSeiteState extends State<LadedashboardSeite> {
  Zeitfenster _fenster = Zeitfenster.gesamt;
  LiveDaten? _live;
  AppDaten? _daten;

  /// 30-s-Punkte aus der Datenbank, nachgeladen bei jedem neuen Punkt.
  List<Messpunkt> _gespeichert = const [];
  int _gespeichertStand = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.von(context);
    if (_live != scope.live) {
      _live?.removeListener(_nachladen);
      _live = scope.live..addListener(_nachladen);
      _daten = scope.daten;
      _nachladen();
    }
  }

  @override
  void dispose() {
    _live?.removeListener(_nachladen);
    super.dispose();
  }

  Future<void> _nachladen() async {
    final z = _live!.zustand;
    final stand = z.ladungId == widget.ladungId ? z.aktuellePunkte : 0;
    if (stand == _gespeichertStand) return;
    _gespeichertStand = stand;
    final punkte = await _daten!.laufendePunkte(widget.ladungId);
    if (mounted) setState(() => _gespeichert = punkte);
  }

  /// Gespeicherte Punkte vor Beginn des Puffers, danach die Sekundenwerte.
  List<Messpunkt> _verlauf(LiveDaten live) {
    final fein = live.feinLadung == widget.ladungId
        ? live.fein
        : const <Messpunkt>[];
    if (fein.isEmpty) return _gespeichert;
    final beginn = fein.first.zeit;
    return [
      for (final p in _gespeichert)
        if (p.zeit.isBefore(beginn)) p,
      ...fein,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.von(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.live, scope.daten]),
      builder: (context, _) {
        final live = scope.live;
        final daten = scope.daten;
        final laeuft = live.zustand.ladungId == widget.ladungId;
        final typ = laeuft
            ? live.aktuelleLadeart
            : (daten.bestand.ladung(widget.ladungId)?.typ ?? 0);
        final verlauf = _verlauf(live);
        final k = liveKennzahlen(verlauf);
        final typisch = daten.ergebnis?.kurveVon(typ);
        final farbe = ladeartFarbe(typ, Theme.of(context).brightness);

        return Scaffold(
          appBar: AppBar(
            title: Text(laeuft ? 'Laufende Ladung' : 'Ladung beendet'),
            actions: [
              IconButton(
                tooltip: 'Kennzahlen wie in der Auswertung',
                icon: const Icon(Icons.analytics_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LaufendeSeite(ladungId: widget.ladungId),
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              _Kopf(
                laeuft: laeuft,
                name: daten.name(typ),
                farbe: farbe,
                verbindung: live.zustand.ladungVerbindung.bezeichnung,
                dauer: k?.dauer,
                temp: laeuft ? live.werte?.temperaturC : k?.tempAktuell,
                leistung: k?.leistungW,
                strom: laeuft ? live.werte?.stromA : verlauf.lastOrNull?.strom,
                soc: laeuft
                    ? live.werte?.ladestandProzent?.toDouble()
                    : k?.socAktuell,
                spannung: laeuft ? live.werte?.spannungV : null,
                punkte: verlauf.length,
              ),
              const SizedBox(height: 12),
              if (k == null)
                const SizedBox(
                  height: 240,
                  child: LeerHinweis(
                    symbol: Icons.hourglass_top,
                    titel: 'Gleich geht es los',
                    text: 'Die ersten Werte kommen in den nächsten Sekunden.',
                  ),
                )
              else ...[
                KachelRaster(
                  kacheln: _kacheln(context, k, typisch, daten.name(typ)),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<Zeitfenster>(
                    showSelectedIcon: false,
                    segments: [
                      for (final f in Zeitfenster.values)
                        ButtonSegment(value: f, label: Text(f.name)),
                    ],
                    selected: {_fenster},
                    onSelectionChanged: (a) =>
                        setState(() => _fenster = a.first),
                  ),
                ),
                const SizedBox(height: 12),
                ..._diagramme(
                  context,
                  verlauf,
                  k,
                  typisch,
                  typ,
                  farbe,
                  daten.name(typ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  List<Widget> _kacheln(
    BuildContext context,
    LiveKennzahlen k,
    Kurve? typisch,
    String name,
  ) {
    final s = Theme.of(context).colorScheme;
    final warm = waermeFarbe(context);
    final rate = k.laderatePctH;
    final heiz = k.aufheizrateCMin;
    final bis80 = k.restzeitBis(80);
    final voll = k.restzeitBis(100);
    final abstand = abstandZurTypischen(k, typisch);

    return [
      StatKarte(
        symbol: Icons.battery_charging_full,
        farbe: s.primary,
        bezeichnung: 'Geladen',
        wert: '+${zahl(k.geladenProzent, dez: 0)} %',
        zusatz:
            '${zahl(k.socStart, dez: 0)} → ${zahl(k.socAktuell, dez: 0)} %'
            '${rate == null ? '' : ' · ${zahl(rate, dez: 0)} %/h'}',
      ),
      StatKarte(
        symbol: Icons.bolt,
        farbe: s.tertiary,
        bezeichnung: k.leistungGemessen ? 'Energie' : 'Energie (geschätzt)',
        wert: '${zahl(k.energieWh, dez: 1)} Wh',
        zusatz: k.dauer.inSeconds < 1
            ? null
            : 'Ø ${zahl(k.energieWh * 3600 / k.dauer.inSeconds, dez: 1)} W',
      ),
      StatKarte(
        symbol: Icons.trending_up,
        farbe: warm,
        bezeichnung: 'Erwärmung',
        wert: '${k.deltaT >= 0 ? '+' : ''}${zahl(k.deltaT)} °C',
        zusatz: heiz == null
            ? 'Rate ab 1 min'
            : '${heiz >= 0 ? '+' : ''}${zahl(heiz, dez: 2)} °C/min',
      ),
      StatKarte(
        symbol: Icons.thermostat,
        farbe: warm,
        bezeichnung: 'Höchstwert',
        wert: '${zahl(k.tempMax)} °C',
        zusatz: 'Start ${zahl(k.tempStart)} °C',
      ),
      StatKarte(
        symbol: Icons.timer_outlined,
        farbe: s.primary,
        bezeichnung: 'Bis 80 %',
        wert: k.socAktuell >= 80 ? 'erreicht' : _dauer(bis80),
        zusatz: voll == null ? null : 'voll in ca. ${_dauer(voll)} (grob)',
      ),
      StatKarte(
        symbol: Icons.compare_arrows,
        farbe: s.secondary,
        bezeichnung: 'Im Vergleich',
        wert: abstand == null
            ? '–'
            : abstand.abs() < 0.3
            ? 'wie üblich'
            : '${zahl(abstand.abs())} °C ${abstand > 0 ? 'wärmer' : 'kühler'}',
        zusatz: abstand == null
            ? 'noch keine typische Kurve'
            : 'als sonst mit $name',
      ),
    ];
  }

  String _dauer(Duration? d) {
    if (d == null) return '–';
    final min = (d.inSeconds / 60).round();
    if (min < 60) return '$min min';
    return '${min ~/ 60} h ${(min % 60).toString().padLeft(2, '0')}';
  }

  List<Widget> _diagramme(
    BuildContext context,
    List<Messpunkt> verlauf,
    LiveKennzahlen k,
    Kurve? typisch,
    int typ,
    Color farbe,
    String name,
  ) {
    final s = Theme.of(context).colorScheme;
    final beginn = verlauf.first.zeit;
    double minute(Messpunkt p) =>
        p.zeit.difference(beginn).inMilliseconds / 60000;

    final ende = minute(verlauf.last);
    final ab = _fenster.minuten == null
        ? 0.0
        : math.max(0.0, ende - _fenster.minuten!);
    final sichtbar = ausduennen([
      for (final p in verlauf)
        if (minute(p) >= ab) p,
    ]);
    final xToleranz = math.max(0.05, (ende - ab) / 80);
    final dezX = ende - ab < 10 ? 1 : 0;

    List<FlSpot> spots(double Function(Messpunkt) wert) => [
      for (final p in sichtbar) FlSpot(minute(p), wert(p)),
    ];

    final temperatur = [
      Serie(typ: typ, name: name, farbe: farbe, punkte: spots((p) => p.temp)),
      if (typisch != null)
        Serie(
          typ: 0,
          name: 'typisch',
          farbe: s.outline,
          punkte: [
            for (final p in typisch.punkte)
              if (p.minute >= ab && p.minute <= ende + 1)
                FlSpot(p.minute.toDouble(), k.tempStart + p.deltaTMed),
          ],
        ),
    ];

    final mitSpannung = verlauf.any((p) => p.spannung != null);
    return [
      Abschnitt(
        titel: 'Akkutemperatur',
        hinweis: typisch == null
            ? null
            : 'Grau: so verläuft es sonst mit diesem Ladegerät.',
        kind: LinienDiagramm(
          serien: temperatur,
          xAchse: 'Minuten seit Ladebeginn',
          yAchse: '°C',
          xEinheit: ' min',
          yEinheit: ' °C',
          dezX: dezX,
          xToleranz: xToleranz,
          nullLinieZeigen: false,
        ),
      ),
      Abschnitt(
        titel: mitSpannung ? 'Ladeleistung' : 'Ladestrom',
        hinweis: 'Je Bildpunkt gemittelt — einzelne Sekunden rauschen stark.',
        kind: LinienDiagramm(
          serien: [
            Serie(
              typ: typ,
              name: name,
              farbe: s.tertiary,
              punkte: spots(
                (p) => mitSpannung
                    ? p.strom * (p.spannung ?? nennspannungV)
                    : p.strom,
              ),
            ),
          ],
          xAchse: 'Minuten seit Ladebeginn',
          yAchse: mitSpannung ? 'W' : 'A',
          xEinheit: ' min',
          yEinheit: mitSpannung ? ' W' : ' A',
          dezX: dezX,
          dezY: mitSpannung ? 1 : 2,
          xToleranz: xToleranz,
        ),
      ),
      Abschnitt(
        titel: 'Ladestand',
        kind: LinienDiagramm(
          serien: [
            Serie(
              typ: typ,
              name: name,
              farbe: s.primary,
              punkte: spots((p) => p.soc),
            ),
          ],
          xAchse: 'Minuten seit Ladebeginn',
          yAchse: '%',
          xEinheit: ' min',
          yEinheit: ' %',
          dezX: dezX,
          dezY: 0,
          xToleranz: xToleranz,
          nullLinieZeigen: false,
        ),
      ),
    ];
  }
}

class _Kopf extends StatelessWidget {
  final bool laeuft;
  final String name;
  final Color farbe;
  final String verbindung;
  final Duration? dauer;
  final double? temp;
  final double? leistung;
  final double? strom;
  final double? soc;
  final double? spannung;
  final int punkte;

  const _Kopf({
    required this.laeuft,
    required this.name,
    required this.farbe,
    required this.verbindung,
    required this.dauer,
    required this.temp,
    required this.leistung,
    required this.strom,
    required this.soc,
    required this.spannung,
    required this.punkte,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final vorn = s.onPrimaryContainer;
    final d = dauer;
    final zeit = d == null
        ? ''
        : '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')} min';
    return Card(
      color: s.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (laeuft) ...[
                  _LivePunkt(farbe: vorn),
                  const SizedBox(width: 8),
                ],
                Farbpunkt(farbe),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    laeuft ? '$name · $verbindung' : name,
                    style: TextStyle(color: vorn, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(zeit, style: TextStyle(color: vorn, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              temp == null ? '–' : '${zahl(temp)} °C',
              style: TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.w600,
                letterSpacing: -1,
                color: vorn,
              ),
            ),
            Wrap(
              spacing: 18,
              runSpacing: 4,
              children: [
                if (leistung != null) _Wert('${zahl(leistung)} W', vorn),
                if (strom != null) _Wert('${zahl(strom, dez: 2)} A', vorn),
                if (soc != null) _Wert('${zahl(soc, dez: 0)} %', vorn),
                if (spannung != null)
                  _Wert('${zahl(spannung, dez: 2)} V', vorn),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              laeuft
                  ? 'Jede Sekunde aktualisiert · ${ganzzahl(punkte)} Werte'
                  : '${ganzzahl(punkte)} Werte',
              style: TextStyle(
                color: vorn.withValues(alpha: 0.75),
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Wert extends StatelessWidget {
  final String text;
  final Color farbe;
  const _Wert(this.text, this.farbe);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: 16, color: farbe));
}

/// Pulsierender Punkt: Hier ist es live.
class _LivePunkt extends StatefulWidget {
  final Color farbe;
  const _LivePunkt({required this.farbe});

  @override
  State<_LivePunkt> createState() => _LivePunktState();
}

class _LivePunktState extends State<_LivePunkt>
    with SingleTickerProviderStateMixin {
  late final _puls = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _puls.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.3, end: 1.0).animate(_puls),
    child: Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: widget.farbe, shape: BoxShape.circle),
    ),
  );
}
