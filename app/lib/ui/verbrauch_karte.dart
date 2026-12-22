import 'package:flutter/material.dart';

import '../analyse/konstanten.dart';
import '../analyse/verbrauch.dart';
import 'format.dart';
import 'gestaltung.dart';

/// Verbrauch beim Entladen, getrennt nach Bildschirm an und aus.
class VerbrauchKarte extends StatefulWidget {
  final Verbrauch verbrauch;

  /// Geschaetzte Kapazitaet; ohne sie steht nur % pro Stunde da.
  final double? kapazitaetMah;

  const VerbrauchKarte({
    super.key,
    required this.verbrauch,
    required this.kapazitaetMah,
  });

  @override
  State<VerbrauchKarte> createState() => _VerbrauchKarteState();
}

class _VerbrauchKarteState extends State<VerbrauchKarte> {
  bool _offen = false;

  /// Unter zwei Tagen in Stunden, darueber in Tagen.
  static String _laufzeit(double stunden) => stunden < 48
      ? '${zahl(stunden, dez: stunden < 10 ? 1 : 0)} h'
      : '${zahl(stunden / 24)} Tage';

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final v = widget.verbrauch;
    final klein = TextStyle(fontSize: 12, color: f.gedaempft, height: 1.4);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Verbrauch ohne Ladegerät',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            const SizedBox(height: 3),
            if (!v.genug) ...[
              Text(
                'Noch zu wenig Leerlaufdaten. Gebraucht werden je Zustand '
                '${zahl(verbrauchMinStunden, dez: 0)} Stunden und '
                '${zahl(verbrauchMinProzent, dez: 0)} verbrauchte '
                'Prozentpunkte.',
                style: klein,
              ),
              const SizedBox(height: 4),
              Text(_stand('Bildschirm an', v.an), style: klein),
              Text(_stand('Bildschirm aus', v.aus), style: klein),
              const SizedBox(height: 6),
            ] else ...[
              Text(
                '${zahl(v.gesamt.prozentProStunde)} % pro Stunde',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w300,
                  color: f.tinte,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'im Schnitt deiner Nutzung · reicht von 100 auf 0 % etwa '
                '${_laufzeit(v.gesamt.laufzeitStunden)}',
                style: klein,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _spalte(
                      f,
                      'Bildschirm an',
                      waermeFarbe(context),
                      v.an,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _spalte(
                      f,
                      'Bildschirm aus',
                      Theme.of(context).colorScheme.primary,
                      v.aus,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _balken(context, v),
              const SizedBox(height: 6),
              Text(
                'Der Bildschirm war ${zahl(v.zeitanteilAn * 100, dez: 0)} % '
                'der Zeit an, dabei fielen ${zahl(v.anteilAn * 100, dez: 0)} % '
                'des Verbrauchs an.',
                style: TextStyle(fontSize: 12.5, color: f.tinteZweit),
              ),
            ],
            TextButton.icon(
              onPressed: () => setState(() => _offen = !_offen),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              icon: Icon(
                _offen ? Icons.expand_less : Icons.expand_more,
                size: 20,
              ),
              label: const Text('Wie wird das gerechnet?'),
            ),
            if (_offen)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Gezählt wird, um wie viele Prozent der Ladestand in welcher '
                  'Zeit fällt. Der gemessene Strom taugt für „Bildschirm aus" '
                  'nicht: Zum Ablesen muss das Handy wach sein, und wach '
                  'verbraucht es mehr als im Schlaf.\n\n'
                  '„Bildschirm an" ist alles, was dabei läuft — auch App, '
                  'Funk und Prozessor, nicht nur das Display.\n\n'
                  'Die Watt-Angabe beruht auf der geschätzten Kapazität und '
                  'ist genauso unsicher wie sie. Beim Laden lässt sich der '
                  'Verbrauch nicht bestimmen: Dort kennt die App nur, was '
                  'nach Abzug des Verbrauchs im Akku ankommt.\n\n'
                  'Den Bildschirmwechsel hält die App erst seit dieser '
                  'Version sekundengenau fest. Ältere Daten sind bis zu fünf '
                  'Minuten ungenau zugeordnet.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: f.tinteZweit,
                    height: 1.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _stand(String name, Verbrauchsanteil a) =>
      '$name: ${zahl(a.stunden)} h, ${zahl(a.prozent, dez: 0)} %';

  Widget _spalte(Flaechen f, String name, Color farbe, Verbrauchsanteil a) {
    final watt = a.leistungW(widget.kapazitaetMah, akkuSpannungV);
    final klein = TextStyle(fontSize: 12, color: f.gedaempft, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: farbe, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                name,
                style: TextStyle(fontSize: 12, color: f.tinteZweit),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '${zahl(a.prozentProStunde)} %/h',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: f.tinte,
          ),
        ),
        if (watt != null)
          Text('ca. ${zahl(watt, dez: watt < 1 ? 2 : 1)} W', style: klein),
        Text('reicht ${_laufzeit(a.laufzeitStunden)}', style: klein),
        Text('aus ${zahl(a.stunden, dez: 0)} h Messung', style: klein),
      ],
    );
  }

  /// Anteil am Verbrauch als Band.
  Widget _balken(BuildContext context, Verbrauch v) {
    final an = (v.anteilAn * 1000).round().clamp(1, 999);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 12,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: an,
              child: ColoredBox(color: waermeFarbe(context)),
            ),
            const SizedBox(width: 2),
            Expanded(
              flex: 1000 - an,
              child: ColoredBox(color: Theme.of(context).colorScheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}
