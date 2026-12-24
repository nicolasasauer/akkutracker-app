/// Das Nutzungsprofil: wie mit dem Akku umgegangen wird.
///
/// Bewusst ohne Gesamtnote. Jeder Faktor steht mit seiner Zahl, seiner
/// Einordnung und dem Grund da, warum er zaehlt — die Gewichtung gegeneinander
/// ist nicht belegt, und eine Punktzahl daraus waere erfunden.
library;

import 'package:flutter/material.dart';

import '../analyse/kapazitaet.dart';
import '../analyse/nutzung.dart';
import '../analyse/verbrauch.dart';
import 'format.dart';
import 'gestaltung.dart';
import 'hebel_karte.dart';
import 'kapazitaet_karte.dart';
import 'monats_karte.dart';
import 'verbrauch_karte.dart';

class NutzungSeite extends StatelessWidget {
  final Nutzungsprofil profil;

  /// Laeuft die Leerlaufaufzeichnung? Entscheidet, was bei magerer Abdeckung
  /// als Rat dasteht.
  final bool ruheAn;

  final Kapazitaet kapazitaet;
  final Verbrauch verbrauch;
  final int? nennMah;
  final VoidCallback aufNennkapazitaet;

  /// Name eines Ladegeraets.
  final String Function(int typ) name;

  /// Ohne eigene Seite, als Bereich der Auswertung.
  final bool eingebettet;

  const NutzungSeite({
    super.key,
    required this.profil,
    required this.ruheAn,
    required this.kapazitaet,
    required this.verbrauch,
    required this.nennMah,
    required this.aufNennkapazitaet,
    required this.name,
    this.eingebettet = false,
  });

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final liste = ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        HebelKarte(profil: profil, name: name),
        _Abdeckung(profil: profil, ruheAn: ruheAn),
        const SizedBox(height: 10),

        KapazitaetKarte(
          kapazitaet: kapazitaet,
          nennMah: nennMah,
          aufNennkapazitaet: aufNennkapazitaet,
        ),

        VerbrauchKarte(
          verbrauch: verbrauch,
          kapazitaetMah: kapazitaet.aktuellMah,
        ),

        _Faktor(
          titel: 'Wärmebelastung',
          wert: '${zahl(profil.effektiveTemperaturC)} °C',
          unterzeile:
              'effektiv · im Mittel gemessen '
              '${zahl(profil.mittlereTemperaturC)} °C',
          einordnung: profil.temperaturEinordnung,
          erklaerung:
              'Die Temperatur, die durchgehend anliegen müsste, um denselben '
              'Verschleiß zu ergeben wie dein tatsächlicher Verlauf. Sie '
              'liegt über dem einfachen Mittelwert, weil warme Phasen '
              'überproportional zählen: Pro 10 °C etwa doppelte '
              'Alterungsrate.\n\n'
              'Unter etwa 25 °C wird es übrigens nicht beliebig besser — '
              'beim Laden in der Kälte kann sich Lithium metallisch '
              'abscheiden statt einzulagern. Das Minimum liegt ungefähr bei '
              'Raumtemperatur.',
        ),

        _Faktor(
          titel: 'Zeit bei hohem Ladestand',
          wert: '${zahl(profil.anteilHoherLadestand * 100, dez: 0)} %',
          unterzeile:
              'der erfassten Zeit über '
              '${zahl(hoherLadestandProzent, dez: 0)} %',
          einordnung: profil.ladestandEinordnung,
          erklaerung:
              'Ein voller Akku altert auch im Liegen schneller als ein halb '
              'voller — das ist der größte Hebel neben der Temperatur, und '
              'der Grund, warum Hersteller einen Ladeschutz bei 80 % '
              'anbieten. Entscheidend ist nicht, ob du auf 100 % lädst, '
              'sondern wie lange es dort bleibt.',
          zusatz: _Ladestandsbalken(profil: profil),
        ),

