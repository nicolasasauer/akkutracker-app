/// Ein gemeinsamer Zeitausschnitt und Zeiger fuer alle Verlaeufe einer Seite,
/// dazu die Gesten und die Leiste mit den Ausschnitten.
///
/// Zoomt man den Temperaturverlauf, zoomt der Ladestand mit; tippt man in
/// einen, steht in jedem der Wert zum selben Zeitpunkt. Erst so laesst sich
/// ablesen, was gleichzeitig passiert ist — wann die Leistung einbricht,
/// waehrend die Temperatur steigt.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/ausschnitt.dart';
import 'gestaltung.dart';

export '../model/ausschnitt.dart' show Ausschnitt, Bereich;

/// Ausschnitt und Zeiger, geteilt von allen Diagrammen einer Seite.
class Zeitachse {
  final ValueNotifier<Ausschnitt> ausschnitt = ValueNotifier(
    const Ausschnitt.ganz(),
  );

  /// Zeitpunkt des Zeigers in Achseneinheiten, `null` ohne Zeiger.
  final ValueNotifier<double?> zeiger = ValueNotifier(null);

  /// Meldet jede Aenderung an Ausschnitt oder Zeiger.
  late final Listenable aenderungen = Listenable.merge([ausschnitt, zeiger]);

  /// Zurueck auf alles, ohne Zeiger — etwa beim Wechsel auf einen anderen Tag.
  void zuruecksetzen() {
    ausschnitt.value = const Ausschnitt.ganz();
    zeiger.value = null;
  }

  void dispose() {
    ausschnitt.dispose();
    zeiger.dispose();
  }
}

/// Gesten eines Verlaufs.
///
/// | Geste                              | Wirkung                          |
/// |------------------------------------|----------------------------------|
/// | zwei Finger spreizen               | Zeitachse zoomen, nur waagerecht |
/// | gezoomt waagerecht ziehen          | Ausschnitt verschieben           |
/// | nicht gezoomt waagerecht ziehen    | Zeiger fuehren                   |
/// | antippen                           | Zeiger setzen                    |
/// | nochmals an derselben Stelle       | Zeiger weg                       |
/// | gedrueckt halten und ziehen        | Zeiger fuehren                   |
/// | senkrecht wischen                  | scrollt die Seite                |
///
/// Kein Doppeltippen: Sonst wartete jedes Antippen eine Drittelsekunde, ob
/// noch ein zweites kommt.
///
/// Das Spreizen laeuft ueber rohe Zeigerereignisse ([Listener]) statt ueber
/// einen ScaleGestureRecognizer. Der wuerde in der Gestenarena mit dem
/// Scrollen der Seite konkurrieren und es oft gewinnen.
class ZoomGesten extends StatefulWidget {
  final Zeitachse zeit;

  /// Gesamtbereich der Achse.
  final Bereich voll;

  /// Kleinster sichtbarer Ausschnitt.
  final double minSpanne;

  /// Abstand der Zeichenflaeche vom linken bzw. rechten Rand des Widgets —
  /// dort stehen etwa die Achsenbeschriftungen.
  final double links;
  final double rechts;

  final Widget child;

  const ZoomGesten({
    super.key,
    required this.zeit,
    required this.voll,
    required this.minSpanne,
    required this.child,
    this.links = 0,
    this.rechts = 0,
  });

  @override
  State<ZoomGesten> createState() => _ZoomGestenState();
}

class _ZoomGestenState extends State<ZoomGesten> {
  final Map<int, Offset> _finger = {};
  double? _abstand;
  bool _spreizt = false;
  double _breite = 1;

  Zeitachse get _zeit => widget.zeit;
  Bereich get _sichtbar => _zeit.ausschnitt.value.sichtbar(widget.voll);

  double get _plotBreite => math.max(1, _breite - widget.links - widget.rechts);

  double _xBei(double px) =>
      _sichtbar.xBei(((px - widget.links) / _plotBreite).clamp(0.0, 1.0));

  void _zeigerAuf(double px) => _zeit.zeiger.value = _xBei(px);

