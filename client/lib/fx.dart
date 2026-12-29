import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Floating particles behind every screen; each theme has its own kind.
class Particles extends StatefulWidget {
  const Particles({super.key, required this.kind, required this.a, required this.b});
  final int kind;
  final Color a, b;
  @override
  State<Particles> createState() => _ParticlesState();
}

class _ParticlesState extends State<Particles> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _Fx(c, widget.kind, widget.a, widget.b))));
}

class _Fx extends CustomPainter {
  _Fx(this.t, this.kind, this.a, this.b) : super(repaint: t);
  final Animation<double> t;
  final int kind;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Random(7), v = t.value, turn = v * 2 * pi, h = size.height;
    for (var i = 0; i < 26; i++) {
      final x = r.nextDouble() * size.width, y = r.nextDouble() * h, s = .3 + r.nextDouble() * .7;
      final phase = r.nextDouble() * 2 * pi, speed = 1 + r.nextInt(3); // whole numbers loop without a jump
      final p = Paint()..color = (i.isOdd ? a : b).withOpacity(.1 + .3 * s);
      final rise = (y - v * h * speed) % h, fall = (y + v * h * speed) % h;
      final sway = x + sin(turn * 6 + phase) * 8;
      switch (kind) {
        case 1: // embers
          canvas.drawCircle(Offset(sway, rise), 2.5 * s, p);
        case 2: // bubbles
          canvas.drawCircle(Offset(sway, rise), 7 * s, p..style = PaintingStyle.stroke);
        case 3: // fireflies
          final glow = max(0.0, sin(turn * 6 + phase));
          canvas.drawCircle(Offset(x + sin(turn * speed + phase) * 30, y + cos(turn * speed + phase) * 25), 3,
              p..color = b.withOpacity(.8 * glow));
        case 4: // gems
          final d = 7 * s;
          canvas.drawPath(
              Path()
                ..addPolygon(
                    [Offset(x, fall - d), Offset(x + d * .6, fall), Offset(x, fall + d), Offset(x - d * .6, fall)], true),
              p);
        default: // data streaks
          canvas.drawRect(Rect.fromLTWH(x, (y + v * h * speed * 2) % h, 1.5, 18 * s), p);
      }
    }
    if (kind == 2) {
      for (var j = 0; j < 2; j++) {
        final path = Path()..moveTo(0, h);
        for (var x = 0.0; x <= size.width + 10; x += 10) {
          path.lineTo(x, h - 110 + j * 20 + sin(x / 55 + turn * (4 + j * 2)) * 14);
        }
        canvas.drawPath(path..lineTo(size.width, h), Paint()..color = (j == 0 ? b : a).withOpacity(.14));
      }
    }
  }

  @override
  bool shouldRepaint(_Fx old) => old.kind != kind || old.a != a || old.b != b;
}

/// Bars that wave while a server is being tested.
class Wave extends StatefulWidget {
  const Wave(this.color, {super.key});
  final Color color;
  @override
  State<Wave> createState() => _WaveState();
}

class _WaveState extends State<Wave> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 18,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < 4; i++)
              Container(
                width: 4,
                height: (6 + i * 4) * (.3 + .7 * (.5 + .5 * sin(c.value * 2 * pi - i * .8))),
                margin: const EdgeInsets.only(right: 2),
                color: widget.color,
              ),
          ]),
        ),
      );
}

/// One pass of light over the suggested server.
class Shine extends StatelessWidget {
  const Shine({super.key, required this.child, required this.radius});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(children: [
          child,
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: -1, end: 1),
                duration: const Duration(milliseconds: 1100),
                builder: (_, v, c) => FractionalTranslation(translation: Offset(v, 0), child: c),
                child: const DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x30FFFFFF), Color(0x00FFFFFF)]))),
              ),
            ),
          ),
        ]),
      );
}

/// A ring that bursts out of the connect button.
class Burst extends StatelessWidget {
  const Burst(this.color, {super.key});
  final Color color;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOut,
          builder: (_, v, __) => Transform.scale(
            scale: .6 + 5 * v,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, border: Border.all(color: color.withOpacity(1 - v), width: 2)),
            ),
          ),
        ),
      );
}

final revealKey = GlobalKey<RevealState>();

/// Changes the theme with a circle that opens from the touched point.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child});
  final Widget child;
  @override
  State<Reveal> createState() => RevealState();
}

class RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  final boundary = GlobalKey();
  ui.Image? old;
  Offset at = Offset.zero;
  bool busy = false;

  Future<void> run(Offset point, VoidCallback change) async {
    if (busy) return;
    busy = true;
    try {
      final box = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      if (!mounted) return;
      setState(() {
        old = image;
        at = point;
        c.value = 0;
      });
      change();
      await c.forward();
    } catch (_) {
      change();
    } finally {
      busy = false;
      final image = old;
      if (mounted && image != null) {
        setState(() => old = null);
        WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
      }
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(textDirection: TextDirection.ltr, fit: StackFit.expand, children: [
        RepaintBoundary(key: boundary, child: widget.child),
        if (old != null)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: c,
              builder: (_, child) => ClipPath(clipper: _Hole(at, Curves.easeInOut.transform(c.value)), child: child),
              child: RawImage(image: old, fit: BoxFit.fill),
            ),
          ),
      ]);
}

class _Hole extends CustomClipper<Path> {
  _Hole(this.at, this.t);
  final Offset at;
  final double t;
  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(Rect.fromCircle(center: at, radius: size.longestSide * 1.5 * t));
  @override
  bool shouldReclip(_Hole old) => old.t != t;
}
