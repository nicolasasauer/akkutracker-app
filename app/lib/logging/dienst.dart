import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../model/messpunkt.dart';

/// Wie das Geraet gerade mit Strom versorgt wird.
enum Verbindung {
  keine,
  kabellos,
  kabel;

  static Verbindung ausText(String? text) => switch (text) {
    'kabellos' => Verbindung.kabellos,
    'kabel' => Verbindung.kabel,
    _ => Verbindung.keine,
  };

  bool get laedt => this != Verbindung.keine;

  String get bezeichnung => switch (this) {
    Verbindung.keine => 'nicht angeschlossen',
    Verbindung.kabellos => 'kabellos',
    Verbindung.kabel => 'Kabel',
  };
}

/// Ein Satz Akkuwerte, wie `AkkuLeser.kt` ihn liefert.
class Akkuwerte {
  final double? temperaturC;
  final double? stromA;
  final int? ladestandProzent;
  final double? spannungV;
  final Verbindung verbindung;

  /// Rohwerte, wie Android sie meldet — fuer die Diagnose der Einheit.
  final int? stromRoh;
  final int? spannungRoh;
  final bool? bildschirmAn;

  const Akkuwerte({
    required this.temperaturC,
    required this.stromA,
    required this.ladestandProzent,
    required this.spannungV,
    required this.verbindung,
    this.stromRoh,
    this.spannungRoh,
    this.bildschirmAn,
  });

  factory Akkuwerte.ausMap(Map<Object?, Object?> map) => Akkuwerte(
    temperaturC: (map['temperaturC'] as num?)?.toDouble(),
    stromA: (map['stromA'] as num?)?.toDouble(),
    ladestandProzent: (map['ladestandProzent'] as num?)?.toInt(),
    spannungV: (map['spannungV'] as num?)?.toDouble(),
    verbindung: Verbindung.ausText(map['verbindung'] as String?),
    stromRoh: (map['stromRoh'] as num?)?.toInt(),
    spannungRoh: (map['spannungRoh'] as num?)?.toInt(),
    bildschirmAn: map['bildschirmAn'] as bool?,
  );

  double? get leistungW {
    final i = stromA;
    final u = spannungV;
    if (i == null || u == null) return null;
    return i * u;
  }
}

/// Was der Aufzeichnungsdienst gerade tut (`LoggingService.zustand()`).
class DienstZustand {
  final bool laeuft;
  final int? ladungId;
  final DateTime? ladungBeginn;
  final Verbindung ladungVerbindung;

  /// Ladegeraet der laufenden Ladung, `null` ohne Ladung.
  final int? ladeart;
  final int aktuellePunkte;
  final int letzteLadungPunkte;
  final int ruhePunkte;
  final String? letzterFehler;

  const DienstZustand({
    required this.laeuft,
    required this.ladungId,
    required this.ladungBeginn,
    required this.ladungVerbindung,
    required this.ladeart,
    required this.aktuellePunkte,
    required this.letzteLadungPunkte,
    required this.ruhePunkte,
    required this.letzterFehler,
  });

  static const aus = DienstZustand(
    laeuft: false,
    ladungId: null,
    ladungBeginn: null,
    ladungVerbindung: Verbindung.keine,
    ladeart: null,
    aktuellePunkte: 0,
    letzteLadungPunkte: 0,
    ruhePunkte: 0,
    letzterFehler: null,
  );

  factory DienstZustand.ausMap(Map<Object?, Object?> map) {
    final beginn = (map['sessionBeginnMs'] as num?)?.toInt();
    return DienstZustand(
      laeuft: map['laeuft'] as bool? ?? false,
      ladungId: (map['sessionId'] as num?)?.toInt(),
      ladungBeginn: beginn == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(beginn),
      ladungVerbindung: Verbindung.ausText(map['sessionVerbindung'] as String?),
      ladeart: (map['ladeart'] as num?)?.toInt(),
      aktuellePunkte: (map['aktuellePunkte'] as num?)?.toInt() ?? 0,
      letzteLadungPunkte: (map['letzteSessionPunkte'] as num?)?.toInt() ?? 0,
      ruhePunkte: (map['ruhePunkte'] as num?)?.toInt() ?? 0,
      letzterFehler: map['letzterFehler'] as String?,
    );
  }

