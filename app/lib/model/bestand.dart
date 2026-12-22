import 'messpunkt.dart';
import 'standort.dart';

/// Alle Messdaten, unabhaengig davon, woher sie kommen.
///
/// Auf Android liest `daten/datenbank.dart` sie aus SQLite, auf dem Desktop
/// und beim CSV-Import entstehen sie aus den Dateien
/// (`bestandAusDateien` in `analyse/auswerten.dart`). Ab hier gibt es nur
/// noch einen Weg: Auswertung, Tagesverlauf und Ladungsliste lesen alle
/// diesen Bestand.
class Bestand {
  /// Rohe Ladungen: Punkte zeitlich sortiert, noch nicht bereinigt, [Session.tMin]
  /// leer. Aus der Datenbank mit [Session.id], aus CSV ohne.
  final List<Session> ladungen;

  /// Leerlaufpunkte, zeitlich sortiert.
  final List<Messpunkt> ruhe;

  /// Ladeort-Fixe, zeitlich sortiert.
  final List<Standortpunkt> orte;

  const Bestand({
    required this.ladungen,
    required this.ruhe,
    required this.orte,
  });

  static const leer = Bestand(ladungen: [], ruhe: [], orte: []);

  bool get istLeer => ladungen.isEmpty && ruhe.isEmpty;

  int get punkte =>
      ruhe.length + ladungen.fold(0, (summe, l) => summe + l.punkte.length);

  /// Nur, was ab [von] gemessen wurde. Ladungen zaehlen nach ihrem Beginn.
  Bestand ab(DateTime? von) {
    if (von == null) return this;
    return Bestand(
      ladungen: [
        for (final l in ladungen)
          if (l.punkte.isNotEmpty && !l.punkte.first.zeit.isBefore(von)) l,
      ],
      ruhe: [
        for (final p in ruhe)
          if (!p.zeit.isBefore(von)) p,
      ],
      orte: [
        for (final o in orte)
          if (!o.zeit.isBefore(von)) o,
      ],
    );
  }

  /// Die rohe Ladung mit dieser Datenbank-Kennung.
  Session? ladung(int id) {
    for (final l in ladungen) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Alle Punkte eines Kalendertages, Ladungen und Leerlauf zusammen, mit der
  /// Ladeart der Ladung (0 im Leerlauf).
  List<Tagespunkt> tag(DateTime tag) {
    final von = DateTime(tag.year, tag.month, tag.day);
    final bis = von.add(const Duration(days: 1));
    bool drin(DateTime z) => !z.isBefore(von) && z.isBefore(bis);

    final ergebnis = <Tagespunkt>[
      for (final p in ruhe)
        if (drin(p.zeit)) Tagespunkt(p, 0, null),
      for (final (i, l) in ladungen.indexed)
        if (l.punkte.isNotEmpty &&
            !l.punkte.last.zeit.isBefore(von) &&
            l.punkte.first.zeit.isBefore(bis))
          for (final p in l.punkte)
            // CSV-Ladungen haben keine Kennung; eine negative haelt sie
            // trotzdem auseinander.
            if (drin(p.zeit)) Tagespunkt(p, l.typ, l.id ?? -(i + 1)),
    ]..sort((a, b) => a.punkt.zeit.compareTo(b.punkt.zeit));
    return ergebnis;
  }

  /// Erster und letzter Tag mit Daten.
  (DateTime, DateTime)? get zeitraum {
    DateTime? erst;
    DateTime? letzt;
    void sehen(DateTime z) {
      if (erst == null || z.isBefore(erst!)) erst = z;
      if (letzt == null || z.isAfter(letzt!)) letzt = z;
    }

    if (ruhe.isNotEmpty) {
      sehen(ruhe.first.zeit);
      sehen(ruhe.last.zeit);
    }
    for (final l in ladungen) {
      if (l.punkte.isEmpty) continue;
      sehen(l.punkte.first.zeit);
      sehen(l.punkte.last.zeit);
    }
    return erst == null ? null : (erst!, letzt!);
  }
}

/// Ein Punkt im Tagesverlauf.
class Tagespunkt {
  final Messpunkt punkt;

  /// Ladeart, 0 im Leerlauf.
  final int typ;

  /// Ladung in der Datenbank, `null` im Leerlauf. Negativ bei CSV-Daten —
  /// dann nur zum Unterscheiden, nicht zum Nachschlagen.
  final int? ladungId;

  const Tagespunkt(this.punkt, this.typ, this.ladungId);

  bool get laedt => typ > 0;
}