        _Faktor(
          titel: 'Zeit bei niedrigem Ladestand',
          wert: '${zahl(profil.anteilNiedrigerLadestand * 100, dez: 0)} %',
          unterzeile:
              'der erfassten Zeit unter '
              '${zahl(niedrigerLadestandProzent, dez: 0)} %',
          erklaerung:
              'Bewusst ohne Bewertung: Beim Liegen altert ein fast leerer '
              'Akku langsamer als ein voller. Belastend ist eher der Weg '
              'dorthin — tiefe Entladungen verbrauchen mehr Lebensdauer als '
              'flache, siehe „Entladetiefe".\n\n'
              'Im Alltag spürbar ist etwas anderes: Mit wenig Ladung bricht '
              'die Spannung unter Last stärker ein. Gealterte Akkus schalten '
              'das Gerät dann manchmal ab, obwohl noch Prozente angezeigt '
              'werden. Ganz leer wird die Zelle dabei nicht, davor schützt '
              'die Elektronik.',
          zusatz: profil.entladungen.isEmpty
              ? null
              : _Tiefstaende(profil: profil),
        ),

        _Faktor(
          titel: 'Umschlag',
          wert: zahl(profil.vollladungenProJahr, dez: 0),
          unterzeile:
              'Vollladungen pro Jahr · gemessen '
              '${zahl(profil.vollladungen, dez: 1)} in '
              '${zahl(profil.tage, dez: 0)} Tagen',
          einordnung: profil.umschlagEinordnung,
          erklaerung:
              'Gezählt wird, was hinzukommt: 100 Prozentpunkte sind eine '
              'Vollladung, egal ob am Stück oder in vier Etappen. Zwei '
              'Ladungen von 40 auf 90 % zählen zusammen als eine.\n\n'
              'Hochgerechnet wird über die Kalendertage. Pausen in der '
              'Aufzeichnung von mehr als '
              '${zahl(maxPauseTage, dez: 0)} Tagen zählen nicht mit.',
        ),

        if (profil.medianEntladetiefe != null)
          _Faktor(
            titel: 'Entladetiefe',
            wert: '${zahl(profil.medianEntladetiefe, dez: 0)} %',
            unterzeile:
                'typisch je Entladung · '
                '${profil.entladungen.length} ausgewertet',
            einordnung: profil.entladetiefeEinordnung!,
            erklaerung:
                'Wie weit der Akku zwischen zwei Ladungen herunterkommt. '
                'Flache Zyklen sind deutlich schonender als tiefe: Dieselbe '
                'Gesamtmenge in kleinen Portionen kostet weniger Lebensdauer '
                'als wenige volle Durchläufe.',
          ),

        if (profil.cRateHoch != null)
          _Faktor(
            titel: 'Ladeleistung',
            wert: '${zahl(profil.cRateHoch, dez: 2)} C',
            unterzeile:
                'die schnellsten Ladungen · typisch '
                '${zahl(profil.cRateMedian, dez: 2)} C',
            einordnung: profil.ladeleistungEinordnung!,
            erklaerung:
                '1 C heißt: in einer Stunde von 0 auf 100 %. Gemessen wird '
                'unterhalb von 80 %, weil jedes Gerät darüber von selbst '
                'drosselt — diese Phase sagt nichts über die Ladeleistung, '
                'die du dir ausgesucht hast.\n\n'
                'Hohe Raten heizen und altern stärker. Der Zusammenhang ist '
                'aber weniger scharf als bei Temperatur und Ladestand.',
          ),

        if (profil.ladeStunden > 1)
          _Faktor(
            titel: 'Laden bei ungünstiger Temperatur',
            wert:
                '${zahl(profil.ladenZuKaltAnteil * 100, dez: 0)} % / '
                '${zahl(profil.ladenZuWarmAnteil * 100, dez: 0)} %',
            unterzeile:
                'der Ladezeit unter '
                '${zahl(zuKaltLadenC, dez: 0)} °C bzw. über '
                '${zahl(zuWarmLadenC, dez: 0)} °C',
            einordnung:
                profil.ladenZuKaltAnteil + profil.ladenZuWarmAnteil < 0.05
                ? Einordnung.schonend
                : (profil.ladenZuKaltAnteil + profil.ladenZuWarmAnteil < 0.2
                      ? Einordnung.ueblich
                      : Einordnung.erhoeht),
            erklaerung:
                'Laden in der Kälte ist der unangenehmere der beiden Fälle: '
                'Unter etwa 10 °C kann sich Lithium metallisch auf der Anode '
                'ablagern statt einzulagern, und das ist nicht umkehrbar. '
                'Warm zu laden kostet Lebensdauer, ist aber allmählich.',
          ),

