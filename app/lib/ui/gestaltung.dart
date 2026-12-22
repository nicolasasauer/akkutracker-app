import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/ladeart.dart';

/// Farben, Schrift und Formen der App.
///
/// Angelehnt an den Auto Tracker: flaches Material 3, Schrift Inter, grosse
/// Radien (Karten 20, Buttons und Listeneintraege 16, Felder 14, Chips 12),
/// Karten ohne Schatten auf `surfaceContainerLow`, Tiefe ueber Flaechentoene
/// statt ueber Rahmen. Alle Farben leiten sich aus einer Akzentfarbe ab.
///
/// Farbe hat eine Aufgabe: Jedes Ladegeraet hat seine feste Farbe
/// (`model/ladeart.dart`, dieselbe Palette wie die PC-Auswertung), Bernstein
/// steht fuer Waerme. Die Akzentfarbe traegt nur Bedienelemente und den
/// Livestatus.

/// Waehlbare Akzentfarben — dieselben wie im Auto Tracker.
const akzentfarben = <String, Color>{
  'Petrol': Color(0xFF00796B),
  'Blau': Color(0xFF2563EB),
  'Indigo': Color(0xFF4F46E5),
  'Grün': Color(0xFF16A34A),
  'Orange': Color(0xFFF97316),
};

/// Thema und Akzentfarbe, vom Nutzer gewaehlt.
class Darstellung extends ChangeNotifier {
  ThemeMode modus = ThemeMode.system;
  String akzent = 'Petrol';

  Color get seed => akzentfarben[akzent] ?? akzentfarben['Petrol']!;

  Future<void> laden() async {
    final prefs = await SharedPreferences.getInstance();
    modus = ThemeMode.values.firstWhere(
      (m) => m.name == prefs.getString('thema'),
      orElse: () => ThemeMode.system,
    );
    akzent = prefs.getString('akzent') ?? 'Petrol';
    notifyListeners();
  }

  Future<void> modusSetzen(ThemeMode neu) async {
    modus = neu;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString('thema', neu.name);
  }

  Future<void> akzentSetzen(String neu) async {
    akzent = neu;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString('akzent', neu);
  }
}

/// Flaechen- und Textfarben fuer die selbst gezeichneten Diagramme.
///
/// Abgeleitet aus dem Farbschema, damit Diagramme und Material-Bausteine
/// immer zusammenpassen — in hell wie in dunkel und zu jeder Akzentfarbe.
class Flaechen {
  final Color flaeche;
  final Color seite;
  final Color tinte;
  final Color tinteZweit;
  final Color gedaempft;
  final Color raster;
  final Color achse;

  const Flaechen({
    required this.flaeche,
    required this.seite,
    required this.tinte,
    required this.tinteZweit,
    required this.gedaempft,
    required this.raster,
    required this.achse,
  });

  static Flaechen von(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Flaechen(
      flaeche: s.surfaceContainerLow,
      seite: s.surface,
      tinte: s.onSurface,
      tinteZweit: s.onSurfaceVariant,
      gedaempft: s.outline,
      raster: s.outlineVariant.withValues(alpha: 0.5),
      achse: s.outlineVariant,
    );
  }
}

/// Farbe einer Ladeart, passend zur Helligkeit.
Color ladeartFarbe(int typ, Brightness helligkeit) => Color(
  helligkeit == Brightness.dark ? farbeDunkelFuer(typ) : farbeHellFuer(typ),
);

/// Bernstein fuer Waerme und Warnungen — Hinweis, kein Fehler.
Color waermeFarbe(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Colors.amber.shade300
    : Colors.amber.shade800;

ThemeData themeBauen(Brightness helligkeit, Color seed) {
  final s = ColorScheme.fromSeed(seedColor: seed, brightness: helligkeit);
  final basis = ThemeData(
    colorScheme: s,
    useMaterial3: true,
    fontFamily: 'Inter',
  );
  final text = basis.textTheme;
  final rund16 = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );

  return basis.copyWith(
    scaffoldBackgroundColor: s.surface,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      headlineMedium: text.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: s.surface,
      foregroundColor: s.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 2,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: s.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: s.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: s.surfaceContainer,
      indicatorColor: s.secondaryContainer,
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: s.surfaceContainerHighest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: rund16,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: rund16,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide.none,
      backgroundColor: s.surfaceContainerHighest,
      selectedColor: s.secondaryContainer,
      showCheckmark: false,
    ),
    listTileTheme: ListTileThemeData(
      shape: rund16,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(
      color: s.outlineVariant.withValues(alpha: 0.5),
      thickness: 1,
      space: 1,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}
