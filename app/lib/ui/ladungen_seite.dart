import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../daten/lader.dart';
import '../logging/dienst.dart';
import '../model/messpunkt.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'format.dart';
import 'gestaltung.dart';

/// Alle Ladungen, neueste zuerst, nach Tagen gruppiert.
///
/// Langdruck ordnet eine Ladung einem anderen Ladegeraet zu — das ging mit
/// CSV nicht, weil das Ladegeraet im Dateinamen steckte.
class LadungenSeite extends StatefulWidget {
  final Widget? aktionen;
  const LadungenSeite({super.key, this.aktionen});

  @override
  State<LadungenSeite> createState() => _LadungenSeiteState();
}

class _LadungenSeiteState extends State<LadungenSeite> {
  int? _filter;
  bool _exportiert = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.von(context);
    final daten = scope.daten;
    return ListenableBuilder(
      listenable: Listenable.merge([daten, scope.live]),
      builder: (context, _) {
        final laufend = scope.live.zustand.ladungId;
        final alle = [
          for (final l in daten.bestand.ladungen)
            if (l.punkte.isNotEmpty && (_filter == null || l.typ == _filter)) l,
        ]..sort((a, b) => b.punkte.first.zeit.compareTo(a.punkte.first.zeit));

        final eintraege = <Widget>[];
        String? letzterTag;
        for (final l in alle) {
          final tag = _tagName(l.punkte.first.zeit);
          if (tag != letzterTag) {
            eintraege.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
                child: Text(
                  tag,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
            letzterTag = tag;
          }
          eintraege.add(
            _Zeile(
              ladung: l,
              name: daten.name(l.typ),
              laeuft: l.id != null && l.id == laufend,
              aufTippen: () => ladungOeffnen(context, daten, roh: l),
              aufLangdruck: l.id == null
                  ? null
                  : () => _aktionen(context, daten, l, l.id == laufend),
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Ladungen'),
            actions: [?widget.aktionen],
          ),
          floatingActionButton: Dienst.verfuegbar && alle.isNotEmpty
              ? FloatingActionButton.extended(
                  onPressed: () => _exportieren(context),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('CSV exportieren'),
                )
              : null,
          body: alle.isEmpty && _filter == null
              ? const LeerHinweis(
                  symbol: Icons.battery_charging_full,
                  titel: 'Noch keine Ladung',
                  text:
                      'Steck das Handy an — die Ladung erscheint hier, sobald '
                      'sie aufgezeichnet wird.',
                )
              : RefreshIndicator(
                  onRefresh: () => daten.aktualisieren(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                    children: [
                      _Filter(
                        typen: daten.typen,
                        gewaehlt: _filter,
                        name: daten.name,
                        aufWahl: (t) => setState(() => _filter = t),
                      ),
                      ...eintraege,
                      if (!_exportiert && Dienst.verfuegbar)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            'Die Daten liegen in der App. Bei einer '
                            'Deinstallation sind sie weg — ein CSV-Export ist '
                            'die Sicherung und der Weg zur PC-Auswertung.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Future<void> _exportieren(BuildContext context) async {
    final bote = ScaffoldMessenger.of(context);
    final quelle = await Lader.ordnerWaehlen();
    if (quelle == null) return;
    bote.showSnackBar(const SnackBar(content: Text('Exportiere …')));
    final antwort = await Dienst.exportieren(quelle.kennung);
    bote.hideCurrentSnackBar();
    final fehler = antwort['fehler'];
    if (fehler != null) {
      bote.showSnackBar(
        SnackBar(content: Text('Export fehlgeschlagen: $fehler')),
      );
      return;
    }
    setState(() => _exportiert = true);
    bote.showSnackBar(
      SnackBar(
        content: Text(
          '${antwort['dateien']} Dateien mit ${ganzzahl((antwort['zeilen'] as num).toInt())} '
          'Zeilen in „${antwort['ordner']}"',
        ),
      ),
    );
  }

  Future<void> _aktionen(
    BuildContext context,
    AppDaten daten,
    Session ladung,
    bool laeuft,
  ) async {
    final aktion = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Ladegerät ändern',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final typ in daten.typen)
              ListTile(
                leading: Farbpunkt(
                  ladeartFarbe(typ, Theme.of(context).brightness),
                  groesse: 12,
                ),
                title: Text(daten.name(typ)),
                trailing: typ == ladung.typ ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, typ),
              ),
            if (!laeuft) ...[
              const Divider(),
              ListTile(
                leading: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: const Text('Ladung löschen'),
                onTap: () => Navigator.pop(context, 'loeschen'),
              ),
            ],
          ],
        ),
      ),
    );
    if (!context.mounted || aktion == null) return;
    if (aktion is int && aktion != ladung.typ) {
      await daten.ladungUmbuchen(ladung.id!, aktion);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ladung zu ${daten.name(aktion)} verschoben')),
        );
      }
    } else if (aktion == 'loeschen') {
      final ja = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ladung löschen?'),
          content: Text(
            '${ladung.punkte.length} Messpunkte vom '
            '${datumZeit(ladung.punkte.first.zeit)} werden endgültig '
            'gelöscht.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Löschen'),
            ),
          ],
        ),
      );
      if (ja == true) await daten.ladungLoeschen(ladung.id!);
    }
  }

  static String _tagName(DateTime z) {
    final heute = DateTime.now();
    final tag = DateTime(z.year, z.month, z.day);
    final diff = DateTime(
      heute.year,
      heute.month,
      heute.day,
    ).difference(tag).inDays;
    if (diff == 0) return 'Heute';
    if (diff == 1) return 'Gestern';
    return datum(z);
  }
}

