// Uebernommen aus dem Auto Tracker (apps/kosten_tracker/lib/core/widgets/
// scatter_3d_chart.dart), unveraendert bis auf diesen Kopf.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode, lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Ein Punkt im 3D-Streudiagramm (Datenwerte), optional mit eigener Farbe.
/// Gleich sind Punkte mit gleicher Lage; daran erkennt das Diagramm, welche
/// Punkte beim Wechsel der Daten bleiben, kommen oder gehen.
@immutable
class Scatter3dPoint {
  const Scatter3dPoint(this.x, this.y, this.z, {this.color});

  final double x;
  final double y;
  final double z;
  final Color? color;

  @override
  bool operator ==(Object other) =>
      other is Scatter3dPoint && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);
}

/// Eine Achse: Name samt Einheit und wie ihre Zahlen geschrieben werden.
class Scatter3dAxis {
  const Scatter3dAxis(this.name, this.format);

  final String name;
  final String Function(double) format;
}

/// Farben der Achsen x, y, z: Kante, Beschriftung und Legende.
const scatter3dAxisColors = [
  Color(0xFFF59E0B), // x: bernstein
  Color(0xFF14B8A6), // y: türkis
  Color(0xFFA855F7), // z: violett
];

/// Texte der Bedienelemente.
class Scatter3dLabels {
  const Scatter3dLabels({
    required this.front,
    required this.top,
    required this.side,
    required this.tilted,
    required this.roll,
    required this.title,
  });

  final String front;
  final String top;
  final String side;
  final String tilted;

  /// Knopf „um 90° drehen“.
  final String roll;

  /// Titel der Vollbildansicht.
  final String title;
}

/// Blickrichtung: [yaw] dreht um die senkrechte Achse, [pitch] kippt nach
/// vorn (positiv: Blick von oben), [roll] dreht das Bild in der
/// Bildebene (positiv: links herum). Alles im Bogenmaß.
@immutable
class Scatter3dView {
  const Scatter3dView(this.yaw, this.pitch, [this.roll = 0]);

  final double yaw;
  final double pitch;
  final double roll;

  /// Von vorn: waagerecht x, senkrecht y.
  static const front = Scatter3dView(0, 0);

  /// Von oben: waagerecht x, senkrecht z (Tiefe; vorn unten).
  static const top = Scatter3dView(0, math.pi / 2);

  /// Von der Seite: waagerecht z, senkrecht y.
  static const side = Scatter3dView(math.pi / 2, 0);

  /// Schräg von vorn oben, alle drei Achsen sichtbar.
  static const tilted = Scatter3dView(0.6, 0.4);

  /// Gedreht um [dYaw] und [dPitch]; gekippt höchstens bis senkrecht.
  Scatter3dView rotated(double dYaw, double dPitch) => Scatter3dView(
    yaw + dYaw,
    (pitch + dPitch).clamp(-math.pi / 2, math.pi / 2),
    roll,
  );

  /// Gezogen um [dx], [dy] Pixel auf dem Bildschirm: Ziehen nach rechts
  /// dreht die Vorderseite nach rechts, nach unten kippt sie nach unten,
  /// auch wenn das Bild per [roll] gedreht ist.
  Scatter3dView dragged(double dx, double dy) {
    final c = math.cos(roll), s = math.sin(roll);
    // In Bildkoordinaten (y nach oben) zurückdrehen.
    final ux = dx * c - dy * s;
    final uy = -dx * s - dy * c;
    return rotated(ux * 0.01, -uy * 0.01);
  }