        if (profil.monate.length >= 3) MonatsKarte(monate: profil.monate),

        const SizedBox(height: 18),
        Text(
          'Was hier nicht steht',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: f.tinte,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Keine gemessene Kapazität: Der Wert oben ist eine Schätzung aus '
          'der Anzeige des Geräts. Genau wüsste es nur ein Labor, das den '
          'Akku einmal ganz entlädt.\n\n'
          'Und keine Gesamtnote. Wie die Faktoren gegeneinander zu '
          'gewichten sind, ist nicht belegt; eine Punktzahl daraus wäre '
          'ausgedacht.',
          style: TextStyle(fontSize: 12.5, color: f.gedaempft, height: 1.5),
        ),
        const SizedBox(height: 14),
        Text(
          'Die Einordnungen orientieren sich an der Alterungsforschung zu '
          'Lithium-Ionen-Zellen — unter anderem Waldmann u. a. (J. Power '
          'Sources 262, 2014) zur Temperatur und Keil u. a. (J. '
          'Electrochem. Soc. 163, 2016) zum Ladestand. Die Schwellen sind '
          'bewusst grob: Eine feinere Abstufung wäre Scheingenauigkeit.',
          style: TextStyle(fontSize: 11.5, color: f.gedaempft, height: 1.5),
        ),
      ],
    );
    return eingebettet
        ? liste
        : Scaffold(
            appBar: AppBar(title: const Text('Umgang mit dem Akku')),
            body: liste,
          );
  }
}

/// Wie viel des Zeitraums die Messpunkte wirklich abdecken.
class _Abdeckung extends StatelessWidget {
  final Nutzungsprofil profil;
  final bool ruheAn;

  const _Abdeckung({required this.profil, required this.ruheAn});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final farben = Theme.of(context).colorScheme;
    final anteil = profil.abdeckung;
    final duenn = anteil < 0.5;

    return Card(
      color: duenn ? farben.errorContainer.withValues(alpha: 0.3) : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${zahl(anteil * 100, dez: 0)} % der Zeit erfasst',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: f.tinte,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${zahl(profil.erfassteStunden, dez: 0)} von '
              '${zahl(profil.zeitraumStunden, dez: 0)} Stunden · davon '
              '${zahl(profil.ladeStunden, dez: 0)} h am Ladegerät',
              style: TextStyle(fontSize: 12.5, color: f.tinteZweit),
            ),
            const SizedBox(height: 8),
            Text(
              duenn && !ruheAn
                  ? 'Ohne „Auch ohne Ladung aufzeichnen" deckt das Profil im '
                        'Wesentlichen die Ladevorgänge ab. Alle Zahlen unten '
                        'beschreiben dann diese Zeit, nicht deinen Tag.'
                  : duenn
                  ? 'Große Lücken in der Aufzeichnung. Häufige Gründe sind '
                        'Androids Energiesparmodus und ältere Daten, die nur '
                        'Ladungen enthalten. Die Zahlen unten beziehen sich '
                        'nur auf die erfasste Zeit.'
                  : 'Lücken bis '
                        '${zahl(maxLueckeRuheMin / 60, dez: 0)} Stunden '
                        'werden überbrückt, weil Android im Schlaf kaum '
                        'Messungen zulässt. Längere zählen nicht mit.',
              style: TextStyle(
                fontSize: 12.5,
                color: f.gedaempft,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ein Faktor mit Zahl, Einordnung und Begruendung.
class _Faktor extends StatefulWidget {
  final String titel;
  final String wert;
  final String unterzeile;

  /// `null`, wenn eine Bewertung nicht zu begruenden waere.
  final Einordnung? einordnung;
  final String erklaerung;
  final Widget? zusatz;

  const _Faktor({
    required this.titel,
    required this.wert,
    required this.unterzeile,
    this.einordnung,
    required this.erklaerung,
    this.zusatz,
  });

  @override
  State<_Faktor> createState() => _FaktorState();
}

class _FaktorState extends State<_Faktor> {
  bool _offen = false;

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => setState(() => _offen = !_offen),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.titel,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: f.tinte,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.wert,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w300,
                            color: f.tinte,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.unterzeile,
                          style: TextStyle(fontSize: 12, color: f.gedaempft),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (widget.einordnung != null) ...[
                        _Marke(einordnung: widget.einordnung!),
                        const SizedBox(height: 4),
                      ],
                      Icon(
                        _offen ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: f.gedaempft,
                      ),
                    ],
                  ),
                ],
              ),
              if (widget.zusatz != null) ...[
                const SizedBox(height: 12),
                widget.zusatz!,
              ],
              if (_offen) ...[
                const SizedBox(height: 12),
                Text(
                  widget.erklaerung,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: f.tinteZweit,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Marke extends StatelessWidget {
  final Einordnung einordnung;

  const _Marke({required this.einordnung});

  @override
  Widget build(BuildContext context) {
    final farben = Theme.of(context).colorScheme;
    final (text, farbe) = switch (einordnung) {
      Einordnung.schonend => ('schonend', const Color(0xFF1B8F5A)),
      Einordnung.ueblich => ('üblich', const Color(0xFF4A7BB5)),
      Einordnung.erhoeht => ('erhöht', const Color(0xFFC97A00)),
      Einordnung.unguenstig => ('ungünstig', farben.error),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: farbe.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: farbe,
        ),
      ),
    );
  }
}

