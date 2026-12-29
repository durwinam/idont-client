import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'data.dart';
import 'fx.dart';
import 'icons.dart';

const ink = Color(0xFF070B14), mist = Color(0xFF8C97AD);

/// Text colour that stays readable on a brand colour.
Color onAccent(Color c) => c.computeLuminance() > .4 ? ink : Colors.white;

/// Themed background shared by every screen.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, required this.state, required this.child});
  final AppState state;
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
              center: Alignment.topCenter,
              radius: 1.2,
              colors: [Color.alphaBlend(state.a.withOpacity(.16), look.bg), look.bg]),
        ),
        child: SizedBox.expand(
          child: Stack(fit: StackFit.expand, children: [
            Particles(kind: state.palette, a: state.a, b: state.b),
            child,
          ]),
        ),
      );
}

/// A solid card.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.radius, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final double? radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: look.card.withOpacity(.86),
        borderRadius: BorderRadius.circular(radius ?? look.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

const _shield = '''<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
<path d="M50 6 87 20v27c0 23-15 39-37 47C28 86 13 70 13 47V20z" fill="none" stroke="#fff" stroke-width="6" stroke-linejoin="round"/>
<path d="M55 24 34 54h15l-4 23 22-32H52z" fill="#fff"/></svg>''';

class Logo extends StatelessWidget {
  const Logo({super.key, required this.state, this.size = 96});
  final AppState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = SvgPicture.string(_shield,
        width: size * .58, height: size * .58, colorFilter: ColorFilter.mode(onAccent(state.a), BlendMode.srcIn));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .3),
        color: state.a,
      ),
      child: state.logoUrl.isEmpty
          ? fallback
          : ClipRRect(
              borderRadius: BorderRadius.circular(size * .24),
              child: Image.network(state.logoUrl,
                  width: size * .8, height: size * .8, errorBuilder: (_, __, ___) => fallback),
            ),
    );
  }
}

/// Fades and slides a card in; later cards follow earlier ones.
class Rise extends StatelessWidget {
  const Rise({super.key, this.order = 0, required this.child});
  final int order;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 420 + order * 110),
        curve: Curves.easeOutCubic,
        builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: c)),
        child: child,
      );
}

/// Connect button: orbiting arcs and a tick dial; ripples and a filled core when on.
class ConnectButton extends StatefulWidget {
  const ConnectButton(
      {super.key, required this.a, required this.b, required this.on, required this.busy, required this.onTap});
  final Color a, b;
  final bool on, busy;
  final VoidCallback onTap;
  @override
  State<ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<ConnectButton> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 4));
  bool down = false;

  void _run() => widget.on || widget.busy ? c.repeat() : c.stop();

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(ConnectButton old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on || old.busy != widget.busy) _run();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.on ? 'قطع اتصال' : 'اتصال',
        child: GestureDetector(
          onTapDown: (_) => setState(() => down = true),
          onTapCancel: () => setState(() => down = false),
          onTapUp: (_) => setState(() => down = false),
          onTap: widget.busy ? null : widget.onTap,
          child: AnimatedScale(
            scale: down ? .92 : 1,
            duration: const Duration(milliseconds: 140),
            child: SizedBox(
              width: 190,
              height: 190,
              child: Stack(alignment: Alignment.center, children: [
                Positioned.fill(child: CustomPaint(painter: _Dial(c, widget.a, widget.b, widget.on, widget.busy))),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 450),
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: widget.on ? [widget.a, widget.b] : const [Color(0xFF1C2740), Color(0xFF0D1424)]),
                    boxShadow: [
                      BoxShadow(color: widget.a.withOpacity(widget.on ? .55 : .18), blurRadius: widget.on ? 38 : 18)
                    ],
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    transitionBuilder: (child, anim) => RotationTransition(
                        turns: Tween(begin: .75, end: 1.0).animate(anim),
                        child: ScaleTransition(scale: anim, child: child)),
                    child: Ico(widget.on ? 'shield' : 'power',
                        key: ValueKey(widget.on), size: 52, color: widget.on ? onAccent(widget.a) : widget.a),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _Dial extends CustomPainter {
  _Dial(this.t, this.a, this.b, this.on, this.busy) : super(repaint: t);
  final Animation<double> t;
  final Color a, b;
  final bool on, busy;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    if (on) {
      for (var i = 0; i < 3; i++) {
        final wave = (t.value * 2 + i / 3) % 1;
        canvas.drawCircle(
            centre,
            58 + 36 * wave,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = a.withOpacity(.5 * (1 - wave)));
      }
    }
    final turn = t.value * 2 * pi * (busy ? 4 : 1);
    for (var i = 0; i < 48; i++) {
      final angle = i * 2 * pi / 48;
      final glow = busy ? .5 + .5 * sin(angle * 2 - turn) : on ? 1.0 : .25;
      final dir = Offset(cos(angle), sin(angle));
      canvas.drawLine(
          centre + dir * 84,
          centre + dir * 91,
          Paint()
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round
            ..color = Color.lerp(a, b, i / 48)!.withOpacity(.2 + .7 * glow));
    }
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final ring = Rect.fromCircle(center: centre, radius: 70);
    canvas.drawArc(ring, turn, pi * .6, false, arc..color = a);
    canvas.drawArc(ring, turn + pi, pi * .35, false, arc..color = b);
  }

  @override
  bool shouldRepaint(_Dial old) => old.on != on || old.busy != busy || old.a != a || old.b != b;
}

/// A tiny picture of the app in one colour theme.
class ThemePreview extends StatelessWidget {
  const ThemePreview(
      {super.key, required this.name, required this.a, required this.b, required this.selected, required this.onTap,
      required this.look});
  final Palette look;
  final String name;
  final Color a, b;
  final bool selected;
  final ValueChanged<Offset> onTap;

  Widget _bar(double width, Color color, [double height = 5]) => Container(
      width: width, height: height, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)));

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: name,
        child: GestureDetector(
          onTapUp: (d) => onTap(d.globalPosition),
          child: Column(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 84,
              height: 140,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: look.bg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: selected ? a : const Color(0x22FFFFFF), width: selected ? 2.5 : 1),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Row(children: [_bar(10, a, 10), const SizedBox(width: 4), _bar(28, mist)]),
                Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final h in const [10.0, 18.0, 13.0, 26.0, 20.0])
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: _bar(6, b.withOpacity(.7), h)),
                ]),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [a, b]),
                    boxShadow: [BoxShadow(color: a.withOpacity(.5), blurRadius: 12)],
                  ),
                  child: Ico('power', size: 20, color: onAccent(a)),
                ),
                Container(height: 18, decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(7))),
              ]),
            ),
            const SizedBox(height: 6),
            Text(name, style: TextStyle(fontSize: 12, color: selected ? a : mist)),
          ]),
        ),
      );
}
