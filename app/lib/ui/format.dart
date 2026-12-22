/// Zahl- und Datumsformatierung mit deutschen Konventionen.
///
/// Bewusst handgeschrieben statt ueber `intl`: Es geht nur um Dezimalkomma und
/// zwei Datumsformate — dafuer lohnt keine zusaetzliche Abhaengigkeit samt
/// Lokalisierungsdaten.
library;

/// Formatiert mit Dezimalkomma. `null` und NaN werden zu einem Gedankenstrich.
String zahl(double? wert, {int dez = 1}) {
  if (wert == null || wert.isNaN) return '–';
  final text = wert.toStringAsFixed(dez);
  return text.replaceAll('.', ',');
}

/// Wie [zahl], aber mit Tausenderpunkten — fuer grosse ganze Zahlen.
String ganzzahl(int wert) {
  final ziffern = wert.abs().toString();
  final puffer = StringBuffer();
  for (var i = 0; i < ziffern.length; i++) {
    if (i > 0 && (ziffern.length - i) % 3 == 0) puffer.write('.');
    puffer.write(ziffern[i]);
  }
  return '${wert < 0 ? '-' : ''}$puffer';
}

/// Kuerzt einen Ladeart-Namen fuer enge Stellen wie die Diagrammlegende.
///
/// Wer es kuerzer braucht, kann die Ladeart in den Einstellungen umbenennen —
/// hier wird nur hart abgeschnitten, damit die Legende nicht das halbe
/// Diagramm einnimmt.
String kurzname(String name, {int max = 16}) =>
    name.length <= max ? name : '${name.substring(0, max - 1)}…';

String _zwei(int n) => n.toString().padLeft(2, '0');

/// `15.12.2025`
String datum(DateTime d) => '${_zwei(d.day)}.${_zwei(d.month)}.${d.year}';

/// `15.12.2025, 19:52`
String datumZeit(DateTime d) =>
    '${datum(d)}, ${_zwei(d.hour)}:${_zwei(d.minute)}';

/// `12/2025`
String monatJahr(DateTime d) => '${_zwei(d.month)}/${d.year}';

/// `12/25` — fuer Achsen, auf denen die lange Form ueberlappt.
String monatJahrKurz(DateTime d) =>
    '${_zwei(d.month)}/${d.year.toString().substring(2)}';

/// Tag und Monat, fuer Zeitachsen ueber wenige Wochen.
String tagMonatKurz(DateTime d) => '${_zwei(d.day)}.${_zwei(d.month)}.';

/// Beschriftung einer Achse in durchgezaehlten Monaten (Jahr · 12 + Monat − 1).
///
/// So faellt das Raster von selbst auf Monatsanfaenge; Zwischenwerte bleiben
/// leer.
String monatsachse(double wert) {
  final n = wert.round();
  if ((wert - n).abs() > 1e-6) return '';
  return monatJahrKurz(DateTime(n ~/ 12, n % 12 + 1));
}
