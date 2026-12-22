import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../daten/lader.dart';
import '../logging/dienst.dart';
import '../model/ladeart.dart';
import '../model/messpunkt.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'format.dart';
import 'gestaltung.dart';
import '../analyse/live_ladung.dart';
import 'ladedashboard_seite.dart';

/// Was gerade passiert: Livewerte, Ladegeraet, die letzte Ladung, der Tag.
///
/// Das Ladegeraet steht hier als Chips direkt unter den Livewerten. Vorher
/// lag die Auswahl auf einer eigenen Aufzeichnungsseite — wer ansteckte und
/// das Geraet wechseln wollte, musste erst dorthin.
class JetztSeite extends StatefulWidget {
  final Widget? aktionen;
  const JetztSeite({super.key, this.aktionen});

  @override
  State<JetztSeite> createState() => _JetztSeiteState();
}

class _JetztSeiteState extends State<JetztSeite> {
  LiveDaten? _live;
  AppDaten? _daten;

  /// Punkte der laufenden Ladung fuer die kleine Kurve.
  List<Messpunkt> _laufend = const [];
  int? _fuerLadung;
  int _fuerPunkte = -1;

  /// Gibt es einen Ordner aus der CSV-Zeit, dessen Daten noch nicht
  /// uebernommen sind?
  bool _altOrdner = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.von(context);
    if (_live != scope.live) {
      _live?.removeListener(_laufendPruefen);
      _live = scope.live..addListener(_laufendPruefen);
      _daten = scope.daten;
      Lader.gemerkterOrdner().then((o) {
        if (mounted) setState(() => _altOrdner = o != null);
      });
    }
  }

  @override
  void dispose() {
    _live?.removeListener(_laufendPruefen);
    super.dispose();
  }

  Future<void> _laufendPruefen() async {
    final z = _live!.zustand;
    final id = z.ladungId;
    if (id == null) {
      if (_laufend.isNotEmpty) setState(() => _laufend = const []);
      _fuerLadung = null;
      return;
    }
    if (id == _fuerLadung && z.aktuellePunkte == _fuerPunkte) return;
    _fuerLadung = id;
    _fuerPunkte = z.aktuellePunkte;
    final punkte = await _daten!.laufendePunkte(id);
    if (mounted) setState(() => _laufend = punkte);
  }

  Future<void> _starten() async {
    final bote = ScaffoldMessenger.of(context);
    if (!await Dienst.benachrichtigungenErlauben()) {
      bote.showSnackBar(
        const SnackBar(
          content: Text(
            'Ohne Benachrichtigung darf Android nicht im Hintergrund '
            'aufzeichnen.',
          ),
        ),
      );
      return;
    }
    await Dienst.starten();
    if (!await Dienst.akkuOptimierungAus() && mounted) {
      final ja = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Akkuoptimierung ausschalten?'),
          content: const Text(
            'Sonst beendet Android die Aufzeichnung irgendwann, und mitten in '
            'einer Ladung fehlen Messpunkte.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Später'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Ausschalten'),
            ),
          ],
        ),
      );
      if (ja == true) await Dienst.akkuOptimierungAnfragen();
    }
  }

  Future<void> _importieren() async {
    final bote = ScaffoldMessenger.of(context);
    final daten = _daten!;
    final quelle =
        await Lader.gespeicherteQuelle() ?? await Lader.ordnerWaehlen();
    if (quelle == null) return;
    bote.showSnackBar(const SnackBar(content: Text('Übernehme Daten …')));
    try {
      final dateien = await Lader.lesen(quelle);
      final e = await daten.importieren(dateien);
      bote.hideCurrentSnackBar();
      bote.showSnackBar(
        SnackBar(
          content: Text(
            '${ganzzahl(e.ladungen)} Ladungen und ${ganzzahl(e.punkte)} '
            'Messpunkte übernommen',
          ),
        ),
      );
    } catch (f) {
      bote.hideCurrentSnackBar();
      bote.showSnackBar(SnackBar(content: Text('Import fehlgeschlagen: $f')));
    }
  }

  Future<void> _ladegeraetAnlegen() async {
    final daten = _daten!;
    final name = await namenErfragen(context, titel: 'Ladegerät hinzufügen');
    if (name == null) return;
    final typ = naechsteFreieNummer(daten.typen);
    await daten.ladegeraetSetzen(typ, name);
    await _live!.ladeartWaehlen(typ);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.von(context);
    final daten = scope.daten;
    final live = scope.live;
    return ListenableBuilder(
      listenable: Listenable.merge([daten, live]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Jetzt'), actions: [?widget.aktionen]),
        body: RefreshIndicator(
          onRefresh: () => daten.aktualisieren(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: _inhalt(context, daten, live),
          ),
        ),
      ),
    );
  }

  List<Widget> _inhalt(BuildContext context, AppDaten daten, LiveDaten live) {
    if (!Dienst.verfuegbar) {
      return [
        const SizedBox(
          height: 360,
          child: LeerHinweis(
            symbol: Icons.phone_android,
            titel: 'Livewerte gibt es nur auf dem Handy',
            text:
                'Auf dem Desktop wertet die App den Ordner mit den CSV-Dateien '
                'aus — siehe Verlauf, Auswertung und Ladungen.',
          ),
        ),
      ];
    }
    final z = live.zustand;
    final fehler = z.letzterFehler;
    return [
      if (!z.laeuft) _Einrichtung(aufStarten: _starten),
      if (_altOrdner && !daten.hatDaten && !daten.laedt)
        _Hinweiskarte(
          symbol: Icons.drive_folder_upload_outlined,
          titel: 'Bisherige Daten übernehmen',
          text:
              'Die App speichert jetzt in einer eigenen Datenbank. Deine '
              'CSV-Dateien aus dem bisherigen Ordner lassen sich einmalig '
              'übernehmen.',
          knopf: 'Übernehmen',
          aufKnopf: _importieren,
        ),
      if (fehler != null)
        _Hinweiskarte(
          symbol: Icons.error_outline,
          titel: 'Zuletzt ging etwas schief',
          text: fehler,
        ),
      _Statuskarte(
        zustand: z,
        werte: live.werte,
        kurve: _kurve(daten, live),
        trend: z.laedt ? aufheizrate(_feinVon(live)) : null,
        aufTippen: z.ladungId == null
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LadedashboardSeite(ladungId: z.ladungId!),
                ),
              ),
      ),
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(
          z.laedt
              ? 'Ladegerät · ein Tipp bucht die laufende Ladung um'
              : 'Ladegerät · gilt für die nächste Ladung',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final typ in daten.typen)
            ChoiceChip(
              avatar: Farbpunkt(
                ladeartFarbe(typ, Theme.of(context).brightness),
              ),
              label: Text(daten.name(typ)),
              selected: live.aktuelleLadeart == typ,
              onSelected: (_) => live.ladeartWaehlen(typ),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 18),
            label: Text(daten.typen.isEmpty ? 'Ladegerät anlegen' : 'Neu'),
            onPressed: _ladegeraetAnlegen,
          ),
        ],
      ),
      const SizedBox(height: 16),
      KachelRaster(kacheln: _kacheln(context, daten, z)),
    ];
  }

  /// Sekundenwerte der laufenden Ladung, sofern sie zu ihr gehoeren.
  List<Messpunkt> _feinVon(LiveDaten live) =>
      live.feinLadung != null && live.feinLadung == live.zustand.ladungId
      ? live.fein
      : const [];

  /// Die kleine Kurve: beim Laden die Sekundenwerte der laufenden Ladung
  /// (sofort da), ersatzweise ihre gespeicherten Punkte; sonst die letzten
  /// drei Stunden.
  List<double> _kurve(AppDaten daten, LiveDaten live) {
    if (live.zustand.laedt) {
      final fein = _feinVon(live);
      final quelle = fein.length >= 2 ? fein : _laufend;
      return [for (final p in ausduennen(quelle, maximal: 120)) p.temp];
    }
    final ab = DateTime.now().subtract(const Duration(hours: 3));
    return [
      for (final p in daten.bestand.tag(DateTime.now()))
        if (p.punkt.zeit.isAfter(ab)) p.punkt.temp,
    ];
  }

  List<Widget> _kacheln(BuildContext context, AppDaten daten, DienstZustand z) {
    final s = Theme.of(context).colorScheme;
    final fertige = [
      for (final l in daten.bestand.ladungen)
        if (l.punkte.isNotEmpty && l.id != z.ladungId) l,
    ];
    final letzte = fertige.isEmpty
        ? null
        : fertige.reduce(
            (a, b) => a.punkte.first.zeit.isAfter(b.punkte.first.zeit) ? a : b,
          );
    final heute = daten.bestand.tag(DateTime.now());
    final maxHeute = heute.isEmpty
        ? null
        : heute.map((p) => p.punkt.temp).reduce(math.max);

    return [
      StatKarte(
        symbol: Icons.battery_charging_full,
        farbe: letzte == null
            ? s.primary
            : ladeartFarbe(letzte.typ, Theme.of(context).brightness),
        bezeichnung: 'Letzte Ladung',
        wert: letzte == null
            ? '–'
            : '${letzte.punkte.first.soc.round()} → '
                  '${letzte.punkte.last.soc.round()} %',
        zusatz: letzte == null
            ? 'noch keine'
            : '${letzte.punkte.last.zeit.difference(letzte.punkte.first.zeit).inMinutes} min · '
                  'max ${zahl(letzte.punkte.map((p) => p.temp).reduce(math.max))} °C',
        aufTippen: letzte == null
            ? null
            : () => ladungOeffnen(context, daten, roh: letzte),
      ),
      StatKarte(
        symbol: Icons.thermostat,
        farbe: waermeFarbe(context),
        bezeichnung: 'Heute',
        wert: maxHeute == null ? '–' : 'max ${zahl(maxHeute)} °C',
        zusatz: '${heute.length} Messpunkte',
      ),
    ];
  }
}

