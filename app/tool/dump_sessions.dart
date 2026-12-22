// Debug-Hilfe: dumpt die gueltigen Sessions der Dart-Pipeline zum Vergleich
// mit der Python-Auswertung. Aufruf aus dem Ordner app/:
//   dart run tool/dump_sessions.dart <ausgabedatei>
import 'dart:io';

import 'package:akku_auswertung/analyse/auswerten.dart';

String _zeit(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:'
    '${d.minute.toString().padLeft(2, '0')}:'
    '${d.second.toString().padLeft(2, '0')}';

void main(List<String> args) {
  final dateien = <String, String>{};
  for (final datei in Directory('..').listSync().whereType<File>()) {
    final name = datei.uri.pathSegments.last;
    if (name.startsWith('ChargingLog_') && name.endsWith('.csv')) {
      dateien[name] = datei.readAsStringSync();
    }
  }
  final ergebnis = auswerten(dateien);
  final zeilen = [
    for (final k in ergebnis.auswertung.kennzahlen)
      '${k.typ};${_zeit(k.start)};${k.dauerMin.toStringAsFixed(3)};${k.nSamples}',
  ]..sort();
  File(args.first).writeAsStringSync(zeilen.join('\n'));
  stdout.writeln('${zeilen.length} Sessions geschrieben');
}