  void _antippen(double px) {
    final x = _xBei(px);
    final alt = _zeit.zeiger.value;
    // Fast dieselbe Stelle (< 3 % der Breite): Zeiger weg.
    if (alt != null && (alt - x).abs() < _sichtbar.spanne * 0.03) {
      _zeit.zeiger.value = null;
    } else {
      _zeit.zeiger.value = x;
    }
    ZoomHinweis.gesehen();
  }

  void _runter(PointerDownEvent e) {
    _finger[e.pointer] = e.localPosition;
    if (_finger.length == 2) {
      _abstand = _fingerabstand();
    }
  }

  void _bewegt(PointerMoveEvent e) {
    if (!_finger.containsKey(e.pointer)) return;
    _finger[e.pointer] = e.localPosition;
    if (_finger.length != 2) return;
    final neu = _fingerabstand();
    final alt = _abstand;
    // Zu dicht beieinander ist es kein Spreizen, sondern ein unsauberes
    // Antippen mit zwei Fingern.
    if (alt == null || neu < 24 || alt < 24) {
      _abstand = neu;
      return;
    }
    _spreizt = true;
    final mitte = _finger.values.fold(0.0, (s, o) => s + o.dx) / 2;
    final fokus = _xBei(mitte);
    _zeit.ausschnitt.value = _zeit.ausschnitt.value.zoom(
      neu / alt,
      fokus,
      widget.voll,
      minSpanne: widget.minSpanne,
    );
    _abstand = neu;
    ZoomHinweis.gesehen();
  }

  void _hoch(PointerEvent e) {
    _finger.remove(e.pointer);
    if (_finger.length < 2) _abstand = null;
    if (_finger.isEmpty) _spreizt = false;
  }

  double _fingerabstand() {
    final p = _finger.values.toList();
    // Nur der waagerechte Abstand: gezoomt wird nur die Zeitachse.
    return (p[0].dx - p[1].dx).abs();
  }

  void _ziehen(DragUpdateDetails d) {
    if (_spreizt || _finger.length > 1) return;
    if (_zeit.ausschnitt.value.gezoomt) {
      final dx = -d.delta.dx / _plotBreite * _sichtbar.spanne;
      _zeit.ausschnitt.value = _zeit.ausschnitt.value.schieben(dx, widget.voll);
    } else {
      _zeigerAuf(d.localPosition.dx);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, z) {
        _breite = z.maxWidth;
        return Listener(
          onPointerDown: _runter,
          onPointerMove: _bewegt,
          onPointerUp: _hoch,
          onPointerCancel: _hoch,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _antippen(d.localPosition.dx),
            onLongPressStart: (d) {
              HapticFeedback.selectionClick();
              _zeigerAuf(d.localPosition.dx);
            },
            onLongPressMoveUpdate: (d) => _zeigerAuf(d.localPosition.dx),
            onHorizontalDragStart: (d) {
              if (!_zeit.ausschnitt.value.gezoomt && !_spreizt) {
                _zeigerAuf(d.localPosition.dx);
              }
            },
            onHorizontalDragUpdate: _ziehen,
            supportedDevices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
            },
            child: widget.child,
          ),
        );
      },
    );
  }
}

/// Merkt sich, ob der Gestenhinweis noch gebraucht wird.
///
/// Er steht nur bis zur ersten Benutzung — danach kennt man die Gesten.
class ZoomHinweis {
  static const _schluessel = 'zoom_hinweis_gesehen';
  static final ValueNotifier<bool> zeigen = ValueNotifier(false);
  static bool _geladen = false;

  static Future<void> laden() async {
    if (_geladen) return;
    _geladen = true;
    final prefs = await SharedPreferences.getInstance();
    zeigen.value = !(prefs.getBool(_schluessel) ?? false);
  }

  static Future<void> gesehen() async {
    if (!zeigen.value) return;
    zeigen.value = false;
    await (await SharedPreferences.getInstance()).setBool(_schluessel, true);
  }
}

/// Eine Voreinstellung der Leiste, etwa „10 min“.
typedef Ausschnittswahl = ({String name, double laenge});

/// Leiste ueber den Verlaeufen: Ganz · feste Laengen · Zeiger entfernen, dazu
/// der sichtbare Zeitraum.
///
/// Ohne Zeiger zeigen die festen Laengen das Ende und laufen mit neuen Werten
/// mit; mit Zeiger legen sie sich mittig um ihn.
class ZoomLeiste extends StatefulWidget implements PreferredSizeWidget {
  final Zeitachse zeit;
  final Bereich voll;