/// Fragt nach einem Namen. `null` bei Abbruch oder leerer Eingabe.
Future<String?> namenErfragen(
  BuildContext context, {
  required String titel,
  String vorschlag = '',
}) async {
  final feld = TextEditingController(text: vorschlag);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titel),
      content: TextField(
        controller: feld,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Name',
          hintText: 'Nachttisch-Pad',
        ),
        onSubmitted: (t) => Navigator.pop(context, t),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, feld.text),
          child: const Text('Speichern'),
        ),
      ],
    ),
  );
  feld.dispose();
  final t = name?.trim();
  return t == null || t.isEmpty ? null : t;
}

class _Statuskarte extends StatelessWidget {
  final DienstZustand zustand;
  final Akkuwerte? werte;
  final List<double> kurve;

  /// Aufheizrate der laufenden Ladung in °C/min.
  final double? trend;
  final VoidCallback? aufTippen;

  const _Statuskarte({
    required this.zustand,
    required this.werte,
    required this.kurve,
    required this.trend,
    required this.aufTippen,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final w = werte;
    final status = zustand.laedt
        ? 'Lädt ${zustand.ladungVerbindung.bezeichnung} · seit '
              '${zustand.dauer?.inMinutes ?? 0} min'
        : (zustand.laeuft ? 'Leerlauf · zeichnet auf' : 'Aufzeichnung aus');
    final vorn = s.onPrimaryContainer;

    return Card(
      color: s.primaryContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: aufTippen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    zustand.laedt ? Icons.bolt : Icons.battery_std,
                    size: 18,
                    color: vorn,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      status,
                      style: TextStyle(color: vorn, fontSize: 13),
                    ),
                  ),
                  if (aufTippen != null) Icon(Icons.chevron_right, color: vorn),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    w?.temperaturC == null ? '–' : '${zahl(w!.temperaturC)} °C',
                    style: TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -1,
                      color: vorn,
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (trend case final t? when zustand.laedt)
                    Text(
                      '${t >= 0 ? '+' : ''}${zahl(t, dez: 2)} °C/min',
                      style: TextStyle(fontSize: 13, color: vorn),
                    ),
                ],
              ),
              Wrap(
                spacing: 18,
                children: [
                  if (w?.leistungW != null)
                    _Wert('${zahl(w!.leistungW)} W', vorn),
                  if (w?.stromA != null)
                    _Wert('${zahl(w!.stromA, dez: 2)} A', vorn),
                  if (w?.ladestandProzent != null)
                    _Wert('${w!.ladestandProzent} %', vorn),
                ],
              ),
              if (kurve.length >= 2) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  width: double.infinity,
                  child: CustomPaint(painter: _Funke(kurve, vorn)),
                ),
              ],
              if (aufTippen != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Antippen für das Ladedashboard',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: vorn.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ],
          ),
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
      Text(text, style: TextStyle(fontSize: 15, color: farbe));
}

