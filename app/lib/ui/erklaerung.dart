import 'package:flutter/material.dart';

import 'gestaltung.dart';

/// Erklärungen zu den Diagrammen, in Alltagssprache.
///
/// Die Diagramme tragen Fachbegriffe wie ΔT, Throttling oder Quartilband. Wer
/// die Daten selbst erhoben hat, kennt sie — wer die App neu installiert,
/// nicht. Statt die Begriffe zu vermeiden (sie sind präzise und stehen so auch
/// in der Auswertung am PC) erklärt jede Karte auf Wunsch, was dort zu sehen
/// ist und was man daraus ablesen kann.
class Erklaerung {
  final String titel;

  /// Was man sieht.
  final String was;

  /// Was man daraus schließen kann — der eigentliche Nutzen.
  final String bedeutung;

  const Erklaerung({
    required this.titel,
    required this.was,
    required this.bedeutung,
  });

  static const temperatur = Erklaerung(
    titel: 'Temperaturanstieg',
    was:
        'Für jedes Ladegerät der typische Temperaturverlauf: Wie viel wärmer '
        'wird der Akku nach 10, 30 oder 60 Minuten Laden? Gezeigt wird der '
        'Median — also der mittlere Verlauf, bei dem einzelne Ausreißer nicht '
        'durchschlagen.',
    bedeutung:
        'Verglichen wird bewusst der Anstieg (ΔT) und nicht die '
        'absolute Temperatur. Im Sommer startet der Akku ohnehin wärmer; ein '
        'Ladegerät dafür verantwortlich zu machen, wäre unfair. Je flacher die '
        'Kurve, desto schonender lädt das Gerät.\n\n'
        'Der Schalter „Quartilband" blendet ein, wo die mittleren 50 % aller '
        'Ladungen lagen. Ein schmales Band heißt: Das Ladegerät verhält sich '
        'immer gleich. Ein breites Band heißt, dass es stark schwankt — dann '
        'sagt der mittlere Verlauf allein wenig aus.',
  );

  static const strom = Erklaerung(
    titel: 'Ladestrom',
    was: 'Wie viel Strom in den Akku fließt, über die Ladedauer.',
    bedeutung:
        'Mehr Strom lädt schneller, erzeugt aber auch mehr Wärme. '
        'Negative Werte bedeuten, dass das Gerät gerade mehr verbraucht, als '
        'der Lader liefert — etwa wenn der Bildschirm an ist.',
  );

  static const ladefortschritt = Erklaerung(
    titel: 'Ladefortschritt',
    was:
        'Wie viele Prozentpunkte nach einer bestimmten Zeit dazugekommen '
        'sind.',
    bedeutung:
        'Die direkte Antwort auf „Welches Ladegerät ist schneller?" — '
        'und zusammen mit der Temperaturkurve die Antwort auf die '
        'interessantere Frage: Ist das schnellere auch das heißere?',
  );

  static const throttling = Erklaerung(
    titel: 'Drosseln bei Wärme',
    was:
        'Der Ladestrom, aufgetragen über der Akkutemperatur statt über der '
        'Zeit.',
    bedeutung:
        'Wird der Akku zu warm, drosselt das Handy das Laden zum '
        'Schutz — die Kurve knickt dann nach unten ab. Genau deshalb kann ein '
        'stark heizendes Ladegerät am Ende langsamer sein als ein kühleres, '
        'obwohl es mit mehr Leistung anfängt.',
  );

  static const ladekurve = Erklaerung(
    titel: 'Ladekurve',
    was: 'Der Ladestrom in Abhängigkeit vom Ladestand.',
    bedeutung:
        'Jeder Akku wird gegen Ende langsamer geladen — das schont ihn '
        'und ist normal. Hier sieht man, ab welchem Ladestand das beginnt.',
  );

  static const vergleich = Erklaerung(
    titel: 'Kennzahlen im Vergleich',
    was:
        'Für jedes Ladegerät die Verteilung über alle Ladungen: Der Kasten '
        'umfasst die mittleren 50 %, der Strich darin ist der Median, die '
        'Striche außen reichen bis zu den üblichen Extremwerten.',
    bedeutung:
        'Zwei Ladegeräte können denselben Mittelwert haben und sich '
        'trotzdem sehr unterschiedlich verhalten. Die Breite des Kastens zeigt, '
        'wie verlässlich der Wert ist.',
  );