  bool get laedt => ladungId != null;

  Duration? get dauer =>
      ladungBeginn == null ? null : DateTime.now().difference(ladungBeginn!);
}

/// Einstellungen der Aufzeichnung. Die einzige Quelle ist `Einstellungen.kt`;
/// das hier ist nur der gelesene Stand.
class AufzeichnungsEinstellungen {
  final bool laden;
  final bool ruhe;
  final bool standort;
  final bool warnung;
  final double warnschwelleC;
  final bool abschluss;
  final bool nachfrage;
  final int ladeart;

  const AufzeichnungsEinstellungen({
    this.laden = true,
    this.ruhe = true,
    this.standort = false,
    this.warnung = false,
    this.warnschwelleC = 40,
    this.abschluss = true,
    this.nachfrage = false,
    this.ladeart = 0,
  });

  factory AufzeichnungsEinstellungen.ausMap(Map<Object?, Object?> m) =>
      AufzeichnungsEinstellungen(
        laden: m['laden'] as bool? ?? true,
        ruhe: m['ruhe'] as bool? ?? true,
        standort: m['standort'] as bool? ?? false,
        warnung: m['warnung'] as bool? ?? false,
        warnschwelleC: (m['warnschwelle'] as num?)?.toDouble() ?? 40,
        abschluss: m['abschluss'] as bool? ?? true,
        nachfrage: m['nachfrage'] as bool? ?? false,
        ladeart: (m['ladeart'] as num?)?.toInt() ?? 0,
      );
}

/// Neue Sekundenwerte aus dem Feinpuffer des Dienstes (`Feinpuffer.kt`).
///
/// Nur im Arbeitsspeicher des Dienstes; jeder Stand bringt die Punkte mit,
/// die seit dem letzten dazugekommen sind.
class FeinAuszug {
  /// Ladung, zu der der Puffer gehoert.
  final int? ladung;

  /// Fortlaufende Nummer des ersten und hinter dem letzten Punkt.
  final int von;
  final int bis;
  final List<Messpunkt> punkte;

  const FeinAuszug(this.ladung, this.von, this.bis, this.punkte);

  factory FeinAuszug.ausMap(Map<Object?, Object?> m) {
    final roh = m['werte'];
    final werte = roh is Float64List
        ? roh
        : Float64List.fromList([
            for (final w in (roh as List<Object?>? ?? const []))
              (w as num).toDouble(),
          ]);
    const felder = 5;
    return FeinAuszug(
      (m['ladung'] as num?)?.toInt(),
      (m['von'] as num?)?.toInt() ?? 0,
      (m['bis'] as num?)?.toInt() ?? 0,
      [
        for (var i = 0; i + felder <= werte.length; i += felder)
          Messpunkt(
            zeit: DateTime.fromMillisecondsSinceEpoch(werte[i].round()),
            temp: werte[i + 1],
            strom: werte[i + 2],
            soc: werte[i + 3],
            spannung: werte[i + 4].isNaN ? null : werte[i + 4],
            typ: 0,
          ),
      ],
    );
  }
}

/// Ein Stand aus dem Livestrom.
typedef Livestand = ({
  DienstZustand zustand,
  Akkuwerte? werte,
  FeinAuszug? fein,
});

/// Dart-Seite des Kanals zu `MainActivity.kt`.
///
/// Befehle gehen ueber den MethodChannel, Zustand und Messwerte kommen ueber
/// den EventChannel als [live] — die Oberflaeche fragt nicht mehr nach.
class Dienst {
  static const _kanal = MethodChannel('de.nico.akku_auswertung/logging');
  static const _live = EventChannel('de.nico.akku_auswertung/live');

  /// Aufzeichnung und Datenbank gibt es nur auf Android.
  static bool get verfuegbar => Platform.isAndroid;

  /// Zustand und Akkuwerte, jede Sekunde und bei jeder Aenderung.
  static Stream<Livestand> get live => _live.receiveBroadcastStream().map((e) {
    final m = e as Map<Object?, Object?>;
    final werte = m['werte'] as Map<Object?, Object?>?;
    final fein = m['fein'] as Map<Object?, Object?>?;
    return (
      zustand: DienstZustand.ausMap(m['zustand'] as Map<Object?, Object?>),
      werte: werte == null ? null : Akkuwerte.ausMap(werte),
      fein: fein == null ? null : FeinAuszug.ausMap(fein),
    );
  });

