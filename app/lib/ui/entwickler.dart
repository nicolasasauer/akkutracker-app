/// Versions- und Entwicklerbereich.
///
/// Der Entwicklermodus verbirgt sich hinter sieben Tipps auf die
/// Versionsnummer — die uebliche Geste, und niemand stolpert versehentlich
/// hinein. Was dahinter liegt, dient einem einzigen Zweck: eine Frage nach
/// einem Fehlverhalten beantwortbar zu machen, ohne dass jemand Dateien
/// heraussuchen und Screenshots schicken muss.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../daten/lader.dart';
import '../daten/quelle_saf.dart';
import '../logging/dienst.dart';
import 'gestaltung.dart';

const _schluesselEntwickler = 'entwicklermodus';

/// Ist der Entwicklermodus eingeschaltet?
Future<bool> entwicklermodusAn() async {
  final einstellungen = await SharedPreferences.getInstance();
  return einstellungen.getBool(_schluesselEntwickler) ?? false;
}

Future<void> entwicklermodusSetzen(bool an) async {
  final einstellungen = await SharedPreferences.getInstance();
  await einstellungen.setBool(_schluesselEntwickler, an);
}

/// Wie viele Tipps den Entwicklermodus oeffnen.
const _noetigeTipps = 7;

/// Zeigt Version und Build — und oeffnet nach sieben Tipps den
/// Entwicklerbereich.
class UeberKarte extends StatefulWidget {
  /// Zustandsbericht der nativen Seite; liefert auch die Versionsangaben.
  final Map<String, Object?> diagnose;

  final bool entwicklerAn;
  final ValueChanged<bool> aufEntwicklerGeaendert;

  const UeberKarte({
    super.key,
    required this.diagnose,
    required this.entwicklerAn,
    required this.aufEntwicklerGeaendert,
  });

  @override
  State<UeberKarte> createState() => _UeberKarteState();
}

class _UeberKarteState extends State<UeberKarte> {
  int _tipps = 0;
  Timer? _ruecksetzer;

  @override
  void dispose() {
    _ruecksetzer?.cancel();
    super.dispose();
  }

  String get _version {
    final name = widget.diagnose['versionName'] ?? '?';
    final code = widget.diagnose['versionCode'] ?? '?';
    return 'Version $name (Build $code)';
  }

  void _getippt() {
    if (widget.entwicklerAn) {
      _entwicklerOeffnen();
      return;
    }
    setState(() => _tipps++);
    // Nach einer Pause faengt die Zaehlung von vorn an — sonst summierten
    // sich zufaellige Tipps ueber Minuten hinweg.
    _ruecksetzer?.cancel();
    _ruecksetzer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _tipps = 0);
    });

    if (_tipps >= _noetigeTipps) {
      _ruecksetzer?.cancel();
      setState(() => _tipps = 0);
      widget.aufEntwicklerGeaendert(true);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Entwicklerbereich ist jetzt sichtbar.'),
          ),
        );
    }
  }

  /// Rueckmeldung kurz vor dem Ziel — **in** der Karte, nicht darueber.
  ///
  /// Als SnackBar legte sie sich ueber genau die Zeile, auf die getippt wird,
  /// und schluckte die restlichen Tipps.
  String? get _countdown {
    final rest = _noetigeTipps - _tipps;
    if (_tipps == 0 || rest > 3 || rest <= 0) return null;
    return 'Noch $rest Mal tippen';
  }

  void _entwicklerOeffnen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntwicklerSeite(
          aufAusschalten: () {
            widget.aufEntwicklerGeaendert(false);
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(
              'Akku-Ladeauswertung',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            subtitle: Text(
              _countdown ?? _version,
              style: TextStyle(
                fontSize: 12.5,
                color: _countdown == null
                    ? f.tinteZweit
                    : Theme.of(context).colorScheme.primary,
              ),
            ),
            onTap: _getippt,
          ),
          if (widget.entwicklerAn)
            ListTile(
              leading: Icon(Icons.build_outlined, color: f.tinteZweit),
              title: Text(
                'Entwicklerbereich',
                style: TextStyle(fontSize: 14, color: f.tinte),
              ),
              trailing: Icon(Icons.chevron_right, color: f.gedaempft),
              onTap: _entwicklerOeffnen,
            ),
        ],
      ),
    );
  }
}

/// Diagnosebericht und Ereignisprotokoll, beides kopierbar.
class EntwicklerSeite extends StatefulWidget {
  final VoidCallback aufAusschalten;

  const EntwicklerSeite({super.key, required this.aufAusschalten});

  @override
  State<EntwicklerSeite> createState() => _EntwicklerSeiteState();
}