class _Filter extends StatelessWidget {
  final List<int> typen;
  final int? gewaehlt;
  final String Function(int) name;
  final ValueChanged<int?> aufWahl;

  const _Filter({
    required this.typen,
    required this.gewaehlt,
    required this.name,
    required this.aufWahl,
  });

  @override
  Widget build(BuildContext context) {
    final hell = Theme.of(context).brightness;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('Alle'),
            selected: gewaehlt == null,
            onSelected: (_) => aufWahl(null),
          ),
          for (final typ in typen) ...[
            const SizedBox(width: 6),
            ChoiceChip(
              avatar: Farbpunkt(ladeartFarbe(typ, hell)),
              label: Text(name(typ)),
              selected: gewaehlt == typ,
              onSelected: (_) => aufWahl(gewaehlt == typ ? null : typ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Zeile extends StatelessWidget {
  final Session ladung;
  final String name;
  final bool laeuft;
  final VoidCallback aufTippen;
  final VoidCallback? aufLangdruck;

  const _Zeile({
    required this.ladung,
    required this.name,
    required this.laeuft,
    required this.aufTippen,
    required this.aufLangdruck,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final p = ladung.punkte;
    final beginn = p.first.zeit;
    final minuten = p.last.zeit.difference(beginn).inMinutes;
    final maxT = p.map((x) => x.temp).reduce(math.max);
    final dT = maxT - p.first.temp;
    final warm = maxT >= 40;
    String zwei(int n) => n.toString().padLeft(2, '0');

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: s.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: aufTippen,
          onLongPress: aufLangdruck,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                Farbpunkt(
                  ladeartFarbe(ladung.typ, Theme.of(context).brightness),
                  groesse: 11,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${zwei(beginn.hour)}:${zwei(beginn.minute)} · '
                        '$minuten min${laeuft ? ' · läuft' : ''}',
                        style: const TextStyle(fontSize: 14),
                      ),
                      Text(
                        '$name · ${p.first.soc.round()} → ${p.last.soc.round()} %',
                        style: TextStyle(
                          fontSize: 12,
                          color: s.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${zahl(maxT)} °C',
                      style: TextStyle(
                        fontSize: 14,
                        color: warm ? waermeFarbe(context) : null,
                      ),
                    ),
                    Text(
                      'ΔT ${zahl(dT)}',
                      style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
