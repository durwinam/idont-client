import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'data.dart';
import 'land.dart';

/// Server coordinates (latitude, longitude) guessed from the words in its name.
const _places = <String, List<double>>{
  'de|germany|frankfurt|آلمان': [50.1, 8.7],
  'nl|netherlands|amsterdam|هلند': [52.4, 4.9],
  'fr|france|paris|فرانسه': [48.9, 2.3],
  'uk|gb|england|london|انگلیس': [51.5, -0.1],
  'fi|finland|helsinki|فنلاند': [60.2, 24.9],
  'se|sweden|سوئد': [59.3, 18.1],
  'us|usa|america|آمریکا': [39.0, -77.5],
  'ca|canada|کانادا': [43.7, -79.4],
  'tr|turkey|istanbul|ترکیه': [41.0, 29.0],
  'ae|uae|dubai|امارات': [25.2, 55.3],
  'ru|russia|روسیه': [55.8, 37.6],
  'ir|iran|ایران': [35.7, 51.4],
  'sg|singapore|سنگاپور': [1.35, 103.8],
  'jp|japan|ژاپن': [35.7, 139.7],
  'in|india|هند': [19.1, 72.9],
  'au|australia|استرالیا': [-33.9, 151.2],
};

List<double>? placeOf(String name) {
  final text = name.toLowerCase();
  for (final entry in _places.entries) {
    for (final key in entry.key.split('|')) {
      // Short codes must be whole words: "de" must not match inside another word.
      final found = key.length <= 3 ? RegExp('(^|[^a-z])$key([^a-z]|\$)').hasMatch(text) : text.contains(key);
      if (found) return entry.value;
    }
  }
  return null;
}

/// Real coastlines as dots. The camera flies to the server, draws the route and lights the dots.
class WorldMap extends StatefulWidget {
  const WorldMap(
      {super.key, required this.accent, required this.server, required this.on, this.busy = false, this.zoom = false});
  final Color accent;
  final String server;
  final bool on, busy, zoom;
  @override
  State<WorldMap> createState() => _WorldMapState();
}

class _WorldMapState extends State<WorldMap> with TickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  late final move = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final lit = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600), value: 1);
  _Cam from = _whole, to = _whole;

  bool get live => widget.on || widget.busy;

  _Cam get _target {
    final at = placeOf(widget.server);
    if (!widget.zoom || !live || at == null) return _whole;
    final a = _project(at), b = _project(const [35.7, 51.4]);
    return _Cam((a + b) / 2, 2);
  }

  void _fly() {
    from = _Cam.lerp(from, to, Curves.easeInOutCubic.transform(move.value));
    to = _target;
    move.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    to = from = _target;
    move.forward();
    if (live) c.repeat();
  }

  @override
  void didUpdateWidget(WorldMap old) {
    super.didUpdateWidget(old);
    if (old.server != widget.server || old.on != widget.on || old.busy != widget.busy) _fly();
    if (widget.on && !old.on) lit.forward(from: 0);
    if (!live) {
      c.stop();
    } else if (!c.isAnimating) {
      c.repeat();
    }
  }

  @override
  void dispose() {
    c.dispose();
    move.dispose();
    lit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([c, move, lit]),
            builder: (_, __) => CustomPaint(
              size: Size.infinite,
              painter: _Map(_Cam.lerp(from, to, Curves.easeInOutCubic.transform(move.value)), c.value, move.value,
                  lit.value, widget.accent, placeOf(widget.server), widget.on, widget.busy),
            ),
          ),
        ),
      );
}

class _Cam {
  const _Cam(this.centre, this.zoom);
  final Offset centre;
  final double zoom;
  static _Cam lerp(_Cam a, _Cam b, double t) =>
      _Cam(Offset.lerp(a.centre, b.centre, t)!, a.zoom + (b.zoom - a.zoom) * t);
}

const _cell = 10.0;
const _size = Size(landColumns * _cell, landRows * _cell);

const _whole = _Cam(Offset(landColumns * _cell / 2, landRows * _cell / 2), 1);

Offset _project(List<double> at) => Offset(
    (at[1] + 180) / 360 * _size.width, (landTop - at[0]) / (landTop - landBottom) * _size.height);

/// The land dots, decoded once.
final List<Offset> _dots = [
  for (var y = 0; y < landRows; y++)
    for (var x = 0; x < landColumns; x++)
      if ((int.parse(land[y][x ~/ 4], radix: 16) >> (3 - x % 4)) & 1 == 1) Offset((x + .5) * _cell, (y + .5) * _cell)
];

class _Map extends CustomPainter {
  _Map(this.cam, this.t, this.drawn, this.lit, this.accent, this.place, this.on, this.busy);
  final _Cam cam;
  final double t, drawn, lit;
  final Color accent;
  final List<double>? place;
  final bool on, busy;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = min(size.width / _size.width, size.height / _size.height) * cam.zoom;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-cam.centre.dx, -cam.centre.dy);
    final at = place;
    final target = at == null ? null : _project(at);
    Paint pen(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawPoints(ui.PointMode.points, _dots, pen(look.dots, 6.6));
    if (on && target != null) {
      final reach = lit * 600;
      final near = <Offset>[], front = <Offset>[];
      for (final point in _dots) {
        final d = (point - target).distance;
        if (lit < 1 && (reach - d).abs() < 45) {
          front.add(point);
        } else if (d < reach && d < 230) {
          near.add(point);
        }
      }
      canvas.drawPoints(ui.PointMode.points, near, pen(accent.withOpacity(.75), 6.6));
      canvas.drawPoints(ui.PointMode.points, front, pen(accent.withOpacity(.75), 10));
    }
    if (target == null) return;
    final home = _project(const [35.7, 51.4]);
    for (var i = 0; i < 2; i++) {
      final wave = (t + i / 2) % 1;
      canvas.drawCircle(target, 14 + 70 * wave, Paint()..color = accent.withOpacity(.28 * (1 - wave)));
    }
    canvas.drawCircle(target, 14, Paint()..color = accent);
    if (!on && !busy && drawn >= 1) return;
    final top = Offset((home.dx + target.dx) / 2, min(home.dy, target.dy) - 150);
    final arc = Path()
      ..moveTo(home.dx, home.dy)
      ..quadraticBezierTo(top.dx, top.dy, target.dx, target.dy);
    final metric = arc.computeMetrics().first;
    canvas.drawPath(
        metric.extractPath(0, metric.length * drawn),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = accent.withOpacity(.55));
    if (on) {
      for (var i = 0; i < 3; i++) {
        final head = ((t * 2 + i / 3) % 1) * metric.length;
        canvas.drawPath(
            metric.extractPath(max(0, head - 70), head),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 8
              ..strokeCap = StrokeCap.round
              ..color = accent);
      }
    }
    canvas.drawCircle(home, 10, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Map old) => true;
}
