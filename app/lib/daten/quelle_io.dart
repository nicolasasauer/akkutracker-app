import 'dart:io';

import 'quelle.dart';

/// Datenquelle fuer Desktop-Plattformen: ein ganz normaler Ordner im
/// Dateisystem.
///
/// Damit laeuft die App unter Windows gegen den Projektordner mit den CSVs —
/// der schnelle Entwicklungs- und Pruefweg, ohne aufs Handy zu deployen.
class DateisystemQuelle implements Datenquelle {
  final String pfad;

  const DateisystemQuelle(this.pfad);

  @override
  String get kennung => pfad;

  @override
  String get anzeigename => pfad;

  @override
  Future<List<Dateieintrag>> dateien() async {
    final ordner = Directory(pfad);
    if (!ordner.existsSync()) {
      throw OrdnerNichtVerfuegbar(pfad);
    }
    final eintraege = <Dateieintrag>[];
    await for (final datei in ordner.list()) {
      if (datei is! File) continue;
      final name = datei.uri.pathSegments.last;
      if (!istLogdatei(name)) continue;
      final info = await datei.stat();
      eintraege.add(
        Dateieintrag(
          name: name,
          groesse: info.size,
          geaendertMs: info.modified.millisecondsSinceEpoch,
          kennung: datei.path,
        ),
      );
    }
    return eintraege;
  }

  @override
  Future<String> lies(Dateieintrag eintrag) =>
      File(eintrag.kennung).readAsString();
}

/// Der gemerkte Ordner ist nicht mehr erreichbar (verschoben, geloescht oder
/// die Freigabe wurde entzogen).
class OrdnerNichtVerfuegbar implements Exception {
  final String ordner;
  const OrdnerNichtVerfuegbar(this.ordner);

  @override
  String toString() => 'Ordner nicht mehr erreichbar: $ordner';
}
