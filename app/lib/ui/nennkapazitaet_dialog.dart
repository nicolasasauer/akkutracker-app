import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../zustand/app_daten.dart';

/// Vom Handy bis zum grossen Tablet; ausserhalb ist es ein Tippfehler.
const nennkapazitaetMin = 500;
const nennkapazitaetMax = 30000;

/// Fragt die Nennkapazitaet ab und speichert sie. Ein leeres Feld entfernt sie.
Future<void> nennkapazitaetErfragen(
  BuildContext context,
  AppDaten daten,
) async {
  // Als Record, damit "Abbrechen" (null) und "leer" unterscheidbar bleiben.
  final antwort = await showDialog<({int? mah})>(
    context: context,
    builder: (_) => _NennkapazitaetDialog(bisher: daten.nennkapazitaetMah),
  );
  if (antwort != null) await daten.nennkapazitaetSetzen(antwort.mah);
}

class _NennkapazitaetDialog extends StatefulWidget {
  final int? bisher;
  const _NennkapazitaetDialog({required this.bisher});

  @override
  State<_NennkapazitaetDialog> createState() => _NennkapazitaetDialogState();
}

class _NennkapazitaetDialogState extends State<_NennkapazitaetDialog> {
  late final _feld = TextEditingController(
    text: widget.bisher?.toString() ?? '',
  );
  String? _fehler;

  @override
  void dispose() {
    _feld.dispose();
    super.dispose();
  }

  void _speichern() {
    final text = _feld.text;
    final mah = int.tryParse(text);
    if (text.isNotEmpty &&
        (mah == null || mah < nennkapazitaetMin || mah > nennkapazitaetMax)) {
      setState(() => _fehler = 'Zwischen 500 und 30.000 mAh');
      return;
    }
    Navigator.pop(context, (mah: mah));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nennkapazität'),
    content: TextField(
      controller: _feld,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: 'Laut Hersteller',
        suffixText: 'mAh',
        helperText: 'Steht im Datenblatt. Leer lassen zum Entfernen.',
        helperMaxLines: 2,
        errorText: _fehler,
      ),
      onSubmitted: (_) => _speichern(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _speichern, child: const Text('Speichern')),
    ],
  );
}