  /// Beschriftung des Chips fuer alles, etwa „Ganzer Tag“.
  final String ganz;
  final List<Ausschnittswahl> wahl;

  /// Wie eine Stelle der Achse als Text erscheint.
  final String Function(double) format;

  /// Text fuer einen Zeitraum; ohne Angabe „von – bis“ mit [format].
  final String Function(Bereich)? zeitraum;

  /// Wo die festen Laengen ohne Zeiger enden, etwa beim letzten Messpunkt
  /// des Tages. Ohne Angabe am Ende der Achse, und dann laufen sie mit neuen
  /// Werten mit.
  final double? ende;

  const ZoomLeiste({
    super.key,
    required this.zeit,
    required this.voll,
    required this.ganz,
    required this.wahl,
    required this.format,
    this.zeitraum,
    this.ende,
  });

  static const hoehe = 64.0;

  @override
  Size get preferredSize => const Size.fromHeight(hoehe);

  @override
  State<ZoomLeiste> createState() => _ZoomLeisteState();
}

class _ZoomLeisteState extends State<ZoomLeiste> {
  @override
  void initState() {
    super.initState();
    ZoomHinweis.laden();
  }

  Ausschnitt _fuer(double laenge, double? zeiger) {
    if (zeiger != null) return Ausschnitt.um(zeiger, laenge, widget.voll);
    final ende = widget.ende;
    if (ende == null) return Ausschnitt.letzte(laenge);
    return Ausschnitt.um(ende - laenge / 2, laenge, widget.voll);
  }

  @override
  Widget build(BuildContext context) {
    final f = Flaechen.von(context);
    final zeit = widget.zeit;
    return ListenableBuilder(
      listenable: Listenable.merge([zeit.aenderungen, ZoomHinweis.zeigen]),
      builder: (context, _) {
        final a = zeit.ausschnitt.value;
        final s = a.sichtbar(widget.voll);
        final zeiger = zeit.zeiger.value;
        final klein = TextStyle(
          fontSize: 11.5,
          color: f.gedaempft,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

        Widget chip(String text, bool an, VoidCallback los, {Key? key}) =>
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: key,
                label: Text(text),
                selected: an,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => los(),
              ),
            );

        final zeitraum =
            widget.zeitraum?.call(s) ??
            '${widget.format(s.von)} – ${widget.format(s.bis)}';

        return SizedBox(
          height: ZoomLeiste.hoehe,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 40,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        chip(
                          widget.ganz,
                          !a.gezoomt,
                          () => zeit.ausschnitt.value = const Ausschnitt.ganz(),
                          key: const Key('zoom-ganz'),
                        ),
                        for (final w in widget.wahl)
                          if (widget.voll.spanne > w.laenge)
                            chip(
                              w.name,
                              a.gezoomt && (s.spanne - w.laenge).abs() < 1e-6,
                              () => zeit.ausschnitt.value = _fuer(
                                w.laenge,
                                zeiger,
                              ),
                              key: Key('zoom-${w.name}'),
                            ),
                        if (zeiger != null)
                          InputChip(
                            key: const Key('zoom-zeiger'),
                            label: Text(widget.format(zeiger)),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onDeleted: () => zeit.zeiger.value = null,
                            onPressed: () => zeit.zeiger.value = null,
                            deleteButtonTooltipMessage: 'Zeiger entfernen',
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  ZoomHinweis.zeigen.value
                      ? '$zeitraum · zwei Finger spreizen: zoomen · '
                            'antippen: Wert im selben Moment für alle Verläufe'
                      : zeitraum,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: klein,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Uhrzeit aus Minuten seit Mitternacht, etwa „14:05“.
String uhrzeitAusMinuten(double minuten, {bool sekunden = false}) {
  final gesamt = (minuten * 60).round().clamp(0, 24 * 3600);
  final h = gesamt ~/ 3600;
  final m = (gesamt % 3600) ~/ 60;
  final s = gesamt % 60;
  final hm = '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  return sekunden ? '$hm:${s.toString().padLeft(2, '0')}' : hm;
}
