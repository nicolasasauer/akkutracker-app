import 'package:akku_auswertung/model/bestand.dart';
import 'package:akku_auswertung/model/messpunkt.dart';
import 'package:akku_auswertung/ui/diagramme/linien_diagramm.dart';
import 'package:akku_auswertung/ui/diagramme/tagesdiagramm.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:akku_auswertung/ui/zeitachse.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ein Tag mit einem Punkt alle 30 s von 8 bis 20 Uhr.
List<Tagespunkt> _tag(DateTime tag) => [
  for (var i = 0; i < 12 * 120; i++)
    Tagespunkt(
      Messpunkt(
        zeit: tag.add(Duration(hours: 8, seconds: 30 * i)),
        temp: 25 + (i % 100) / 10,
        strom: 0,
        soc: 50,
        typ: 0,
      ),
      0,
      null,
    ),
];

void main() {
  final tag = DateTime(2026, 11, 30);

  Future<Zeitachse> aufbauen(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final zeit = Zeitachse();
    addTearDown(zeit.dispose);
    final punkte = _tag(tag);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            bottom: ZoomLeiste(
              zeit: zeit,
              voll: Tagesdiagramm.voll,
              ganz: 'Ganzer Tag',
              wahl: const [
                (name: '1 h', laenge: 60),
                (name: '10 min', laenge: 10),
              ],
              format: uhrzeitAusMinuten,
              ende: 20 * 60,
            ),
          ),
          body: ListView(
            children: [
              for (final k in ['a', 'b'])
                SizedBox(
                  width: 400,
                  child: Tagesdiagramm(
                    key: Key(k),
                    tag: tag,
                    zeit: zeit,
                    punkte: punkte,
                    wert: (p) => p.punkt.temp,
                    einheit: ' °C',
                    linie: Colors.red,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return zeit;
  }

  testWidgets('Antippen setzt den Zeiger fuer alle, nochmal entfernt ihn', (
    tester,
  ) async {
    final zeit = await aufbauen(tester);
    final diagramm = find.byKey(const Key('a'));
    final mitte = tester.getCenter(diagramm);

    await tester.tapAt(mitte + const Offset(0, 10));
    await tester.pump();
    expect(zeit.zeiger.value, isNotNull);
    // Beide Diagramme lesen denselben Zeitpunkt ab.
    expect(find.textContaining(' °C'), findsWidgets);
    expect(find.byKey(const Key('zoom-zeiger')), findsOneWidget);

    await tester.tapAt(mitte + const Offset(0, 10));
    await tester.pump();
    expect(zeit.zeiger.value, isNull);
  });

  testWidgets('Spreizen zoomt, gezoomt verschiebt Ziehen', (tester) async {
    final zeit = await aufbauen(tester);
    final mitte =
        tester.getCenter(find.byKey(const Key('a'))) + const Offset(0, 10);

    final a = await tester.startGesture(mitte - const Offset(30, 0));
    final b = await tester.startGesture(
      mitte + const Offset(30, 0),
      pointer: 2,
    );
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(-20, 0));
      await b.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pump();

    final s = zeit.ausschnitt.value.sichtbar(Tagesdiagramm.voll);
    expect(zeit.ausschnitt.value.gezoomt, isTrue);
    // 60 px → 260 px Fingerabstand: gut vierfach hinein.
    expect(s.spanne, lessThan(1440 / 3));

    await tester.dragFrom(mitte, const Offset(-120, 0));
    await tester.pump();
    final danach = zeit.ausschnitt.value.sichtbar(Tagesdiagramm.voll);
    expect(danach.von, greaterThan(s.von));
    expect(danach.spanne, closeTo(s.spanne, 1e-6));
  });

  testWidgets('Leiste: feste Laenge ohne Zeiger am Ende, Ganz zurueck', (
    tester,
  ) async {
    final zeit = await aufbauen(tester);
    await tester.tap(find.byKey(const Key('zoom-1 h')));
    await tester.pump();
    expect(
      zeit.ausschnitt.value.sichtbar(Tagesdiagramm.voll),
      const Bereich(19 * 60, 20 * 60),
    );
    expect(find.textContaining('19:00 – 20:00'), findsOneWidget);

    // Mit Zeiger legt sich der Ausschnitt um ihn.
    zeit.zeiger.value = 600;
    await tester.pump();
    await tester.tap(find.byKey(const Key('zoom-10 min')));
    await tester.pump();
    expect(
      zeit.ausschnitt.value.sichtbar(Tagesdiagramm.voll),
      const Bereich(595, 605),
    );

    await tester.tap(find.byKey(const Key('zoom-ganz')));
    await tester.pump();
    expect(zeit.ausschnitt.value.gezoomt, isFalse);
  });
  testWidgets('Liniendiagramme einer Ladung teilen Zeiger und Ausschnitt', (
    tester,
  ) async {
    final zeit = Zeitachse();
    addTearDown(zeit.dispose);
    Widget diagramm(String k) => LinienDiagramm(
      key: Key(k),
      zeit: zeit,
      serien: [
        Serie(
          typ: 1,
          name: k,
          farbe: Colors.blue,
          punkte: [for (var i = 0; i <= 120; i++) FlSpot(i / 2, i.toDouble())],
        ),
      ],
      xAchse: 'min',
      yAchse: 'A',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [diagramm('a'), diagramm('b')]),
        ),
      ),
    );

    final chart = find.descendant(
      of: find.byKey(const Key('a')),
      matching: find.byType(LineChart),
    );
    await tester.tapAt(tester.getCenter(chart));
    await tester.pump();
    expect(zeit.zeiger.value, isNotNull);
    // Der Wert am Zeiger steht in beiden Ableseleisten.
    expect(find.text('Tippen & ziehen'), findsNothing);

    zeit.ausschnitt.value = Ausschnitt.um(30, 10, const Bereich(0, 60));
    await tester.pump();
    final daten = tester
        .widgetList<LineChart>(find.byType(LineChart))
        .map((c) => (c.data.minX, c.data.maxX))
        .toList();
    expect(daten, everyElement((25.0, 35.0)));
  });
}
