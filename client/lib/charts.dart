import 'dart:math';

import 'package:flutter/material.dart';

import 'data.dart';
import 'widgets.dart';

/// Draws a chart that grows into place.
class Grow extends StatelessWidget {
  const Grow({super.key, required this.height, required this.painter});
  final double height;
  final CustomPainter Function(double t) painter;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, t, __) => SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: painter(t))),
      );
}

void _grid(Canvas canvas, Size size) {
  final line = Paint()..color = const Color(0x14FFFFFF);
  for (var i = 0; i <= 3; i++) {
    final y = size.height * i / 3;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
  }
}

/// Smooth filled lines: live download and upload.
class SpeedChart extends CustomPainter {
  SpeedChart(this.down, this.up, this.a, this.b, this.t);
  final List<int> down, up;
  final Color a, b;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    _grid(canvas, size);
    final top = [...down, ...up, 1024].reduce(max) * 1.15;
    void series(List<int> values, Color color) {
      if (values.length < 2) return;
      final step = size.width / 59;
      final points = [
        for (var i = 0; i < values.length; i++)
          Offset(size.width - (values.length - 1 - i) * step, size.height - values[i] / top * size.height * t),
      ];
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        final mid = (points[i - 1].dx + points[i].dx) / 2;
        path.cubicTo(mid, points[i - 1].dy, mid, points[i].dy, points[i].dx, points[i].dy);
      }
      final fill = Path.from(path)
        ..lineTo(points.last.dx, size.height)
        ..lineTo(points.first.dx, size.height)
        ..close();
      canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color.withOpacity(.35), color.withOpacity(0)])
                .createShader(Offset.zero & size));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = color);
      canvas.drawCircle(points.last, 4, Paint()..color = color);
    }

    series(up, b);
    series(down, a);
  }

  @override
  bool shouldRepaint(SpeedChart old) => true;
}

/// Rounded bars, one per day.
class DayBars extends CustomPainter {
  DayBars(this.values, this.color, this.t);
  final List<int> values;
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    _grid(canvas, size);
    if (values.isEmpty) return;
    final top = max(1, values.reduce(max));
    final slot = size.width / values.length;
    for (var i = 0; i < values.length; i++) {
      final height = max(4.0, values[i] / top * size.height * t);
      final rect = Rect.fromLTWH(i * slot + slot * .22, size.height - height, slot * .56, height);
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(8)),
          Paint()
            ..shader = LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color, color.withOpacity(i == values.length - 1 ? .6 : .2)])
                .createShader(rect));
    }
  }

  @override
  bool shouldRepaint(DayBars old) => true;
}

class _Ring extends CustomPainter {
  _Ring(this.part, this.color);
  final double part;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..color = const Color(0x14FFFFFF);
    canvas.drawArc(rect.deflate(12), 0, 2 * pi, false, track);
    if (part <= 0) return;
    canvas.drawArc(
        rect.deflate(12),
        -pi / 2,
        2 * pi * part,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  @override
  bool shouldRepaint(_Ring old) => old.part != part || old.color != color;
}

/// What is left of the volume, as a ring.
class VolumeRing extends StatelessWidget {
  const VolumeRing({super.key, required this.used, required this.total, required this.color});
  final int used, total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final part = total == 0 ? 1.0 : (1 - used / total).clamp(0.0, 1.0).toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: part),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (_, value, __) => SizedBox(
        width: 180,
        height: 180,
        child: CustomPaint(
          painter: _Ring(value, color),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(total == 0 ? '∞' : bytes(max(0, total - used)),
                textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            Text(total == 0 ? 'نامحدود' : 'مونده از ${bytes(total)}',
                style: const TextStyle(color: mist, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}
