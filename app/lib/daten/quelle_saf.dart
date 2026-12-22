import 'dart:convert';

import 'package:saf/saf.dart';

import 'quelle.dart';
import 'quelle_io.dart' show OrdnerNichtVerfuegbar;

/// Datenquelle fuer Android ueber das Storage Access Framework.
///
/// Bewusst SAF statt der Berechtigung "Zugriff auf alle Dateien": SAF braucht
/// gar keine deklarierte Berechtigung — der Nutzer waehlt den Ordner einmal
/// aus, Android merkt sich die Freigabe dauerhaft. Das ist zugleich der
/// Play-Store-taugliche Weg, weil Google `MANAGE_EXTERNAL_STORAGE` nur fuer
/// Dateimanager und aehnliche Apps zulaesst.
class SafQuelle implements Datenquelle {
  /// `content://`-URI des freigegebenen Ordners.
  final String ordnerUri;
  final Saf _saf;

  SafQuelle(this.ordnerUri, {Saf? saf}) : _saf = saf ?? Saf();

  @override
  String get kennung => ordnerUri;

  @override
  String get anzeigename => _lesbarerName(ordnerUri);

  @override
  Future<List<Dateieintrag>> dateien() async {
    final List<SafDocumentFile> inhalt;
    try {
      inhalt = await _saf.list(ordnerUri);
    } catch (_) {
      // Der Ordner wurde umbenannt, geloescht, oder die Freigabe ist weg.
      throw OrdnerNichtVerfuegbar(anzeigename);
    }
    return [
      for (final datei in inhalt)
        if (!datei.isDir && istLogdatei(datei.name))
          Dateieintrag(
            name: datei.name,
            groesse: datei.length,
            geaendertMs: datei.lastModified,
            kennung: datei.uri,
          ),
    ];
  }

  @override
  Future<String> lies(Dateieintrag eintrag) async {
    final bytes = await _saf.readFileBytes(eintrag.kennung);
    // Die Logdateien sind UTF-8; defekte Bytes sollen nicht die ganze
    // Auswertung sprengen, deshalb wird tolerant dekodiert.
    return const Utf8Decoder(allowMalformed: true).convert(bytes);
  }
}

/// Oeffnet die Ordnerauswahl von Android und gibt die Quelle zurueck —
/// oder `null`, wenn der Nutzer abbricht.
///
/// Schreibrecht wird mit angefragt, weil die App im selben Ordner auch selbst
/// aufzeichnet. Wer nur auswerten will, verliert dadurch nichts: Ohne laufende
/// Aufzeichnung wird nie geschrieben.
Future<SafQuelle?> safOrdnerWaehlen() async {
  final ordner = await Saf().pickDirectory(writePermission: true);
  return ordner == null ? null : SafQuelle(ordner.uri);
}

/// Umfasst die bestehende Freigabe auch das Schreiben?
///
/// Aeltere Freigaben wurden bewusst nur lesend erteilt. Fuer die Aufzeichnung
/// muss der Ordner dann einmal neu ausgewaehlt werden — das laesst sich nicht
/// nachtraeglich erweitern.
Future<bool> safSchreibrecht(String? ordnerUri) async {
  if (ordnerUri == null) return false;
  final baum = safBaumUri(ordnerUri);
  final freigaben = await Saf().persistedPermissions();
  return freigaben.any((f) => safBaumUri(f.uri) == baum && f.write);
}

/// Reduziert eine Dokument-URI auf ihre Baum-URI.
///
/// Der Ordnerwaehler liefert
/// `content://…/tree/<id>/document/<id>`, die Liste der dauerhaften Freigaben
/// dagegen nur `content://…/tree/<id>`. Ohne diese Angleichung findet kein
/// Vergleich je eine Uebereinstimmung — die App fragt den Ordner dann bei
/// jedem Start neu ab und haelt das Schreibrecht faelschlich fuer fehlend.
String safBaumUri(String uri) {
  final trenner = uri.indexOf('/document/');
  return trenner < 0 ? uri : uri.substring(0, trenner);
}

/// Sucht unter den dauerhaft freigegebenen Ordnern den zuletzt genutzten.
///
/// Wird beim Start aufgerufen, damit der Nutzer den Ordner nur einmal waehlen
/// muss. Ist [gemerkteUri] nicht mehr freigegeben, kommt `null` zurueck und die
/// Oberflaeche fuehrt zur Ordnerauswahl.
Future<SafQuelle?> safGespeicherteQuelle(String? gemerkteUri) async {
  if (gemerkteUri == null) return null;
  final baum = safBaumUri(gemerkteUri);
  final freigaben = await Saf().persistedPermissions();
  final passend = freigaben.any((f) => safBaumUri(f.uri) == baum && f.read);
  return passend ? SafQuelle(gemerkteUri) : null;
}

/// Macht aus einem `content://`-URI etwas halbwegs Lesbares fuer die Anzeige.
///
/// Aus `content://com.android.externalstorage.documents/tree/primary%3ADocuments%2FAkku`
/// wird `Documents/Akku`.
String _lesbarerName(String uri) {
  final dekodiert = Uri.decodeFull(uri);
  final trenner = dekodiert.lastIndexOf(':');
  if (trenner < 0 || trenner == dekodiert.length - 1) return dekodiert;
  return dekodiert.substring(trenner + 1);
}
