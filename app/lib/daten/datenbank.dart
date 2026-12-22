import 'package:sqflite/sqflite.dart';

import '../logging/dienst.dart';
import '../model/bestand.dart';
import '../model/messpunkt.dart';
import '../model/standort.dart';

/// Lesezugriff auf die Datenbank, die der Aufzeichnungsdienst schreibt.
///
/// Das Schema legt `Datenbank.kt` an; siehe dort. Diese Seite liest, und sie
/// schreibt nur beim CSV-Import. Alles andere — Ladung umbuchen, Ladegeraet
/// anlegen — geht ueber den Dienst, damit der seine Zwischenspeicher
/// aktualisieren kann.
class Datenbank {
  final Database _db;

  Datenbank._(this._db);

  static Datenbank? _instanz;

  static Future<Datenbank> oeffnen() async {
    final vorhanden = _instanz;
    if (vorhanden != null) return vorhanden;
    // Ueber den Kanal: Erst dann ist sicher, dass Kotlin das Schema angelegt
    // hat. Ohne `version` fasst sqflite die Schema-Version nicht an.
    final pfad = await Dienst.datenbankPfad();
    final db = await openDatabase(pfad);
    // Zwei Verbindungen auf eine Datei — kurz warten statt sofort scheitern,
    // falls der Dienst gerade schreibt.
    await db.rawQuery('PRAGMA busy_timeout = 5000');
    return _instanz = Datenbank._(db);
  }

  /// Kurzer Fingerabdruck des Inhalts. Bleibt er gleich, muss nicht neu
  /// geladen und gerechnet werden.
  Future<String> stand() async {
    final z = (await _db.rawQuery('''
      SELECT (SELECT COUNT(*) FROM messpunkt) AS p,
             (SELECT IFNULL(MAX(id), 0) FROM messpunkt) AS m,
             (SELECT COUNT(*) FROM ladung) AS l,
             (SELECT IFNULL(SUM(typ * id), 0) FROM ladung) AS t,
             (SELECT COUNT(*) FROM standort) AS s
    ''')).first;
    return '${z['p']}|${z['m']}|${z['l']}|${z['t']}|${z['s']}';
  }

  Future<Map<int, String>> ladegeraete() async {
    final zeilen = await _db.rawQuery(
      'SELECT typ, name FROM ladegeraet ORDER BY typ',
    );
    return {for (final z in zeilen) z['typ'] as int: z['name'] as String};
  }

  /// Liest alles in einen [Bestand].
  ///
  /// Bewusst am Stueck: Die Auswertung braucht ohnehin jeden Punkt, und
  /// 100.000 Zeilen sind in rund einer Sekunde gelesen.
  Future<Bestand> laden() async {
    final ladungZeilen = await _db.rawQuery(
      'SELECT id, typ FROM ladung ORDER BY beginn, id',
    );
    final typen = {
      for (final z in ladungZeilen) z['id'] as int: z['typ'] as int,
    };
    final punkteJe = <int, List<Messpunkt>>{
      for (final id in typen.keys) id: <Messpunkt>[],
    };
    final ruhe = <Messpunkt>[];

    final punkte = await _db.rawQuery(
      'SELECT ladung_id, zeit, temp, strom, soc, spannung, bildschirm '
      'FROM messpunkt ORDER BY zeit, id',
    );
    for (final z in punkte) {
      final id = z['ladung_id'] as int?;
      final typ = id == null ? 0 : (typen[id] ?? 0);
      final b = z['bildschirm'] as int?;
      final punkt = Messpunkt(
        zeit: DateTime.fromMillisecondsSinceEpoch(z['zeit'] as int),
        temp: (z['temp'] as num).toDouble(),
        strom: (z['strom'] as num).toDouble(),
        soc: (z['soc'] as num).toDouble(),
        spannung: (z['spannung'] as num?)?.toDouble(),
        bildschirmAn: b == null ? null : b == 1,
        typ: typ,
      );
      if (id == null) {
        ruhe.add(punkt);
      } else {
        punkteJe[id]?.add(punkt);
      }
    }

    final orte = [
      for (final z in await _db.rawQuery(
        'SELECT zeit, breite, laenge, genauigkeit, typ FROM standort ORDER BY zeit',
      ))
        Standortpunkt(
          zeit: DateTime.fromMillisecondsSinceEpoch(z['zeit'] as int),
          breite: (z['breite'] as num).toDouble(),
          laenge: (z['laenge'] as num).toDouble(),
          genauigkeitM: (z['genauigkeit'] as num).toDouble(),
          typ: z['typ'] as int,
        ),
    ];

    return Bestand(
      ladungen: [
        for (final MapEntry(key: id, value: liste) in punkteJe.entries)
          if (liste.isNotEmpty)
            Session(typ: typen[id]!, punkte: liste, tMin: const [], id: id),
      ],
      ruhe: ruhe,
      orte: orte,
    );
  }

