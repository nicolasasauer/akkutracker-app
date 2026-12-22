import 'package:flutter/material.dart';

import '../analyse/laufende_ladung.dart';
import '../model/kennzahlen.dart';
import '../model/messpunkt.dart';
import '../zustand/app_daten.dart';
import 'erklaerung.dart';
import 'gestaltung.dart';
import 'session_seite.dart';

/// Kennzahl-Kachel wie die `StatCard` im Auto Tracker: farbiges Symbol,
/// Bezeichnung, grosser Wert, Zusatzzeile.
class StatKarte extends StatelessWidget {
  final IconData symbol;
  final Color farbe;
  final String bezeichnung;
  final String wert;
  final String? zusatz;
  final VoidCallback? aufTippen;

  const StatKarte({
    super.key,
    required this.symbol,
    required this.farbe,
    required this.bezeichnung,
    required this.wert,
    this.zusatz,
    this.aufTippen,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: aufTippen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: farbe.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(symbol, size: 18, color: farbe),
                  ),
                  const Spacer(),
                  if (aufTippen != null)
                    Icon(Icons.chevron_right, size: 18, color: s.outline),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                bezeichnung,
                style: t.bodySmall?.copyWith(color: s.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                wert,
                style: t.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (zusatz != null)
                Text(
                  zusatz!,
                  style: t.bodySmall?.copyWith(color: s.onSurfaceVariant),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Zwei Kacheln nebeneinander, auf breiten Displays vier.
class KachelRaster extends StatelessWidget {
  final List<Widget> kacheln;
  const KachelRaster({super.key, required this.kacheln});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, z) {
        final spalten = z.maxWidth > 560 ? 4 : 2;
        final breite = (z.maxWidth - (spalten - 1) * 10) / spalten;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final k in kacheln) SizedBox(width: breite, child: k),
          ],
        );
      },
    );
  }
}

/// Einheitlicher Rahmen fuer jeden Diagrammblock.
class Abschnitt extends StatelessWidget {
  final String titel;
  final String? hinweis;
  final Widget kind;
  final Widget? kopfzeile;

  /// Ausfuehrliche Erklaerung hinter dem Fragezeichen.
  final Erklaerung? erklaerung;

  const Abschnitt({
    super.key,
    required this.titel,
    required this.kind,
    this.hinweis,
    this.kopfzeile,
    this.erklaerung,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      titel,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (erklaerung != null)
                    ErklaerungKnopf(erklaerung: erklaerung!),
                  ?kopfzeile,
                ],
              ),
              if (hinweis != null) ...[
                const SizedBox(height: 2),
                Text(
                  hinweis!,
                  style: TextStyle(fontSize: 12, color: s.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 10),
              kind,
            ],
          ),
        ),
      ),
    );
  }
}

/// Farbpunkt eines Ladegeraets.
class Farbpunkt extends StatelessWidget {
  final Color farbe;
  final double groesse;
  const Farbpunkt(this.farbe, {super.key, this.groesse = 10});

  @override
  Widget build(BuildContext context) => Container(
    width: groesse,
    height: groesse,
    decoration: BoxDecoration(color: farbe, shape: BoxShape.circle),
  );
}

/// Leerer Zustand: eine Einladung, keine Entschuldigung.
class LeerHinweis extends StatelessWidget {
  final IconData symbol;
  final String titel;
  final String text;
  final Widget? aktion;

  const LeerHinweis({
    super.key,
    required this.symbol,
    required this.titel,
    required this.text,
    this.aktion,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(symbol, size: 44, color: s.outline),
            const SizedBox(height: 14),
            Text(
              titel,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: s.onSurfaceVariant, height: 1.4),
            ),
            if (aktion != null) ...[const SizedBox(height: 18), aktion!],
          ],
        ),
      ),
    );
  }
}

/// Oeffnet den Verlauf einer Ladung.
///
/// Hat die Auswertung Kennzahlen dazu, kommen die mit typischer Kurve; ist
/// die Ladung zu kurz fuer die Auswertung, wird sie wie eine laufende einzeln
/// gerechnet.
void ladungOeffnen(
  BuildContext context,
  AppDaten daten, {
  Kennzahlen? kennzahl,
  Session? roh,
}) {
  final ergebnis = daten.ergebnis;
  Kennzahlen? k = kennzahl;
  Session? session = k == null ? null : ergebnis?.sessionZu(k);

  if (k == null && roh != null && ergebnis != null) {
    for (var i = 0; i < ergebnis.auswertung.sessions.length; i++) {
      final s = ergebnis.auswertung.sessions[i];
      if (roh.id != null
          ? s.id == roh.id
          : s.punkte.first.zeit == roh.punkte.first.zeit) {
        k = ergebnis.auswertung.kennzahlen[i];
        session = s;
        break;
      }
    }
  }

  String? hinweis;
  if (k == null && roh != null) {
    final einzeln = laufendeLadung(roh.punkte, roh.typ);
    if (einzeln == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Zu wenige Messpunkte für einen Verlauf.'),
        ),
      );
      return;
    }
    k = einzeln.kennzahlen;
    session = einzeln.session;
    hinweis =
        'Diese Ladung geht nicht in die Auswertung ein — sie ist kürzer als '
        '5 Minuten oder hat Lücken. Die Zahlen gelten nur für sie allein.';
  }
  if (k == null || session == null) return;

  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SessionSeite(
        kennzahlen: k!,
        session: session!,
        name: daten.name(k.typ),
        farbe: ladeartFarbe(k.typ, Theme.of(context).brightness),
        typisch: ergebnis?.kurveVon(k.typ),
        hinweis: hinweis,
      ),
    ),
  );
}