/// Die Zeitverteilung ueber die Ladestandsbereiche als Band.
class _Ladestandsbalken extends StatelessWidget {
  final Nutzungsprofil profil;

  const _Ladestandsbalken({required this.profil});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final gesamt = profil.ladestand.fold(0.0, (s, e) => s + e.stunden);
    if (gesamt <= 0) return const SizedBox.shrink();

    // Von kuehl nach warm: Je hoeher der Ladestand, desto teurer die Zeit.
    const farben = [
      Color(0xFF7FA8D0),
      Color(0xFF1B8F5A),
      Color(0xFF6FA84A),
      Color(0xFFC97A00),
      Color(0xFFB4472E),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 12,
            child: Row(
              // Ohne stretch bekommt eine ColoredBox die Hoehe ihres Kindes,
              // und das ist hier null — das Band waere unsichtbar. Genau
              // dieser Fehler ist in dieser App schon einmal aufgetreten.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < profil.ladestand.length; i++)
                  if (profil.ladestand[i].stunden > 0)
                    Expanded(
                      flex: (profil.ladestand[i].stunden / gesamt * 1000)
                          .round()
                          .clamp(1, 1000),
                      child: ColoredBox(
                        color: farben[i],
                        child: const SizedBox(width: double.infinity),
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (var i = 0; i < profil.ladestand.length; i++)
              if (profil.ladestand[i].stunden > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: farben[i],
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${zahl(profil.ladestand[i].von, dez: 0)}–'
                      '${zahl(profil.ladestand[i].bis - 1, dez: 0)} % · '
                      '${zahl(profil.ladestand[i].stunden / gesamt * 100, dez: 0)} %',
                      style: TextStyle(fontSize: 11.5, color: f.gedaempft),
                    ),
                  ],
                ),
          ],
        ),
      ],
    );
  }
}

/// Wie oft eine Entladung unter 20, 10 und 5 % endete.
class _Tiefstaende extends StatelessWidget {
  final Nutzungsprofil profil;

  const _Tiefstaende({required this.profil});

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final gesamt = profil.entladungen.length;
    final stil = TextStyle(fontSize: 12, color: f.tinteZweit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'So weit runter gingen deine $gesamt Entladungen',
          style: TextStyle(fontSize: 12, color: f.gedaempft),
        ),
        const SizedBox(height: 6),
        for (final schwelle in tiefstandSchwellen)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text('unter ${zahl(schwelle, dez: 0)} %', style: stil),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: profil.entladungenUnter(schwelle) / gesamt,
                      minHeight: 8,
                      color: const Color(0xFF7FA8D0),
                      backgroundColor: f.raster,
                    ),
                  ),
                ),
                SizedBox(
                  width: 88,
                  child: Text(
                    '${profil.entladungenUnter(schwelle)} · '
                    '${zahl(profil.entladungenUnter(schwelle) / gesamt * 100, dez: 0)} %',
                    textAlign: TextAlign.end,
                    style: stil,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
