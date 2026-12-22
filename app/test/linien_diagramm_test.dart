import 'package:akku_auswertung/ui/diagramme/linien_diagramm.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<LineChartData> daten(
    WidgetTester tester, {
    String Function(double)? xText,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinienDiagramm(
            serien: const [
              Serie(
                typ: 0,
                name: 'Reihe',
                farbe: Colors.blue,
                punkte: [FlSpot(0, 1), FlSpot(50, 2), FlSpot(100, 3)],
              ),
            ],
            xAchse: 'x',
            yAchse: 'y',
            xEinheit: '',
            yEinheit: '',
            xText: xText,
          ),
        ),
      ),
    );
    return tester.widget<LineChart>(find.byType(LineChart)).data;
  }

  testWidgets('eigene Beschriftungen bekommen seitlich Platz', (tester) async {
    final d = await daten(tester, xText: (x) => '07/26');
    expect(d.minX, closeTo(-5, 1e-9));
    expect(d.maxX, closeTo(105, 1e-9));
  });

  testWidgets('Zahlen reichen bis an den Rand', (tester) async {
    final d = await daten(tester);
    expect(d.minX, 0);
    expect(d.maxX, 100);
  });
}
