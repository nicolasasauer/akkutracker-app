import 'package:flutter/material.dart';

import '../analyse/nutzung.dart';
import 'format.dart';
import 'gestaltung.dart';

/// Der auffaelligste Faktor als ein konkreter Satz, mit einem Vorschlag.
class HebelKarte extends StatelessWidget {
  final Nutzungsprofil profil;
  final String Function(int typ) name;

  const HebelKarte({super.key, required this.profil, required this.name});

  static String _p(double anteil) => '${zahl(anteil * 100, dez: 0)} %';

  (String, String) _texte() {
    switch (profil.groessterHebel) {
      case null:
        return (
          'Nichts Auffälliges',
          'Wärme, Ladestand, Entladetiefe und Ladeleistung liegen im '
              'üblichen Bereich.',
        );
      case Hebel.waerme:
        if (!profil.laedtWarm) {
          return (
            'Wärme außerhalb des Ladens',
            'Dein Akku ist im Mittel '
                '${zahl(profil.mittlereTemperaturC)} °C warm, geladen wird '
                'aber meist kühl. Häufige Gründe sind Sonne, eine '
                'Autohalterung oder lange Nutzung unter Last.',
          );
        }
        final satz =
            '${_p(profil.ladenZuWarmAnteil)} deiner Ladezeit liegt über '
            '${zahl(zuWarmLadenC, dez: 0)} °C.';
        final w = profil.ladewaerme;
        // Erst ein deutlicher Abstand macht aus dem Vergleich einen Rat.
        if (w.length >= 2 && w.first.warmAnteil - w.last.warmAnteil >= 0.15) {
          return (
            'Kühler laden',
            '$satz Am wärmsten wird es mit „${name(w.first.typ)}" '
                '(${_p(w.first.warmAnteil)}), am kühlsten mit '
                '„${name(w.last.typ)}" (${_p(w.last.warmAnteil)}).',
          );
        }
        return (
          'Kühler laden',
          '$satz Langsameres Laden und eine freie Rückseite ohne Hülle '
              'helfen meist am meisten.',
        );
      case Hebel.hoherLadestand:
        return (
          'Seltener voll',
          '${_p(profil.anteilHoherLadestand)} der Zeit liegt dein Akku über '
              '${zahl(hoherLadestandProzent, dez: 0)} %. Ein Ladeschutz bei '
              '80 % in den Android-Einstellungen senkt das am einfachsten.',
        );
      case Hebel.entladetiefe:
        return (
          'Früher nachladen',
          'Eine typische Entladung geht über '
              '${zahl(profil.medianEntladetiefe, dez: 0)} Prozentpunkte. '
              'Zwei kurze Ladungen belasten den Akku weniger als eine lange.',
        );
      case Hebel.ladeleistung:
        return (
          'Langsamer laden',
          'Deine schnellsten Ladungen laufen mit '
              '${zahl(profil.cRateHoch, dez: 2)} C. Wenn Zeit ist, etwa am '
              'Schreibtisch, genügt ein schwächeres Netzteil.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final farben = Theme.of(context).colorScheme;
    final (titel, text) = _texte();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: farben.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              profil.groessterHebel == null
                  ? Icons.check_circle_outline
                  : Icons.lightbulb_outline,
              size: 22,
              color: farben.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (profil.groessterHebel != null)
                    Text(
                      'Größter Hebel',
                      style: TextStyle(fontSize: 12, color: f.tinteZweit),
                    ),
                  Text(
                    titel,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: f.tinte,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 13,
                      color: f.tinteZweit,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