  static const zeitverlauf = Erklaerung(
    titel: 'Alle Ladungen im Zeitverlauf',
    was: 'Ein Punkt je Ladung, aufgetragen über dem Kalenderdatum.',
    bedeutung:
        'Zeigt Veränderungen über Monate: Im Sommer liegen die Punkte '
        'höher, weil der Akku wärmer startet. Auch ein Wechsel des Ladegeräts '
        'ist hier gut zu erkennen.',
  );

  static const leistung = Erklaerung(
    titel: 'Ladeleistung',
    was:
        'Wie viel Leistung in Watt tatsächlich im Akku ankommt, aufgetragen '
        'über dem Ladestand.',
    bedeutung:
        'Der Ladestrom allein täuscht: Bei gleichem Strom kommt bei '
        '4,2 V mehr an als bei 3,6 V. Erst die Leistung macht zwei Ladegeräte '
        'wirklich vergleichbar — und zeigt, wie weit ein Gerät von dem '
        'entfernt bleibt, was auf seiner Verpackung steht.\n\n'
        'Angezeigt werden nur Ladungen, bei denen die Spannung mitgemessen '
        'wurde. Aufzeichnungen vor August 2026 haben sie noch nicht.',
  );

  static const waermeProStrom = Erklaerung(
    titel: 'Erwärmung bei gleichem Strom',
    was:
        'Die Erwärmung seit Ladebeginn, aufgetragen über dem Ladestrom. Je '
        'Ladegerät eine Kurve, jeder Punkt der Median aller Messpunkte in '
        'diesem Strombereich.',
    bedeutung:
        'Das ist der Vergleich, den die Temperaturkurve über der Zeit '
        'nicht leisten kann. Dort wird ein schnelles Ladegerät zwangsläufig '
        'wärmer — es schickt ja mehr Strom. Erst wenn der Strom auf der '
        'x-Achse steht, vergleichst du gleiches mit gleichem: Was an '
        'Unterschied übrig bleibt, kommt aus Kühlung und Wirkungsgrad.\n\n'
        'Liegt eine Kurve durchgehend tiefer, heizt dieses Gerät bei gleicher '
        'Belastung weniger. Genau hier muss sich ein Ladepad mit Lüfter '
        'zeigen — anders als bei der Abkühlung nach dem Abstecken, wo das '
        'Gerät gar nicht mehr auf dem Pad liegt.\n\n'
        'Wichtig für das Lesen: Vergleiche die Kurven **senkrecht**, bei '
        'gleichem Strom. Dass sie nach rechts abfallen, heißt nicht, dass '
        'mehr Strom kühler wäre — es ist der Ablauf einer Ladung. Viel Strom '
        'fließt am Anfang, wenn sich noch keine Wärme angesammelt hat; gegen '
        'Ende sinkt der Strom, während die Wärme im Gerät steckt.\n\n'
        'Zwei Einschränkungen. Verglichen werden kann nur, wo sich die '
        'Strombereiche überlappen; wo nur ein Gerät Punkte hat, steht seine '
        'Kurve allein. Und ein Gerät, das lange bei mittlerem Strom lädt, '
        'erscheint etwas wärmer als eines, das denselben Strom nur kurz '
        'anlegt.\n\n'
        'Messpunkte ab 80 % Ladestand fehlen: Dort fällt der Strom von '
        'selbst, während die Wärme noch im Gerät steckt, und die Punkte '
        'landeten fälschlich links in der Kurve.',
  );

  static const abkuehlung = Erklaerung(
    titel: 'Abkühlung nach dem Laden',
    was:
        'Wie schnell der Akku nach dem Abstecken wieder auf '
        'Umgebungstemperatur kommt, ausgedrückt als Zeitkonstante in Minuten.',
    bedeutung:
        'Die Zeitkonstante ist die Zeit, in der der Abstand zur '
        'Umgebung auf gut ein Drittel fällt. Ein kleiner Wert heißt: Die Wärme '
        'kommt schnell wieder heraus. Genau hier muss sich ein Ladepad mit '
        'Lüfter beweisen — beim Aufheizen kann es noch mithalten, beim '
        'Abkühlen zeigt sich, ob die Kühlung wirklich etwas bringt.\n\n'
        'Gerechnet wird nur über Phasen mit ausgeschaltetem Bildschirm. Wird '
        'das Gerät benutzt, heizt es sich selbst, und man würde nicht mehr die '
        'Abkühlung messen.',
  );