class _EntwicklerSeiteState extends State<EntwicklerSeite> {
  Map<String, Object?> _diagnose = const {};
  List<String> _ereignisse = const [];
  bool _laedt = true;

  @override
  void initState() {
    super.initState();
    _holen();
  }

  Future<void> _holen() async {
    final diagnose = await Dienst.diagnose();
    final ereignisse = await Dienst.ereignisse();
    if (!mounted) return;
    setState(() {
      _diagnose = diagnose;
      _ereignisse = ereignisse;
      _laedt = false;
    });
  }

  /// Baut den Bericht, den man in eine Nachricht einfügen kann.
  ///
  /// Bewusst als Klartext und nicht als JSON: Er wird gelesen, nicht
  /// verarbeitet.
  String _bericht() {
    final zeilen = <String>[
      'Akku-Ladeauswertung — Diagnosebericht',
      'erstellt: ${DateTime.now().toIso8601String().substring(0, 19)}',
      '',
      'App        ${_diagnose['paket']}',
      'Version    ${_diagnose['versionName']} (Build ${_diagnose['versionCode']})',
      'Gerät      ${_diagnose['hersteller']} ${_diagnose['modell']}',
      'Android    ${_diagnose['android']} (SDK ${_diagnose['sdk']})',
      'Akkuopt.   ${_diagnose['akkuoptimierungAus'] == true ? 'ausgenommen' : 'NICHT ausgenommen'}',
      '',
      'Stromeinheit       ${_diagnose['stromEinheit']}',
      'größter Rohwert    ${_diagnose['stromMaxRoh']}',
      '',
      'Einstellungen:',
    ];

    final einstellungen = _diagnose['einstellungen'];
    if (einstellungen is Map) {
      final schluessel = einstellungen.keys.map((k) => k.toString()).toList()
        ..sort();
      for (final k in schluessel) {
        zeilen.add('  ${k.padRight(22)} ${einstellungen[k]}');
      }
    }
    return zeilen.join('\n');
  }

  String _protokoll() => _ereignisse.isEmpty
      ? '(keine Ereignisse — der Dienst wurde seither neu gestartet)'
      : _ereignisse.join('\n');

  Future<void> _kopieren(String text, String was) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$was kopiert')));
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Entwicklerbereich'),
        actions: [
          IconButton(
            tooltip: 'Neu einlesen',
            icon: const Icon(Icons.refresh),
            onPressed: _holen,
          ),
        ],
      ),
      body: _laedt
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
              children: [
                _Hinweis(
                  text:
                      'Der Bericht enthält keine Messdaten — nur Versionen, '
                      'Geräteangaben und Einstellungen. Das Protokoll führt '
                      'die letzten Ereignisse des Dienstes und liegt nur im '
                      'Speicher.',
                ),
                const SizedBox(height: 12),
                _Block(
                  titel: 'Diagnosebericht',
                  text: _bericht(),
                  aufKopieren: () => _kopieren(_bericht(), 'Bericht'),
                ),
                const SizedBox(height: 12),
                _Block(
                  titel: 'Ereignisse (${_ereignisse.length})',
                  text: _protokoll(),
                  aufKopieren: () => _kopieren(_protokoll(), 'Protokoll'),
                  umgekehrt: true,
                ),
                const SizedBox(height: 20),
                const _Reparaturkarte(),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: widget.aufAusschalten,
                  icon: const Icon(Icons.visibility_off_outlined),
                  label: const Text('Entwicklerbereich ausblenden'),
                ),
                const SizedBox(height: 8),
                Text(
                  'Wieder sichtbar mit sieben Tipps auf die Versionsnummer.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: f.gedaempft),
                ),
              ],
            ),
    );
  }
}

/// Ein Textblock mit Kopierknopf.
class _Block extends StatelessWidget {
  final String titel;
  final String text;
  final VoidCallback aufKopieren;

  /// Neueste Zeile zuerst — sinnvoll fuer das Protokoll.
  final bool umgekehrt;

