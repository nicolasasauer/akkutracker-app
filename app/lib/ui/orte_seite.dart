import 'package:flutter/material.dart';

import '../analyse/standort_clustering.dart';
import '../daten/lader.dart';
import '../model/ladeart.dart';
import 'format.dart';
import 'gestaltung.dart';

/// Liste der aus Ladeort-Fixen gebildeten Orte, mit der Möglichkeit, ihnen
/// einen Namen zu geben.
///
/// Bewusst noch keine Karte — das ist Phase 2. Diese Seite ist der erste
/// Blick auf die Cluster-Bildung: Erst pruefen, ob die Orte plausibel sind,
/// bevor irgendetwas visualisiert wird, das sich schwerer nachvollziehen
/// laesst als eine Liste mit Zahlen.
class OrteSeite extends StatefulWidget {
  final List<Ladeort> orte;

  /// Fuer die Anzeige der haeufigsten Ladeart je Ort — dieselben Namen wie
  /// auf der Aufzeichnungsseite, nicht nur die rohe Nummer.
  final Map<int, String> eigeneNamen;

  /// Ohne eigene Seite, als Bereich der Auswertung.
  final bool eingebettet;

  const OrteSeite({
    super.key,
    required this.orte,
    this.eigeneNamen = const {},
    this.eingebettet = false,
  });

  @override
  State<OrteSeite> createState() => _OrteSeiteState();
}

class _OrteSeiteState extends State<OrteSeite> {
  Map<String, String> _namen = {};
  bool _geladen = false;

  @override
  void initState() {
    super.initState();
    _namenLaden();
  }

  Future<void> _namenLaden() async {
    final namen = await Lader.gemerkteOrtsnamen();
    if (!mounted) return;
    setState(() {
      _namen = namen;
      _geladen = true;
    });
  }

  String _anzeigename(Ladeort ort) =>
      _namen[ort.schluessel] ?? 'Unbenannter Ort';

  Future<void> _umbenennen(Ladeort ort) async {
    final feld = TextEditingController(text: _namen[ort.schluessel] ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (dialogKontext) => AlertDialog(
        title: const Text('Ort benennen'),
        content: TextField(
          controller: feld,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'Zum Beispiel „Zuhause" oder „Büro"',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (wert) => Navigator.pop(dialogKontext, wert),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogKontext),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogKontext, feld.text),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;

    final neu = {..._namen, ort.schluessel: name.trim()};
    await Lader.ortsnamenSpeichern(neu);
    if (mounted) setState(() => _namen = neu);
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    // Am haeufigsten besuchte Orte zuerst — das sind die interessanten, ein
    // Ort mit einem einzigen Fix ist meist noch nicht mehr als Rauschen.
    final sortiert = [...widget.orte]
      ..sort((a, b) => b.anzahlFixe.compareTo(a.anzahlFixe));

    final inhalt = !_geladen
        ? const Center(child: CircularProgressIndicator())
        : sortiert.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Noch keine Ladeorte aufgezeichnet. Schalte „Ladeort '
              'aufzeichnen" in den Einstellungen ein — der erste Ort '
              'erscheint hier nach der nächsten Ladung.',
              textAlign: TextAlign.center,
              style: TextStyle(color: f.gedaempft, height: 1.4),
            ),
          )
        : ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: sortiert.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final ort = sortiert[index];
              final ladeart = ort.haeufigsteLadeart;
              final ladeartName = ladeart > 0
                  ? ladeartFuer(ladeart, eigeneNamen: widget.eigeneNamen).name
                  : null;

              return Card(
                child: ListTile(
                  onTap: () => _umbenennen(ort),
                  title: Text(
                    _anzeigename(ort),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: f.tinte,
                    ),
                  ),
                  subtitle: Text(
                    '${ort.anzahlFixe} ${ort.anzahlFixe == 1 ? 'Fix' : 'Fixe'} '
                    '· Radius ${zahl(ort.radiusM, dez: 0)} m'
                    '${ladeartName != null ? ' · meist $ladeartName' : ''}',
                    style: TextStyle(color: f.gedaempft, fontSize: 12.5),
                  ),
                  trailing: Icon(
                    Icons.edit_outlined,
                    color: f.gedaempft,
                    size: 18,
                  ),
                ),
              );
            },
          );
    return widget.eingebettet
        ? inhalt
        : Scaffold(
            appBar: AppBar(title: const Text('Ladeorte')),
            body: inhalt,
          );
  }
}