/// Kleine Verlaufslinie ohne Achsen.
class _Funke extends CustomPainter {
  final List<double> werte;
  final Color farbe;
  _Funke(this.werte, this.farbe);

  @override
  void paint(Canvas canvas, Size size) {
    final lo = werte.reduce(math.min);
    final hi = math.max(werte.reduce(math.max), lo + 1);
    final pfad = Path();
    for (var i = 0; i < werte.length; i++) {
      final x = i / (werte.length - 1) * size.width;
      final y =
          size.height - (werte[i] - lo) / (hi - lo) * (size.height - 4) - 2;
      i == 0 ? pfad.moveTo(x, y) : pfad.lineTo(x, y);
    }
    canvas.drawPath(
      pfad,
      Paint()
        ..color = farbe
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Funke alt) => alt.werte != werte || alt.farbe != farbe;
}

class _Einrichtung extends StatelessWidget {
  final VoidCallback aufStarten;
  const _Einrichtung({required this.aufStarten});

  @override
  Widget build(BuildContext context) => _Hinweiskarte(
    symbol: Icons.play_circle_outline,
    titel: 'Aufzeichnung ist aus',
    text:
        'Die App zeichnet Ladungen und auf Wunsch den Leerlauf im Hintergrund '
        'auf. Dafür braucht sie eine Benachrichtigung, solange sie läuft.',
    knopf: 'Aufzeichnung starten',
    aufKnopf: aufStarten,
  );
}

class _Hinweiskarte extends StatelessWidget {
  final IconData symbol;
  final String titel;
  final String text;
  final String? knopf;
  final VoidCallback? aufKnopf;

  const _Hinweiskarte({
    required this.symbol,
    required this.titel,
    required this.text,
    this.knopf,
    this.aufKnopf,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: s.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(symbol, color: s.onSecondaryContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      titel,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: s.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                text,
                style: TextStyle(color: s.onSecondaryContainer, height: 1.4),
              ),
              if (knopf != null) ...[
                const SizedBox(height: 12),
                FilledButton(onPressed: aufKnopf, child: Text(knopf!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