  /// Die Punkte einer (laufenden) Ladung — fuer die Liveansicht, ohne den
  /// ganzen Bestand neu zu laden.
  Future<List<Messpunkt>> punkteDerLadung(int id) async {
    final typ =
        (await _db.rawQuery('SELECT typ FROM ladung WHERE id = ?', [
              id,
            ])).firstOrNull?['typ']
            as int? ??
        0;
    return [
      for (final z in await _db.rawQuery(
        'SELECT zeit, temp, strom, soc, spannung, bildschirm FROM messpunkt '
        'WHERE ladung_id = ? ORDER BY zeit, id',
        [id],
      ))
        Messpunkt(
          zeit: DateTime.fromMillisecondsSinceEpoch(z['zeit'] as int),
          temp: (z['temp'] as num).toDouble(),
          strom: (z['strom'] as num).toDouble(),
          soc: (z['soc'] as num).toDouble(),
          spannung: (z['spannung'] as num?)?.toDouble(),
          bildschirmAn: z['bildschirm'] == null ? null : z['bildschirm'] == 1,
          typ: typ,
        ),
    ];
  }

  /// Uebernimmt CSV-Daten aus dem bisherigen Ordner.
  ///
  /// Zwei Regeln verhindern doppelte Daten:
  ///  * Ein erneuter Import ersetzt den vorigen (`importiert = 1`).
  ///  * Uebernommen wird nur, was **vor** dem ersten von der App selbst
  ///    aufgezeichneten Punkt liegt. Ein zurueckimportierter Export
  ///    verdoppelt so nichts.
  Future<ImportErgebnis> importieren(Bestand csv) async {
    final grenzeMs =
        (await _db.rawQuery(
              'SELECT MIN(zeit) AS z FROM messpunkt WHERE importiert = 0',
            )).first['z']
            as int?;
    bool vorher(DateTime z) =>
        grenzeMs == null || z.millisecondsSinceEpoch < grenzeMs;

    var ladungen = 0;
    var punkte = 0;
    await _db.transaction((tx) async {
      await tx.delete('ladung', where: 'importiert = 1');
      await tx.delete('messpunkt', where: 'importiert = 1');
      await tx.delete('standort', where: 'importiert = 1');

      for (final l in csv.ladungen) {
        final behalten = [
          for (final p in l.punkte)
            if (vorher(p.zeit)) p,
        ];
        if (behalten.isEmpty) continue;
        final id = await tx.insert('ladung', {
          'typ': l.typ,
          'beginn': behalten.first.zeit.millisecondsSinceEpoch,
          'ende': behalten.last.zeit.millisecondsSinceEpoch,
          'verbindung': 'unbekannt',
          'importiert': 1,
        });
        final stapel = tx.batch();
        for (final p in behalten) {
          stapel.insert('messpunkt', _punktZeile(p, id));
        }
        await stapel.commit(noResult: true);
        ladungen++;
        punkte += behalten.length;
      }

      final stapel = tx.batch();
      for (final p in csv.ruhe) {
        if (!vorher(p.zeit)) continue;
        stapel.insert('messpunkt', _punktZeile(p, null));
        punkte++;
      }
      for (final o in csv.orte) {
        if (!vorher(o.zeit)) continue;
        stapel.insert('standort', {
          'zeit': o.zeit.millisecondsSinceEpoch,
          'breite': o.breite,
          'laenge': o.laenge,
          'genauigkeit': o.genauigkeitM,
          'typ': o.typ,
          'importiert': 1,
        });
      }
      await stapel.commit(noResult: true);
    });

    // Ladegeraete, die nur in den Dateien vorkommen, anlegen — ueber den
    // Dienst, damit seine Namensliste mitzieht.
    final bekannt = await ladegeraete();
    for (final typ in {for (final l in csv.ladungen) l.typ}) {
      if (!bekannt.containsKey(typ)) {
        await Dienst.ladegeraetSetzen(typ, 'Ladegerät $typ');
      }
    }
    return ImportErgebnis(ladungen: ladungen, punkte: punkte);
  }

  static Map<String, Object?> _punktZeile(Messpunkt p, int? ladungId) => {
    'zeit': p.zeit.millisecondsSinceEpoch,
    'ladung_id': ladungId,
    'temp': p.temp,
    'strom': p.strom,
    'soc': p.soc,
    'spannung': p.spannung,
    'bildschirm': p.bildschirmAn == null ? null : (p.bildschirmAn! ? 1 : 0),
    'importiert': 1,
  };
}

class ImportErgebnis {
  final int ladungen;
  final int punkte;
  const ImportErgebnis({required this.ladungen, required this.punkte});
}
