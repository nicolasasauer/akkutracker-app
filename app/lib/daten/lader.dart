import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'quelle.dart';
import 'quelle_io.dart';
import 'quelle_saf.dart';

/// Zugriff auf einen Ordner mit CSV-Dateien.
///
/// Auf Android ist das seit der Datenbank nur noch der Ordner fuer Import
/// und Export. Auf dem Desktop bleibt er die Datenquelle der Auswertung —
/// dort gibt es weder Dienst noch Datenbank.
class Lader {
  static const _schluesselOrdner = 'ordner_kennung';

  /// Kennung des zuletzt gewaehlten Ordners (Android: `content://`-URI).
  static Future<String?> gemerkterOrdner() async =>
      (await SharedPreferences.getInstance()).getString(_schluesselOrdner);

  /// Der gemerkte Ordner, sofern die Freigabe noch gilt.
  static Future<Datenquelle?> gespeicherteQuelle() async {
    final kennung = await gemerkterOrdner();
    if (kennung == null) {
      return Platform.isAndroid ? null : _desktopVorschlag();
    }
    if (Platform.isAndroid) return safGespeicherteQuelle(kennung);
    return Directory(kennung).existsSync() ? DateisystemQuelle(kennung) : null;
  }

  /// Oeffnet die Ordnerauswahl. `null`, wenn abgebrochen.
  static Future<Datenquelle?> ordnerWaehlen() async {
    final quelle = Platform.isAndroid
        ? await safOrdnerWaehlen()
        : _desktopVorschlag();
    if (quelle != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_schluesselOrdner, quelle.kennung);
    }
    return quelle;
  }

  /// Liest alle Logdateien des Ordners.
  static Future<Map<String, String>> lesen(Datenquelle quelle) async {
    final eintraege = await quelle.dateien();
    if (eintraege.isEmpty) throw KeineLogdateien(quelle.anzeigename);
    return {for (final e in eintraege) e.name: await quelle.lies(e)};
  }

  /// Auf dem Desktop dient die App vor allem zum Entwickeln: Der
  /// Projektordner liegt eine Ebene ueber dem Flutter-Projekt.
  static Datenquelle? _desktopVorschlag() {
    final vorschlag = Directory.current.parent.path;
    return Directory(vorschlag).existsSync()
        ? DateisystemQuelle(vorschlag)
        : null;
  }

  // -- Namen, die nur die Oberflaeche braucht -------------------------------

  /// Namen der Ladegeraete aus der Zeit vor der Datenbank — und auf dem
  /// Desktop die einzige Quelle.
  static Future<Map<int, String>> gemerkteNamen() async {
    final roh = (await SharedPreferences.getInstance()).getString(
      'ladeart_namen',
    );
    if (roh == null) return {};
    return (jsonDecode(roh) as Map<String, dynamic>).map(
      (k, v) => MapEntry(int.parse(k), v as String),
    );
  }

  static Future<void> namenSpeichern(Map<int, String> namen) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'ladeart_namen',
      jsonEncode(namen.map((k, v) => MapEntry(k.toString(), v))),
    );
  }

  /// Vom Nutzer vergebene Ortsnamen je [Ladeort.schluessel].
  static Future<Map<String, String>> gemerkteOrtsnamen() async {
    final roh = (await SharedPreferences.getInstance()).getString('ortsnamen');
    if (roh == null) return {};
    return (jsonDecode(roh) as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, v as String),
    );
  }

  static Future<void> ortsnamenSpeichern(Map<String, String> namen) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ortsnamen', jsonEncode(namen));
  }
}

/// Im gewaehlten Ordner liegt keine einzige Logdatei.
class KeineLogdateien implements Exception {
  final String ordner;
  const KeineLogdateien(this.ordner);

  @override
  String toString() => 'Keine Logdateien in $ordner';
}