  static Future<String> datenbankPfad() async =>
      (await _kanal.invokeMethod<String>('datenbankPfad'))!;

  static Future<AufzeichnungsEinstellungen> einstellungen() async {
    final m = await _kanal.invokeMethod<Map<Object?, Object?>>('einstellungen');
    return AufzeichnungsEinstellungen.ausMap(m ?? const {});
  }

  static Future<void> einstellungSetzen(String schluessel, Object wert) =>
      _kanal.invokeMethod('einstellungSetzen', {
        'schluessel': schluessel,
        'wert': wert,
      });

  /// Startet die Aufzeichnung. `false`, wenn Benachrichtigungen fehlen.
  static Future<bool> starten() async =>
      await _kanal.invokeMethod<bool>('starten') ?? false;

  static Future<void> stoppen() => _kanal.invokeMethod('stoppen');

  /// Waehlt das Ladegeraet; waehrend einer Ladung wird sie umgebucht.
  static Future<void> ladeartSetzen(int typ) =>
      einstellungSetzen('ladeart', typ);

  /// Bucht eine (auch vergangene) Ladung auf ein anderes Ladegeraet um.
  static Future<void> ladungTypSetzen(int id, int typ) =>
      _kanal.invokeMethod('ladungTypSetzen', {'id': id, 'typ': typ});

  static Future<bool> ladungLoeschen(int id) async =>
      await _kanal.invokeMethod<bool>('ladungLoeschen', {'id': id}) ?? false;

  static Future<void> ladegeraetSetzen(int typ, String name) =>
      _kanal.invokeMethod('ladegeraetSetzen', {'typ': typ, 'name': name});

  /// Entfernt ein Ladegeraet. `false`, wenn noch Ladungen darauf zeigen.
  static Future<bool> ladegeraetEntfernen(int typ) async =>
      await _kanal.invokeMethod<bool>('ladegeraetEntfernen', {'typ': typ}) ??
      false;

  /// Schreibt alle Daten als CSV in einen neuen Unterordner von [ordnerUri].
  static Future<Map<Object?, Object?>> exportieren(String ordnerUri) async =>
      await _kanal.invokeMethod<Map<Object?, Object?>>('exportieren', {
        'ordner': ordnerUri,
      }) ??
      const {};

  static Future<bool> standortErlaubt() async =>
      await _kanal.invokeMethod<bool>('standortStatus') ?? false;

  static Future<bool> standortAnfragen() async =>
      await _kanal.invokeMethod<bool>('standortBerechtigungAnfordern') ?? false;

  static Future<Map<String, Object?>> diagnose() async {
    final m = await _kanal.invokeMethod<Map<Object?, Object?>>('diagnose');
    return (m ?? const {}).map((k, v) => MapEntry(k.toString(), v));
  }

  static Future<List<String>> ereignisse() async =>
      (await _kanal.invokeMethod<List<Object?>>('ereignisse') ?? const [])
          .map((e) => e.toString())
          .toList();

  static Future<Map<String, Object?>> stromReparieren({
    required String ordner,
    bool schreiben = false,
    bool zurueck = false,
  }) async {
    final m = await _kanal.invokeMethod<Map<Object?, Object?>>(
      'stromReparieren',
      {'ordner': ordner, 'schreiben': schreiben, 'zurueck': zurueck},
    );
    return (m ?? const {}).map((k, v) => MapEntry(k.toString(), v));
  }

  static Future<bool> akkuOptimierungAus() async =>
      await _kanal.invokeMethod<bool>('akkuOptimierungAus') ?? true;

  static Future<void> akkuOptimierungAnfragen() =>
      _kanal.invokeMethod('akkuOptimierungAnfragen');

  static Future<void> appEinstellungen() =>
      _kanal.invokeMethod('appEinstellungen');

  static Future<bool> benachrichtigungenErlauben() async =>
      await _kanal.invokeMethod<bool>('benachrichtigungAnfragen') ?? false;
}
