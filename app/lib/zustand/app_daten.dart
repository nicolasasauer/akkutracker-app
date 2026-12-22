import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../analyse/auswerten.dart';
import '../daten/datenbank.dart';
import '../daten/lader.dart';
import '../logging/dienst.dart';
import '../model/bestand.dart';
import '../model/ladeart.dart';
import '../model/messpunkt.dart';

/// Welcher Zeitraum in die Auswertung eingeht.
enum Zeitraum {
  tage30('30 Tage', 30),
  tage90('90 Tage', 90),
  jahr('12 Monate', 365),
  alles('Alles', null);

  final String name;
  final int? tage;
  const Zeitraum(this.name, this.tage);

  DateTime? get ab =>
      tage == null ? null : DateTime.now().subtract(Duration(days: tage!));
}

/// Der Datenstand der App: Bestand, Auswertung, Ladegeraete.
///
/// Frueher trug ein StatefulWidget das alles und reichte es durch. Jetzt lebt
/// es hier, einmal fuer die ganze App; Seiten hoeren mit `ListenableBuilder`
/// zu. Livewerte stehen getrennt in [LiveDaten], weil sie jede Sekunde
/// wechseln und sonst jede Seite jede Sekunde neu zoege.
class AppDaten extends ChangeNotifier {
  Datenbank? _db;
  String? _stand;

  /// Alles, was gemessen wurde — fuer Verlauf und Ladungsliste.
  Bestand bestand = Bestand.leer;

  /// Die Auswertung ueber den gewaehlten [zeitraum].
  Ergebnis? ergebnis;
  Zeitraum zeitraum = Zeitraum.alles;
  Map<int, String> namen = {};
  bool laedt = false;
  Object? fehler;

  /// Ladegeraete, die in den Diagrammen gezeigt werden.
  Set<int> aktiveTypen = {};
  Set<int> _bekannt = {};

  /// Nennkapazitaet des Akkus laut Hersteller, vom Nutzer eingetragen.
  ///
  /// Liegt auf der Dart-Seite und nicht in `Einstellungen.kt`: Der Dienst
  /// braucht sie nie.
  int? nennkapazitaetMah;
  static const _nennkapazitaet = 'nennkapazitaet_mah';

  /// Desktop: Ordner, aus dem gelesen wird.
  String? ordnerName;

  bool get hatDaten => !bestand.istLeer;

  String name(int typ) => ladeartFuer(typ, eigeneNamen: namen).name;

  /// Alle Ladegeraete: angelegte und solche, die nur in Daten vorkommen.
  List<int> get typen {
    final alle = {...namen.keys, ...?ergebnis?.typen}.toList()..sort();
    return alle;
  }

  Future<void> starten() async {
    nennkapazitaetMah = (await SharedPreferences.getInstance()).getInt(
      _nennkapazitaet,
    );
    if (Dienst.verfuegbar) {
      _db = await Datenbank.oeffnen();
      await _alteNamenUebernehmen();
    }
    await aktualisieren(erzwingen: true);
  }

  /// Namen aus der Zeit vor der Datenbank landen einmalig dort.
  Future<void> _alteNamenUebernehmen() async {
    final db = _db!;
    if ((await db.ladegeraete()).isNotEmpty) return;
    final alt = await Lader.gemerkteNamen();
    for (final MapEntry(key: typ, value: name) in alt.entries) {
      await Dienst.ladegeraetSetzen(typ, name);
    }
  }

  /// Liest neu und rechnet, wenn sich etwas geaendert hat.
  Future<void> aktualisieren({bool erzwingen = false}) async {
    if (laedt) return;
    laedt = true;
    fehler = null;
    notifyListeners();
    try {
      final db = _db;
      if (db != null) {
        namen = await db.ladegeraete();
        final stand = await db.stand();
        if (erzwingen || stand != _stand || ergebnis == null) {
          bestand = await db.laden();
          _stand = stand;
          ergebnis = await compute(auswertenBestand, bestand.ab(zeitraum.ab));
        }
      } else {
        // Desktop: CSV-Ordner
        namen = await Lader.gemerkteNamen();
        final quelle = await Lader.gespeicherteQuelle();
        if (quelle != null) {
          ordnerName = quelle.anzeigename;
          final dateien = await Lader.lesen(quelle);
          bestand = await compute(bestandAusDateien, dateien);
          ergebnis = await compute(auswertenBestand, bestand.ab(zeitraum.ab));
        }
      }
      final typen = ergebnis?.typen.toSet() ?? {};
      aktiveTypen = aktiveTypen.isEmpty
          ? typen
          : {...aktiveTypen, ...typen.difference(_bekannt)};
      _bekannt = typen;
    } catch (e) {
      fehler = e;
    } finally {
      laedt = false;
      notifyListeners();
    }
  }

  Future<void> zeitraumSetzen(Zeitraum neu) async {
    if (neu == zeitraum) return;
    zeitraum = neu;
    laedt = true;
    notifyListeners();
    ergebnis = await compute(auswertenBestand, bestand.ab(neu.ab));
    laedt = false;
    notifyListeners();
  }

  void typenSetzen(Set<int> neu) {
    aktiveTypen = neu;
    notifyListeners();
  }

  /// `null` entfernt die Angabe.
  Future<void> nennkapazitaetSetzen(int? mah) async {
    nennkapazitaetMah = mah;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (mah == null) {
      await prefs.remove(_nennkapazitaet);
    } else {
      await prefs.setInt(_nennkapazitaet, mah);
    }
  }

