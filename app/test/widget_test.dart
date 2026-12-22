import 'package:akku_auswertung/main.dart';
import 'package:akku_auswertung/ui/gestaltung.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rauchtest der Oberflaeche: vier Bereiche in der unteren Navigation, jeder
/// erreichbar, die Einstellungen hinter dem Zahnrad.
void main() {
  testWidgets('Navigation fuehrt zu allen vier Bereichen', (tester) async {
    SharedPreferences.setMockInitialValues({'thema': 'light'});
    final darstellung = Darstellung();
    await darstellung.laden();

    await tester.pumpWidget(AkkuApp(darstellung: darstellung));
    await tester.pump();

    for (final name in ['Jetzt', 'Verlauf', 'Auswertung', 'Ladungen']) {
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(name),
        ),
        findsOneWidget,
      );
    }

    await tester.tap(find.text('Ladungen').last);
    await tester.pump();
    expect(find.widgetWithText(AppBar, 'Ladungen'), findsOneWidget);

    await tester.tap(find.byTooltip('Einstellungen').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Einstellungen'), findsOneWidget);
    expect(find.text('Darstellung'), findsOneWidget);
  });

  testWidgets('Dunkler Modus und Akzentfarbe wirken auf das Thema', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'thema': 'dark', 'akzent': 'Blau'});
    final darstellung = Darstellung();
    await darstellung.laden();
    expect(darstellung.modus, ThemeMode.dark);
    expect(darstellung.seed, akzentfarben['Blau']);
  });
}
