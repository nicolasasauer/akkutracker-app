import 'package:flutter/material.dart';

import '../daten/lader.dart';
import '../logging/dienst.dart';
import '../model/ladeart.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'entwickler.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'jetzt_seite.dart';
import 'nennkapazitaet_dialog.dart';

/// Alles, was man einmal einstellt und dann in Ruhe laesst.
///
/// Loest die fruehere Aufzeichnungsseite ab, die Bedienung (Ladegeraet
/// waehlen) und Einstellungen mischte. Das Waehlen steht jetzt auf „Jetzt",
/// hier bleibt das Einrichten.
class EinstellungenSeite extends StatefulWidget {
  final Darstellung darstellung;
  const EinstellungenSeite({super.key, required this.darstellung});

  @override
  State<EinstellungenSeite> createState() => _EinstellungenSeiteState();
}

class _EinstellungenSeiteState extends State<EinstellungenSeite> {
  bool _akkuOptimierungAus = true;
  Map<String, Object?> _diagnose = const {};
  bool _entwickler = false;
  double? _schwelle;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    final entwickler = await entwicklermodusAn();
    if (!Dienst.verfuegbar) {
      if (mounted) setState(() => _entwickler = entwickler);
      return;
    }
    final aus = await Dienst.akkuOptimierungAus();
    final diagnose = await Dienst.diagnose();
    if (!mounted) return;
    setState(() {
      _akkuOptimierungAus = aus;
      _diagnose = diagnose;
      _entwickler = entwickler;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.von(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        scope.daten,
        scope.live,
        widget.darstellung,
      ]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Einstellungen')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            if (Dienst.verfuegbar) ...[
              _aufzeichnung(scope.live),
              _ladegeraete(scope.daten),
              _meldungen(scope.live),
            ],
            _akku(scope.daten),
            _darstellung(),
            if (Dienst.verfuegbar) ...[
              _datenBereich(scope.daten),
              _zuverlaessigkeit(),
            ],
            const SizedBox(height: 8),
            UeberKarte(
              diagnose: _diagnose,
              entwicklerAn: _entwickler,
              aufEntwicklerGeaendert: (an) => setState(() => _entwickler = an),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gruppe(String titel, List<Widget> kinder, {String? fuss}) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Text(
              titel,
              style: TextStyle(
                color: s.primary,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          Card(child: Column(children: kinder)),
          if (fuss != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Text(
                fuss,
                style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  // -- Aufzeichnung ---------------------------------------------------------

  Widget _aufzeichnung(LiveDaten live) {
    final e = live.einstellungen;
    final laeuft = live.zustand.laeuft;
    return _gruppe('Aufzeichnung', [
      SwitchListTile(
        title: const Text('Aufzeichnung läuft'),
        subtitle: Text(
          laeuft
              ? 'Mit Dauerbenachrichtigung, auch nach einem Neustart'
              : 'Ausgeschaltet',
        ),
        value: laeuft,
        onChanged: (an) async {
          if (an) {
            if (!await Dienst.benachrichtigungenErlauben()) return;
            await Dienst.starten();
          } else {
            await Dienst.stoppen();
          }
        },
      ),
      SwitchListTile(
        title: const Text('Ladungen'),
        subtitle: const Text('Alle 30 Sekunden, solange das Handy lädt'),
        value: e.laden,
        onChanged: (an) => live.einstellungSetzen('laden', an),
      ),
      SwitchListTile(
        title: const Text('Leerlauf'),
        subtitle: const Text(
          'Temperatur auch ohne Ladegerät — bei Änderung, spätestens alle '
          '5 Minuten',
        ),
        value: e.ruhe,
        onChanged: (an) => live.einstellungSetzen('ruhe', an),
      ),
      SwitchListTile(
        title: const Text('Ladeort'),
        subtitle: const Text(
          'Nur während einer Ladung, für die Orte-Auswertung',
        ),
        value: e.standort,
        onChanged: (an) async {
          if (an && !await Dienst.standortAnfragen()) return;
          await live.einstellungSetzen('standort', an);
        },
      ),
    ]);
  }

  // -- Ladegeraete ------------------------------------------------------------

  Widget _ladegeraete(AppDaten daten) {
    final hell = Theme.of(context).brightness;
    return _gruppe(
      'Ladegeräte',
      [
        for (final typ in daten.typen)
          ListTile(
            leading: Farbpunkt(ladeartFarbe(typ, hell), groesse: 12),
            title: Text(daten.name(typ)),
            subtitle: Text('Nummer $typ'),
            trailing: PopupMenuButton<String>(
              onSelected: (a) => _ladegeraetAktion(daten, typ, a),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'umbenennen', child: Text('Umbenennen')),
                PopupMenuItem(value: 'entfernen', child: Text('Entfernen')),
              ],
            ),
            onTap: () => _ladegeraetAktion(daten, typ, 'umbenennen'),
          ),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('Ladegerät hinzufügen'),
          onTap: () async {
            final name = await namenErfragen(
              context,
              titel: 'Ladegerät hinzufügen',
            );
            if (name != null) {
              await daten.ladegeraetSetzen(
                naechsteFreieNummer(daten.typen),
                name,
              );
            }
          },
        ),
      ],
      fuss:
          'Die Nummer steht in exportierten Dateinamen '
          '(ChargingLog_<Nummer>_…) und bleibt, wie sie ist.',
    );
  }

  Future<void> _ladegeraetAktion(AppDaten daten, int typ, String aktion) async {
    final bote = ScaffoldMessenger.of(context);
    if (aktion == 'umbenennen') {
      final name = await namenErfragen(
        context,
        titel: 'Ladegerät umbenennen',
        vorschlag: daten.name(typ),
      );
      if (name != null) await daten.ladegeraetSetzen(typ, name);
    } else if (!await daten.ladegeraetEntfernen(typ)) {
      bote.showSnackBar(
        const SnackBar(
          content: Text(
            'Es gibt noch Ladungen mit diesem Gerät. Buche sie erst um '
            '(Langdruck in der Liste).',
          ),
        ),
      );
    }
  }

  // -- Meldungen ------------------------------------------------------------

  Widget _meldungen(LiveDaten live) {
    final e = live.einstellungen;
    final schwelle = _schwelle ?? e.warnschwelleC;
    return _gruppe('Meldungen', [
      SwitchListTile(
        title: const Text('Beim Anstecken nachfragen'),
        subtitle: const Text('„Lädt mit …? Stimmt das?" — ab zwei Ladegeräten'),
        value: e.nachfrage,
        onChanged: (an) => live.einstellungSetzen('nachfrage', an),
      ),
      SwitchListTile(
        title: const Text('Zusammenfassung nach dem Laden'),
        subtitle: const Text('Ladestand, Dauer, Höchsttemperatur'),
        value: e.abschluss,
        onChanged: (an) => live.einstellungSetzen('abschluss', an),
      ),
      SwitchListTile(
        title: const Text('Temperaturwarnung'),
        subtitle: Text('Ab ${zahl(schwelle, dez: 0)} °C'),
        value: e.warnung,
        onChanged: (an) => live.einstellungSetzen('warnung', an),
      ),
      if (e.warnung)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Slider(
            min: 35,
            max: 45,
            divisions: 10,
            value: schwelle.clamp(35, 45),
            label: '${zahl(schwelle, dez: 0)} °C',
            onChanged: (w) => setState(() => _schwelle = w),
            onChangeEnd: (w) async {
              await live.einstellungSetzen('warnschwelle', w);
              if (mounted) setState(() => _schwelle = null);
            },
          ),
        ),
    ]);
  }

  // -- Akku -----------------------------------------------------------------

  Widget _akku(AppDaten daten) {
    final mah = daten.nennkapazitaetMah;
    return _gruppe('Akku', [
      ListTile(
        leading: const Icon(Icons.battery_std_outlined),
        title: const Text('Nennkapazität'),
        subtitle: Text(
          mah == null
              ? 'Nicht eingetragen — nötig für den Gesundheitszustand'
              : '${ganzzahl(mah)} mAh',
        ),
        onTap: () => nennkapazitaetErfragen(context, daten),
      ),
    ]);
  }

  // -- Darstellung ----------------------------------------------------------

  Widget _darstellung() {
    final d = widget.darstellung;
    return _gruppe('Darstellung', [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('System')),
              ButtonSegment(value: ThemeMode.light, label: Text('Hell')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dunkel')),
            ],
            selected: {d.modus},
            onSelectionChanged: (a) => d.modusSetzen(a.first),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Row(
          children: [
            const Text('Akzentfarbe'),
            const Spacer(),
            for (final MapEntry(key: name, value: farbe)
                in akzentfarben.entries)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Tooltip(
                  message: name,
                  child: InkResponse(
                    onTap: () => d.akzentSetzen(name),
                    radius: 20,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: farbe,
                        shape: BoxShape.circle,
                        border: d.akzent == name
                            ? Border.all(
                                color: Theme.of(context).colorScheme.onSurface,
                                width: 2.5,
                              )
                            : null,
                      ),
                      child: d.akzent == name
                          ? const Icon(
                              Icons.check,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ]);
  }

  // -- Daten ----------------------------------------------------------------

  Widget _datenBereich(AppDaten daten) {
    return _gruppe(
      'Daten',
      [
        ListTile(
          leading: const Icon(Icons.file_download_outlined),
          title: const Text('Als CSV exportieren'),
          subtitle: const Text('Im bisherigen Format, für auswertung.py'),
          onTap: () => _exportieren(),
        ),
        ListTile(
          leading: const Icon(Icons.drive_folder_upload_outlined),
          title: const Text('CSV-Dateien importieren'),
          subtitle: const Text(
            'Ersetzt einen früheren Import; übernimmt nur, was vor der ersten '
            'eigenen Aufzeichnung liegt',
          ),
          onTap: () => _importieren(daten),
        ),
        ListTile(
          leading: const Icon(Icons.storage_outlined),
          title: const Text('Gespeichert'),
          subtitle: Text(
            '${ganzzahl(daten.bestand.ladungen.length)} Ladungen · '
            '${ganzzahl(daten.bestand.punkte)} Messpunkte',
          ),
        ),
      ],
      fuss:
          'Die Daten liegen in der App. Wird sie deinstalliert, sind sie weg '
          '— exportiere regelmäßig.',
    );
  }

  Future<void> _exportieren() async {
    final bote = ScaffoldMessenger.of(context);
    final quelle = await Lader.ordnerWaehlen();
    if (quelle == null) return;
    bote.showSnackBar(const SnackBar(content: Text('Exportiere …')));
    final a = await Dienst.exportieren(quelle.kennung);
    bote.hideCurrentSnackBar();
    bote.showSnackBar(
      SnackBar(
        content: Text(
          a['fehler'] != null
              ? 'Export fehlgeschlagen: ${a['fehler']}'
              : '${a['dateien']} Dateien in „${a['ordner']}"',
        ),
      ),
    );
  }

  Future<void> _importieren(AppDaten daten) async {
    final bote = ScaffoldMessenger.of(context);
    final quelle = await Lader.ordnerWaehlen();
    if (quelle == null) return;
    bote.showSnackBar(const SnackBar(content: Text('Importiere …')));
    try {
      final e = await daten.importieren(await Lader.lesen(quelle));
      bote.hideCurrentSnackBar();
      bote.showSnackBar(
        SnackBar(
          content: Text(
            '${ganzzahl(e.ladungen)} Ladungen, ${ganzzahl(e.punkte)} Messpunkte '
            'übernommen',
          ),
        ),
      );
    } catch (f) {
      bote.hideCurrentSnackBar();
      bote.showSnackBar(SnackBar(content: Text('Import fehlgeschlagen: $f')));
    }
  }

  // -- Zuverlaessigkeit -----------------------------------------------------

  Widget _zuverlaessigkeit() {
    return _gruppe('Zuverlässigkeit', [
      ListTile(
        leading: Icon(
          _akkuOptimierungAus
              ? Icons.check_circle_outline
              : Icons.warning_amber,
          color: _akkuOptimierungAus ? null : waermeFarbe(context),
        ),
        title: const Text('Akkuoptimierung'),
        subtitle: Text(
          _akkuOptimierungAus
              ? 'Ausgeschaltet — Android lässt die Aufzeichnung laufen'
              : 'Eingeschaltet — Android kann die Aufzeichnung beenden',
        ),
        onTap: _akkuOptimierungAus
            ? null
            : () async {
                await Dienst.akkuOptimierungAnfragen();
                await _laden();
              },
      ),
      ListTile(
        leading: const Icon(Icons.settings_applications_outlined),
        title: const Text('App-Einstellungen von Android'),
        subtitle: const Text('Auf Samsung-Geräten: „Apps im Ruhemodus" prüfen'),
        onTap: Dienst.appEinstellungen,
      ),
    ]);
  }
}