  /// Punkte einer laufenden Ladung, direkt aus der Datenbank.
  Future<List<Messpunkt>> laufendePunkte(int ladungId) async =>
      await _db?.punkteDerLadung(ladungId) ?? const [];

  // -- Ladegeraete ---------------------------------------------------------

  Future<void> ladegeraetSetzen(int typ, String name) async {
    if (_db != null) {
      await Dienst.ladegeraetSetzen(typ, name);
      namen = await _db!.ladegeraete();
    } else {
      namen = {...namen, typ: name};
      await Lader.namenSpeichern(namen);
    }
    notifyListeners();
  }

  /// `false`, wenn noch Ladungen darauf zeigen.
  Future<bool> ladegeraetEntfernen(int typ) async {
    final db = _db;
    if (db == null) return false;
    final ok = await Dienst.ladegeraetEntfernen(typ);
    namen = await db.ladegeraete();
    notifyListeners();
    return ok;
  }

  /// Ordnet eine Ladung einem anderen Ladegeraet zu und rechnet neu.
  Future<void> ladungUmbuchen(int id, int typ) async {
    await Dienst.ladungTypSetzen(id, typ);
    await aktualisieren(erzwingen: true);
  }

  Future<bool> ladungLoeschen(int id) async {
    final ok = await Dienst.ladungLoeschen(id);
    if (ok) await aktualisieren(erzwingen: true);
    return ok;
  }

  // -- Import ---------------------------------------------------------------

  Future<ImportErgebnis> importieren(Map<String, String> dateien) async {
    final db = _db;
    if (db == null) throw StateError('Keine Datenbank');
    final csv = await compute(bestandAusDateien, dateien);
    final ergebnis = await db.importieren(csv);
    await aktualisieren(erzwingen: true);
    return ergebnis;
  }
}

/// Livewerte und Zustand des Dienstes, aus dem EventChannel.
class LiveDaten extends ChangeNotifier {
  StreamSubscription<Livestand>? _abo;
  DienstZustand zustand = DienstZustand.aus;
  Akkuwerte? werte;
  AufzeichnungsEinstellungen einstellungen = const AufzeichnungsEinstellungen();

  /// Sekundenwerte der laufenden (oder zuletzt beendeten) Ladung, aus dem
  /// Arbeitsspeicher des Dienstes. Fuer das Ladedashboard.
  List<Messpunkt> fein = const [];

  /// Ladung, zu der [fein] gehoert.
  int? feinLadung;
  int _feinBis = 0;

  /// Wird gerufen, wenn eine Ladung zu Ende gegangen ist — dann gibt es
  /// neue Daten fuer die Auswertung.
  VoidCallback? aufLadungsende;

  int? _letzteLadung;

  Future<void> starten() async {
    if (!Dienst.verfuegbar) return;
    einstellungen = await Dienst.einstellungen();
    _abo?.cancel();
    // Ein neuer Zuhoerer bekommt vom Dienst den ganzen Puffer.
    feinLadung = null;
    _feinBis = -1;
    _abo = Dienst.live.listen((stand) {
      final vorher = _letzteLadung;
      zustand = stand.zustand;
      werte = stand.werte;
      _feinUebernehmen(stand.fein);
      _letzteLadung = zustand.ladungId;
      if (vorher != null && zustand.ladungId != vorher) aufLadungsende?.call();
      notifyListeners();
    });
  }

  /// Haengt neue Sekundenwerte an — oder beginnt von vorn, wenn eine andere
  /// Ladung kommt oder eine Luecke entstanden ist (der Dienst sendet dann
  /// ohnehin den ganzen Puffer).
  void _feinUebernehmen(FeinAuszug? auszug) {
    if (auszug == null) return;
    final neu = auszug.ladung != feinLadung || auszug.von != _feinBis;
    if (neu) {
      fein = auszug.punkte;
    } else if (auszug.punkte.isNotEmpty) {
      fein = [...fein, ...auszug.punkte];
    }
    feinLadung = auszug.ladung;
    _feinBis = auszug.bis;
  }

  void pausieren() {
    _abo?.cancel();
    _abo = null;
  }

  Future<void> einstellungSetzen(String schluessel, Object wert) async {
    await Dienst.einstellungSetzen(schluessel, wert);
    einstellungen = await Dienst.einstellungen();
    notifyListeners();
  }

  /// Ladegeraet waehlen — waehrend einer Ladung wird sie umgebucht.
  Future<void> ladeartWaehlen(int typ) async {
    await Dienst.ladeartSetzen(typ);
    einstellungen = await Dienst.einstellungen();
    notifyListeners();
  }

  /// Das Ladegeraet, das gerade gilt: das der laufenden Ladung, sonst das
  /// zuletzt gewaehlte.
  int get aktuelleLadeart => zustand.ladeart ?? einstellungen.ladeart;

  @override
  void dispose() {
    _abo?.cancel();
    super.dispose();
  }
}

/// Stellt [AppDaten] und [LiveDaten] im Baum bereit.
class AppScope extends InheritedWidget {
  final AppDaten daten;
  final LiveDaten live;

  const AppScope({
    super.key,
    required this.daten,
    required this.live,
    required super.child,
  });

  static AppScope von(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope alt) =>
      daten != alt.daten || live != alt.live;
}
