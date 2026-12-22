/// Stammdaten einer Ladeart (Typ-Nummer aus dem Dateinamen).
///
/// Farben sind als ARGB-Werte hinterlegt und entsprechen exakt der Palette aus
/// `auswertung.py`, damit App und PC-Auswertung dieselbe Ladeart gleich
/// einfaerben. Die Zuordnung Slot -> Ladeart ist fest und wird nie umsortiert;
/// nur so bleibt eine Farbe dauerhaft mit demselben Geraet verknuepft.
///
/// Bewusst ohne Flutter-Import, damit die Analyse in reinen Dart-Tests laeuft.
class Ladeart {
  final int typ;
  final String name;
  final int farbeHell;
  final int farbeDunkel;

  const Ladeart({
    required this.typ,
    required this.name,
    required this.farbeHell,
    required this.farbeDunkel,
  });
}

/// Bezeichnung einer Ladeart, solange der Nutzer keinen eigenen Namen vergeben
/// hat.
///
/// Bewusst neutral: Wie die Ladegeraete heissen, weiss nur, wer sie besitzt.
/// Feste Beispielnamen im Code haetten jedem Neuinstallierten die Geraete
/// einer fremden Person angezeigt.
String standardNameFuer(int typ) => 'Ladegerät $typ';

/// Die naechste freie Nummer, wenn ein Ladegeraet angelegt wird.
///
/// Nummern bleiben dauerhaft mit einem Geraet verknuepft — sie stehen im
/// Dateinamen und damit in den aufgezeichneten Daten. Deshalb wird nie eine
/// Luecke aufgefuellt, sondern immer hochgezaehlt.
int naechsteFreieNummer(Iterable<int> vergeben) {
  var nummer = 1;
  final belegt = vergeben.toSet();
  while (belegt.contains(nummer)) {
    nummer++;
  }
  return nummer;
}

const Map<int, int> _farbenHell = {
  1: 0xFF2A78D6, // blau
  2: 0xFF1BAF7A, // aqua
  3: 0xFFEDA100, // gelb
  4: 0xFF008300, // gruen
  5: 0xFF4A3AA7, // violett
  6: 0xFFE34948, // rot
  10: 0xFFE87BA4, // magenta
  11: 0xFFEB6834, // orange
};

const Map<int, int> _farbenDunkel = {
  1: 0xFF3987E5,
  2: 0xFF199E70,
  3: 0xFFC98500,
  4: 0xFF008300,
  5: 0xFF9085E9,
  6: 0xFFE66767,
  10: 0xFFD55181,
  11: 0xFFD95926,
};

/// Unbekannte Ladearten bekommen neutrales Grau. Die acht geprueften Farbslots
/// der Palette sind mit den Typen 1-6, 10 und 11 belegt; eine neunte Farbe
/// waere geraten. Grau kollidiert garantiert mit keiner vergebenen Farbe und
/// zeigt zugleich an, dass die Ladeart noch keine Zuordnung hat.
const List<int> _reserveHell = [0xFF6B6A65];
const List<int> _reserveDunkel = [0xFF9A9890];

int farbeHellFuer(int typ) =>
    _farbenHell[typ] ?? _reserveHell[(typ - 7) % _reserveHell.length];

int farbeDunkelFuer(int typ) =>
    _farbenDunkel[typ] ?? _reserveDunkel[(typ - 7) % _reserveDunkel.length];

/// Baut die Ladeart-Stammdaten. [eigeneNamen] ueberschreibt die Standardnamen —
/// darueber kann der Nutzer in den Einstellungen z. B. "Typ 3" benennen.
Ladeart ladeartFuer(int typ, {Map<int, String> eigeneNamen = const {}}) {
  return Ladeart(
    typ: typ,
    name: eigeneNamen[typ] ?? standardNameFuer(typ),
    farbeHell: farbeHellFuer(typ),
    farbeDunkel: farbeDunkelFuer(typ),
  );
}