  /// Punkt im Würfel −1…1 auf die Bildebene: (waagerecht, senkrecht nach
  /// oben, Tiefe; größer = näher am Betrachter).
  (double, double, double) project(double x, double y, double z) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final x1 = x * cy + z * sy;
    final z1 = -x * sy + z * cy;
    // Kippen: Von oben gesehen liegt die Vorderkante (z groß) unten und
    // was hoch liegt (y groß) vorn.
    final y2 = y * cp - z1 * sp;
    final d = y * sp + z1 * cp;
    if (roll == 0) return (x1, y2, d);
    final cr = math.cos(roll), sr = math.sin(roll);
    return (x1 * cr - y2 * sr, x1 * sr + y2 * cr, d);
  }

  static Scatter3dView lerp(Scatter3dView a, Scatter3dView b, double t) =>
      Scatter3dView(
        lerpDouble(a.yaw, b.yaw, t)!,
        lerpDouble(a.pitch, b.pitch, t)!,
        lerpDouble(a.roll, b.roll, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is Scatter3dView &&
      other.yaw == yaw &&
      other.pitch == pitch &&
      other.roll == roll;

  @override
  int get hashCode => Object.hash(yaw, pitch, roll);

  @override
  String toString() => 'Scatter3dView($yaw, $pitch, $roll)';
}

/// Winkel [a] um ganze Umdrehungen verschoben, sodass er höchstens π von
/// [near] entfernt liegt (kürzester Weg beim Drehen).
double scatter3dNearestAngle(double a, double near) {
  const turn = 2 * math.pi;
  return a + ((near - a) / turn).round() * turn;
}

/// Wertebereich einer Achse; bei nur einem Wert etwas aufgeweitet.
(double, double) scatter3dRange(Iterable<double> values) {
  var lo = double.infinity, hi = double.negativeInfinity;
  for (final v in values) {
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  if (lo > hi) return (0, 1);
  if (lo == hi) return (lo - 0.5, hi + 0.5);
  return (lo, hi);
}

/// Datenwert auf −1…1.
double scatter3dNorm(double v, (double, double) range) =>
    (v - range.$1) / (range.$2 - range.$1) * 2 - 1;

typedef _Ranges = ((double, double), (double, double), (double, double));

enum _BatchState { shown, entering, leaving }

/// Punkte einer Farbe (`null`: Standardfarbe) und eines Zustands, als
/// x, y, z hintereinander.
typedef _Batch = ({Color? color, _BatchState state, Float64List xyz});

List<_Batch> _batchesOf(
  List<Scatter3dPoint> points,
  List<Scatter3dPoint> leaving,
  Set<Scatter3dPoint> entering,
) {
  final groups = <(int?, _BatchState), List<Scatter3dPoint>>{};
  void add(Scatter3dPoint p, _BatchState state) =>
      groups.putIfAbsent((p.color?.toARGB32(), state), () => []).add(p);
  for (final p in points) {
    add(p, entering.contains(p) ? _BatchState.entering : _BatchState.shown);
  }
  for (final p in leaving) {
    add(p, _BatchState.leaving);
  }
  return [
    for (final MapEntry(key: (argb, state), value: list) in groups.entries)
      (
        color: argb == null ? null : Color(argb),
        state: state,
        xyz: Float64List.fromList([
          for (final p in list) ...[p.x, p.y, p.z],
        ]),
      ),
  ];
}

_Ranges _rangesOf(List<Scatter3dPoint> points) => (
  scatter3dRange(points.map((p) => p.x)),
  scatter3dRange(points.map((p) => p.y)),
  scatter3dRange(points.map((p) => p.z)),
);

(double, double) _lerpRange((double, double) a, (double, double) b, double t) =>
    (lerpDouble(a.$1, b.$1, t)!, lerpDouble(a.$2, b.$2, t)!);

/// Streudiagramm mit drei Achsen in einem Würfel.
///
/// - **Ziehen** im Diagramm dreht es immer (die Seite scrollt dort nicht);
///   gescrollt wird außerhalb.
/// - **Antippen** zeigt es im Vollbild (mit [labels].title), zurück mit dem
///   Pfeil oder der Zurück-Taste; die Blickrichtung wird übernommen.
/// - **Knöpfe** springen kurz animiert auf feste Ansichten, „90°“ dreht das
///   Bild links herum um die Achse aus dem Bildschirm.
/// - Neue [points] (z. B. andere Fahrten): Blickrichtung bleibt, Punkte, die
///   wegfallen, blenden aus, neue ein, die Achsen gleiten in den neuen
///   Bereich.
///
/// Gezeichnet wird von hinten nach vorn, nähere Punkte etwas größer und
/// kräftiger. Für Tausende Punkte gedacht, nicht für Zehntausende.
class Scatter3dChart extends StatefulWidget {
  const Scatter3dChart({
    super.key,
    required this.points,
    required this.axes,
    required this.labels,
    required this.summary,
    this.legend,
    this.height = 340,
    this.initial = Scatter3dView.tilted,
    this.fullScreen = false,
    this.onViewChanged,
  });

  final List<Scatter3dPoint> points;

  /// Achsen x, y, z.
  final (Scatter3dAxis, Scatter3dAxis, Scatter3dAxis) axes;
  final Scatter3dLabels labels;

  /// Text unter dem Diagramm und für Bildschirmleser.
  final String summary;

  /// Unter der Zusammenfassung, z. B. Achsen und Farbe.
  final Widget? legend;
  final double height;
  final Scatter3dView initial;

  /// Im Vollbild: füllt die Höhe, Antippen öffnet nichts.
  final bool fullScreen;
  final ValueChanged<Scatter3dView>? onViewChanged;

  @override
  State<Scatter3dChart> createState() => Scatter3dChartState();
}

class Scatter3dChartState extends State<Scatter3dChart>
    with TickerProviderStateMixin {
  late Scatter3dView _view = widget.initial;
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  )..addListener(_tick);
  Scatter3dView _from = Scatter3dView.front;
  Scatter3dView _to = Scatter3dView.front;

  /// Überblenden beim Wechsel der Punkte.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: 1,
  )..addListener(() => setState(() {}));
  List<Scatter3dPoint> _leaving = const [];
  Set<Scatter3dPoint> _entering = const {};
  late _Ranges _fromRanges = _rangesOf(widget.points);
  late _Ranges _toRanges = _fromRanges;

  /// Punkte nach Farbe und Ein-/Ausblenden gruppiert, als reine Zahlen;
  /// neu gerechnet nur, wenn sich die Punkte ändern (nicht beim Drehen).
  List<_Batch> _batchList = const [];
  Object? _batchKey;
  List<_Batch> get _batches {
    final key = (widget.points, _leaving, _entering);
    if (key != _batchKey) {
      _batchKey = key;
      _batchList = _batchesOf(widget.points, _leaving, _entering);
    }
    return _batchList;
  }

  /// Aktuelle Blickrichtung.
  Scatter3dView get view => _view;

  /// Wie weit das Überblenden ist (1: fertig; für Tests).
  double get fade => _fade.value;

  /// Punkte, die gerade ausblenden (für Tests).
  List<Scatter3dPoint> get leaving => _leaving;

  /// Punkte, die gerade einblenden (für Tests).
  Set<Scatter3dPoint> get entering => _entering;

  void _setView(Scatter3dView v) {
    _view = v;
    widget.onViewChanged?.call(v);
  }

  void _tick() => setState(
    () => _setView(
      Scatter3dView.lerp(_from, _to, Curves.easeInOut.transform(_turn.value)),
    ),
  );

  void _goTo(Scatter3dView target) {
    _from = _view;
    _to = Scatter3dView(
      scatter3dNearestAngle(target.yaw, _view.yaw),
      target.pitch,
      scatter3dNearestAngle(target.roll, _view.roll),
    );
    _turn.forward(from: 0);
  }

  void _roll() {
    // Mehrfach schnell gedrückt: vom Ziel aus weiterdrehen.
    final base = _turn.isAnimating ? _to : _view;
    _from = _view;
    _to = Scatter3dView(base.yaw, base.pitch, base.roll + math.pi / 2);
    _turn.forward(from: 0);
  }

  _Ranges get _ranges {
    final t = Curves.easeInOut.transform(_fade.value);
    return (
      _lerpRange(_fromRanges.$1, _toRanges.$1, t),
      _lerpRange(_fromRanges.$2, _toRanges.$2, t),
      _lerpRange(_fromRanges.$3, _toRanges.$3, t),
    );
  }

  @override
  void didUpdateWidget(Scatter3dChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (identical(old.points, widget.points)) return;
    final now = widget.points.toSet();
    final before = old.points.toSet();
    _fromRanges = _ranges;
    _toRanges = _rangesOf(widget.points);
    _leaving = [
      for (final p in old.points)
        if (!now.contains(p)) p,
    ];
    _entering = now.difference(before);
    _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _turn.dispose();
    _fade.dispose();
    super.dispose();
  }

  // Eigene Geste: Das Diagramm nimmt jeden Finger sofort für sich
  // (EagerGestureRecognizer), sonst gewinnt bei senkrechtem Wischen die
  // Liste drumherum. Antippen = kurz und kaum bewegt.
  int? _pointer;
  Offset _downAt = Offset.zero;
  Duration _downTime = Duration.zero;
  var _moved = false;

  void _down(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _downAt = e.position;
    _downTime = e.timeStamp;
    _moved = false;
    _turn.stop();
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if ((e.position - _downAt).distance > kTouchSlop) _moved = true;
    setState(() => _setView(_view.dragged(e.delta.dx, e.delta.dy)));
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    final quick = e.timeStamp - _downTime < const Duration(milliseconds: 400);
    if (!_moved && quick && !widget.fullScreen) _openFullScreen();
  }

  Future<void> _openFullScreen() async {
    var last = _view;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(widget.labels.title)),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Scatter3dChart(
                key: const Key('scatter3d-fullscreen'),
                points: widget.points,
                axes: widget.axes,
                labels: widget.labels,
                summary: widget.summary,
                legend: widget.legend,
                initial: _view,
                fullScreen: true,
                onViewChanged: (v) => last = v,
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() => _setView(last));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = widget.labels;
    final views = [
      ('front', l.front, Scatter3dView.front),
      ('top', l.top, Scatter3dView.top),
      ('side', l.side, Scatter3dView.side),
      ('tilted', l.tilted, Scatter3dView.tilted),
    ];
    final canvas = Semantics(
      label: widget.summary,
      button: !widget.fullScreen,
      child: RawGestureDetector(
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
        },
        child: Listener(
          key: const Key('scatter3d-canvas'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _pointer = null;
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Scatter3dPainter(
                    batches: _batches,
                    pointCount: widget.points.length,
                    fade: _fade.value,
                    ranges: _ranges,
                    view: _view,
                    axes: widget.axes,
                    dot: theme.colorScheme.primary,
                    grid: theme.colorScheme.outlineVariant,
                    text:
                        theme.textTheme.bodySmall ??
                        const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (!widget.fullScreen)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Icon(
                    Icons.open_in_full_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.fullScreen)
          Expanded(child: canvas)
        else
          SizedBox(
            height: widget.height,
            width: double.infinity,
            child: canvas,
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (key, label, v) in views)
              ActionChip(
                key: Key('scatter3d-view-$key'),
                label: Text(label),
                onPressed: () => _goTo(v),
              ),
            ActionChip(
              key: const Key('scatter3d-roll'),
              avatar: const Icon(Icons.rotate_left_rounded, size: 18),
              label: Text(l.roll),
              onPressed: _roll,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(widget.summary, style: theme.textTheme.bodySmall),
        ?widget.legend,
      ],
    );
  }
}

class _Scatter3dPainter extends CustomPainter {
  _Scatter3dPainter({
    required this.batches,
    required this.pointCount,
    required this.fade,
    required this.ranges,
    required this.view,
    required this.axes,
    required this.dot,
    required this.grid,
    required this.text,
  });

  final List<_Batch> batches;
  final int pointCount;
  final double fade;
  final _Ranges ranges;
  final Scatter3dView view;
  final (Scatter3dAxis, Scatter3dAxis, Scatter3dAxis) axes;
  final Color dot;
  final Color grid;
  final TextStyle text;

  @override
  void paint(Canvas canvas, Size size) {
    final (rx, ry, rz) = ranges;
    // Achsen ab der Ecke (−1, −1, −1), beschriftet mit Name und Bereich.
    final (ax, ay, az) = axes;
    final labels = [
      for (final (i, (axis, range)) in [(ax, rx), (ay, ry), (az, rz)].indexed)
        TextPainter(
          text: TextSpan(
            style: text.copyWith(
              color: scatter3dAxisColors[i],
              fontWeight: FontWeight.w600,
            ),
            children: [
              TextSpan(text: axis.name),
              TextSpan(
                text: '\n${axis.format(range.$1)} – ${axis.format(range.$2)}',
                style: const TextStyle(fontWeight: FontWeight.w400),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          // Schmal genug, dass zwei Beschriftungen nebeneinander passen;
          // lange Namen brechen um („Beschleunigung“ / „(m/s²)“).
        )..layout(maxWidth: size.width * 0.34),
    ];
    final layout = scatter3dLayout(size, view, [
      for (final tp in labels) tp.size,
    ]);
    final scale = layout.scale;
    final center = layout.center;
    Offset screen(double x, double y, double z) {
      final (sx, sy, _) = view.project(x, y, z);
      return center + Offset(sx * scale, -sy * scale);
    }

    // Kanten des Würfels.
    final edge = Paint()
      ..color = grid
      ..strokeWidth = 1;
    const c = [-1.0, 1.0];
    for (final a in c) {
      for (final b in c) {
        canvas
          ..drawLine(screen(-1, a, b), screen(1, a, b), edge)
          ..drawLine(screen(a, -1, b), screen(a, 1, b), edge)
          ..drawLine(screen(a, b, -1), screen(a, b, 1), edge);
      }
    }

    // Punkte in vier Tiefenstufen von hinten nach vorn, je Stufe und Farbe
    // alle auf einmal (statt jeden Punkt einzeln, nach Tiefe sortiert):
    // hält das Drehen auch mit vielen Punkten flüssig. Ausblendende und
    // einblendende Punkte mit passender Deckkraft.
    const layers = 4;
    final t = fade;
    final sqrt3 = math.sqrt(3);
    final radius = pointCount > 1000 ? 2.0 : 3.0;
    final drawn = <(Color, double, int, Float32List)>[];
    for (final b in batches) {
      final visible = switch (b.state) {
        _BatchState.entering => t,
        _BatchState.leaving => 1 - t,
        _BatchState.shown => 1.0,
      };
      if (visible <= 0) continue;
      final xyz = b.xyz;
      final n = xyz.length ~/ 3;
      final pos = Float32List(n * 2);
      final layer = Uint8List(n);
      final counts = List.filled(layers, 0);
      for (var i = 0; i < n; i++) {
        final (sx, sy, d) = view.project(
          scatter3dNorm(xyz[i * 3], rx),
          scatter3dNorm(xyz[i * 3 + 1], ry),
          scatter3dNorm(xyz[i * 3 + 2], rz),
        );
        pos[i * 2] = center.dx + sx * scale;
        pos[i * 2 + 1] = center.dy - sy * scale;
        // d von −√3 (hinten) bis √3 (vorn).
        final l = math.min(
          layers - 1,
          (((d / sqrt3) + 1) / 2 * layers).floor(),
        );
        layer[i] = math.max(0, l);
        counts[layer[i]]++;
      }
      for (var l = 0; l < layers; l++) {
        if (counts[l] == 0) continue;
        final out = Float32List(counts[l] * 2);
        var k = 0;
        for (var i = 0; i < n; i++) {
          if (layer[i] != l) continue;
          out[k++] = pos[i * 2];
          out[k++] = pos[i * 2 + 1];
        }
        drawn.add((b.color ?? dot, visible, l, out));
      }
    }
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var l = 0; l < layers; l++) {
      final near = (l + 0.5) / layers;
      paint.strokeWidth = 2 * radius * (0.7 + 0.6 * near);
      for (final (color, visible, layer, pts) in drawn) {
        if (layer != l) continue;
        paint.color = color.withValues(alpha: (0.35 + 0.5 * near) * visible);
        canvas.drawRawPoints(PointMode.points, pts, paint);
      }
    }

    // Achsen ab der Ecke (−1, −1, −1) farbig, Schrift neben der Mitte.
    final origin = screen(-1, -1, -1);
    final ends = [screen(1, -1, -1), screen(-1, 1, -1), screen(-1, -1, 1)];
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
        origin,
        ends[i],
        Paint()
          ..color = scatter3dAxisColors[i]
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
      final at = layout.labels[i];
      if (at == null) continue;
      labels[i].paint(
        canvas,
        Offset(
          at.left.clamp(0, math.max(0, size.width - at.width)),
          at.top.clamp(0, math.max(0, size.height - at.height)),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_Scatter3dPainter old) => true;
}

/// Mitte und Maßstab des Würfels sowie die Lage der Achsenschrift (x, y, z;
/// `null` = weggelassen) in einem Bild der Größe [size].
///
/// Der Würfel ist so groß, dass er in dieser Ansicht mit Platz für die
/// Schrift passt; Maß ist die am weitesten entfernte Ecke (zwischen √2 von
/// vorn und √3 schräg), damit er beim Drehen nur wenig atmet. Ragt eine
/// Schrift aus dem Bild, rückt das Ganze nur so weit, dass sie passt (sonst
/// bleibt es in der Mitte); fehlt auf beiden Seiten Platz, wird es kleiner,
/// aber höchstens um [scatter3dMinShrink]: Der Würfel ist das Wichtigste,
/// notfalls ragt die Schrift ein Stück in ihn hinein.
/// Kleiner als dieser Anteil wird der Würfel wegen der Schrift nie.
const scatter3dMinShrink = 0.9;

({Offset center, double scale, List<Rect?> labels}) scatter3dLayout(
  Size size,
  Scatter3dView view,
  List<Size> labelSizes,
) {
  const corners = [-1.0, 1.0];
  var reach = 0.0;
  for (final cx in corners) {
    for (final cy in corners) {
      for (final cz in corners) {
        final (px, py, _) = view.project(cx, cy, cz);
        reach = math.max(reach, math.sqrt(px * px + py * py));
      }
    }
  }
  var scale = math.min(size.width, size.height) / 2 / reach * 0.74;
  final minScale = scale * scatter3dMinShrink;
  var center = size.center(Offset.zero);
  Offset screen(double x, double y, double z) {
    final (sx, sy, _) = view.project(x, y, z);
    return center + Offset(sx * scale, -sy * scale);
  }

  List<Rect?> labels() {
    final origin = screen(-1, -1, -1);
    return [
      for (final (i, end) in [
        screen(1, -1, -1),
        screen(-1, 1, -1),
        screen(-1, -1, 1),
      ].indexed)
        _labelRect(origin, end, center, scale, labelSizes[i]),
    ];
  }

  const pad = 4.0;
  for (var round = 0; round < 12; round++) {
    var box = Rect.fromCenter(center: center, width: 0, height: 0);
    for (final cx in corners) {
      for (final cy in corners) {
        for (final cz in corners) {
          final p = screen(cx, cy, cz);
          box = box.expandToInclude(Rect.fromLTWH(p.dx, p.dy, 0, 0));
        }
      }
    }
    for (final r in labels()) {
      if (r != null) box = box.expandToInclude(r);
    }
    final room = (Offset.zero & size).deflate(pad);
    if ((box.width > room.width || box.height > room.height) &&
        scale > minScale) {
      scale = math.max(minScale, scale * 0.97);
      continue;
    }
    // Nur so weit verschieben, wie nötig (zu groß: mittig).
    double shift(double lo, double hi, double min, double max) =>
        hi - lo > max - min
        ? (min + max - lo - hi) / 2
        : lo < min
        ? min - lo
        : hi > max
        ? max - hi
        : 0;
    center += Offset(
      shift(box.left, box.right, room.left, room.right),
      shift(box.top, box.bottom, room.top, room.bottom),
    );
    break;
  }
  return (center: center, scale: scale, labels: labels());
}

/// Schrift einer Achse von [origin] bis [end]: neben die Mitte der Kante,
/// quer dazu nach außen (weg von [center]) und so weit, dass sie die Kante
/// nicht berührt. `null`, wenn die Achse fast auf den Betrachter zeigt (die
/// Schrift läge auf der Ecke; die Legende nennt sie trotzdem).
Rect? _labelRect(
  Offset origin,
  Offset end,
  Offset center,
  double scale,
  Size label,
) {
  if ((end - origin).distance < scale * 0.5) return null;
  final mid = Offset.lerp(origin, end, 0.5)!;
  final along = (end - origin) / (end - origin).distance;
  var dir = Offset(-along.dy, along.dx);
  final out = mid - center;
  if (dir.dx * out.dx + dir.dy * out.dy < 0) dir = -dir;
  final reach =
      8 + (dir.dx.abs() * label.width + dir.dy.abs() * label.height) / 2;
  return Rect.fromCenter(
    center: mid + dir * reach,
    width: label.width,
    height: label.height,
  );
}