  static const waerme = Erklaerung(
    titel: 'Wärme nach Ursache',
    was:
        'Wie viele Minuten am Tag der Akku über einer Temperaturschwelle lag '
        '— getrennt danach, ob dabei geladen wurde, der Bildschirm an war oder '
        'keines von beidem.',
    bedeutung:
        'Das ist die ehrliche Antwort auf die Frage, um die es der App '
        'geht. Wärme lässt den Akku altern, aber geladen wird nur zwei bis '
        'vier Stunden am Tag. Wenn der größere Teil der Wärme beim Benutzen '
        'oder einfach durch die Umgebung anfällt, bringt das beste Ladegerät '
        'weniger als gedacht.\n\n'
        'Liegt beides gleichzeitig an, zählt es als Laden — das ist die '
        'Ursache, die sich mit einem anderen Gerät ändern ließe.',
  );

  static const bildschirm = Erklaerung(
    titel: 'Bildschirm beim Laden',
    was:
        'Der typische Ladestrom bei eingeschaltetem und bei ausgeschaltetem '
        'Bildschirm, je Ladegerät.',
    bedeutung:
        'Was gemessen wird, ist der Strom in den Akku — nicht das, was '
        'das Ladegerät liefert. Was das Handy gerade selbst verbraucht, geht '
        'davon ab. Bei eingeschaltetem Bildschirm kann an einem schwachen Pad '
        'sogar ein negativer Wert stehen: Dann zieht das Gerät mehr, als '
        'hereinkommt, und der Akku entlädt sich trotz Ladegerät.',
  );

  static const tabelle = Erklaerung(
    titel: 'Die Tabellenspalten',
    was:
        'n — Anzahl der ausgewerteten Ladungen.\n'
        'Dauer — wie lange eine Ladung typischerweise dauerte.\n'
        'Strom — mittlerer Ladestrom.\n'
        'Rate — Ladegeschwindigkeit in Prozentpunkten pro Stunde.\n'
        'T Start — Akkutemperatur zu Beginn.\n'
        'ΔT max — stärkste Erwärmung während der Ladung.\n'
        'Aufheiz. — wie schnell die Temperatur anfangs stieg.\n'
        '> 40 °C — Minuten oberhalb von 40 °C.',
    bedeutung:
        'Alle Werte sind Mediane: der typische Fall, unbeeinflusst von '
        'einzelnen Ausreißern. Ein einzelner heißer Sommertag verzerrt die '
        'Tabelle also nicht.',
  );

  static const einzelsession = Erklaerung(
    titel: 'Einzelne Ladung',
    was:
        'Der tatsächlich gemessene Verlauf dieser einen Ladung, mit dem '
        'typischen Verlauf desselben Ladegeräts in Grau daneben.',
    bedeutung:
        'So lässt sich beurteilen, ob diese Ladung normal verlief oder '
        'auffällig war — etwa weil das Gerät nebenbei benutzt wurde oder in '
        'der Sonne lag.',
  );

  /// Zeigt die Erklärung als Blatt von unten.
  void zeigen(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (blattKontext) {
        final f = Flaechen.von(blattKontext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titel,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: f.tinte,
                  ),
                ),
                const SizedBox(height: 14),
                _Absatz(ueberschrift: 'Was zu sehen ist', text: was),
                const SizedBox(height: 12),
                _Absatz(ueberschrift: 'Was das bedeutet', text: bedeutung),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Absatz extends StatelessWidget {
  final String ueberschrift;
  final String text;

  const _Absatz({required this.ueberschrift, required this.text});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ueberschrift.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            color: f.gedaempft,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          style: TextStyle(fontSize: 14, color: f.tinteZweit, height: 1.5),
        ),
      ],
    );
  }
}

/// Kleine Schaltfläche, die eine [Erklaerung] öffnet.
class ErklaerungKnopf extends StatelessWidget {
  final Erklaerung erklaerung;

  const ErklaerungKnopf({super.key, required this.erklaerung});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.help_outline, size: 18),
      color: Flaechen.von(context).gedaempft,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      tooltip: 'Was zeigt das?',
      onPressed: () => erklaerung.zeigen(context),
    );
  }
}