  const _Block({
    required this.titel,
    required this.text,
    required this.aufKopieren,
    this.umgekehrt = false,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final zeilen = text.split('\n');
    final anzeige = (umgekehrt ? zeilen.reversed : zeilen).join('\n');

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    titel,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: f.tinte,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Kopieren',
                  icon: const Icon(Icons.copy_all_outlined, size: 20),
                  color: f.tinteZweit,
                  onPressed: aufKopieren,
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Feste Hoehe mit eigenem Rollbereich: Das Protokoll kann
            // hunderte Zeilen haben und wuerde die Seite sonst sprengen.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: SelectableText(
                  anzeige,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: f.tinteZweit,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hinweis extends StatelessWidget {
  final String text;

  const _Hinweis({required this.text});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Text(
      text,
      style: TextStyle(fontSize: 12.5, color: f.gedaempft, height: 1.45),
    );
  }
}

/// Prueft und repariert falsch skalierte Stromwerte in den Aufzeichnungen.
///
/// Die Karte gehoert in den Entwicklerbereich und nirgends sonst: Sie schreibt
/// in gemessene Daten, und dafuer muss man wissen, was man tut. Der Ablauf ist
/// deshalb dreistufig -- erst pruefen und den Befund lesen, dann reparieren,
/// und bei Bedarf zurueckholen.
class _Reparaturkarte extends StatefulWidget {
  const _Reparaturkarte();

  @override
  State<_Reparaturkarte> createState() => _ReparaturkarteState();
}

class _ReparaturkarteState extends State<_Reparaturkarte> {
  List<Map<String, Object?>> _zeilen = const [];
  String? _kopf;
  bool _laeuft = false;

  /// Erst nach einer Pruefung mit Befund darf repariert werden.
  bool get _reparierbar =>
      _zeilen.any((z) => z['zustand'] == 'wäre reparierbar');

  Future<void> _ausfuehren({
    bool schreiben = false,
    bool zurueck = false,
  }) async {
    setState(() => _laeuft = true);
    // Den Ordner holt die Karte selbst, statt sich auf die Einstellung des
    // Dienstes zu verlassen: Die ist erst gesetzt, wenn der einmal lief.
    final gemerkt = await Lader.gemerkterOrdner();
    if (gemerkt == null) {
      setState(() {
        _laeuft = false;
        _kopf =
            'Kein CSV-Ordner gewählt. Die Reparatur betrifft nur alte '
            'CSV-Dateien; neue Daten liegen in der Datenbank.';
      });
      return;
    }
    final antwort = await Dienst.stromReparieren(
      ordner: safBaumUri(gemerkt),
      schreiben: schreiben,
      zurueck: zurueck,
    );
    if (!mounted) return;

    final fehler = antwort['fehler'];
    if (fehler != null) {
      setState(() {
        _laeuft = false;
        _zeilen = const [];
        _kopf = fehler.toString();
      });
      return;
    }

    final roh = (antwort['dateien'] as List<Object?>? ?? const []);
    final zeilen = [
      for (final e in roh)
        {
          for (final p in (e as Map<Object?, Object?>).entries)
            p.key.toString(): p.value,
        },
    ];
    final betroffen = antwort['betroffen'] as int? ?? 0;
    final geschrieben = antwort['geschrieben'] as int? ?? 0;

    setState(() {
      _laeuft = false;
      _zeilen = zeilen;
      _kopf = switch (true) {
        _ when zurueck =>
          geschrieben == 0
              ? 'Nichts zurückzuholen.'
              : '$geschrieben Dateien aus dem Archiv zurückgeholt.',
        _ when zeilen.isEmpty => 'Keine Datei ist betroffen.',
        _ when schreiben =>
          '$geschrieben Dateien repariert. Die Originale liegen in '
              '„Archiv_vor_Stromreparatur".',
        _ =>
          '$betroffen Messpunkte in ${zeilen.length} Dateien sind '
              'betroffen.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Stromwerte reparieren',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ältere Aufzeichnungen können Stromwerte enthalten, die um den '
              'Faktor 1000 zu groß sind — sichtbar als Entladungen von −25 W '
              'mitten in einer Ladung. Die Prüfung ändert nichts; sie sagt '
              'nur, was betroffen wäre.',
              style: TextStyle(
                fontSize: 12.5,
                color: f.tinteZweit,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  onPressed: _laeuft ? null : () => _ausfuehren(),
                  child: const Text('Prüfen'),
                ),
                FilledButton(
                  onPressed: _laeuft || !_reparierbar
                      ? null
                      : () => _ausfuehren(schreiben: true),
                  child: const Text('Reparieren'),
                ),
                TextButton(
                  onPressed: _laeuft ? null : () => _ausfuehren(zurueck: true),
                  child: const Text('Aus Archiv zurückholen'),
                ),
              ],
            ),
            if (_laeuft)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (_kopf != null) ...[
              const SizedBox(height: 10),
              Text(
                _kopf!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: f.tinte,
                ),
              ),
            ],
            for (final zeile in _zeilen)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  [
                    zeile['name'],
                    if (zeile['betroffen'] != null)
                      '${zeile['betroffen']} '
                          '${zeile['betroffen'] == 1 ? 'Punkt' : 'Punkte'}',
                    zeile['zustand'],
                    if ((zeile['grund'] as String? ?? '').isNotEmpty)
                      zeile['grund'],
                  ].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: f.tinteZweit,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
