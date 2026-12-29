import 'package:flutter/material.dart';

import 'data.dart';
import 'fx.dart';
import 'home.dart';
import 'login.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.load();
  runApp(IdontApp(state));
}

class IdontApp extends StatelessWidget {
  const IdontApp(this.state, {super.key});
  final AppState state;

  ThemeData _theme() {
    look = palettes[state.palette];
    final accent = state.a;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(look.radius * .75));
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Vazirmatn',
      scaffoldBackgroundColor: look.bg,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark)
          .copyWith(primary: accent, onPrimary: onAccent(accent), surface: look.bg),
      appBarTheme: AppBarTheme(backgroundColor: look.bg),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(64, 52), shape: shape)),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 48), shape: shape, side: BorderSide(color: accent))),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          title: state.brandName,
          debugShowCheckedModeBanner: false,
          theme: _theme(),
          builder: (context, child) => Reveal(key: revealKey, child: Directionality(textDirection: TextDirection.rtl, child: child!)),
          home: Splash(state),
        ),
      );
}

class Splash extends StatefulWidget {
  const Splash(this.state, {super.key});
  final AppState state;
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..forward();

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await Future.wait([widget.state.refreshBrand(), Future<void>.delayed(const Duration(milliseconds: 2000))]);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 600),
      pageBuilder: (_, __, ___) => widget.state.subUrl.isEmpty ? Login(widget.state) : Home(widget.state),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
    ));
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Backdrop(
          state: widget.state,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(
              width: 260,
              height: 260,
              child: Stack(alignment: Alignment.center, children: [
                for (var i = 0; i < 3; i++)
                  AnimatedBuilder(
                    animation: c,
                    builder: (_, __) {
                      final wave = Curves.easeOut.transform((c.value * 1.6 - i * .25).clamp(0.0, 1.0).toDouble());
                      return Container(
                        width: 110 + 150 * wave,
                        height: 110 + 150 * wave,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: widget.state.a.withOpacity(.5 * (1 - wave)), width: 2),
                        ),
                      );
                    },
                  ),
                ScaleTransition(
                  scale: CurvedAnimation(parent: c, curve: Curves.elasticOut),
                  child: Logo(state: widget.state, size: 110),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            FadeTransition(
              opacity: c,
              child: Text(widget.state.brandName,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 2)),
            ),
            const SizedBox(height: 40),
            SizedBox(
              width: 140,
              child: AnimatedBuilder(
                animation: c,
                builder: (_, __) => LinearProgressIndicator(
                    value: c.value, minHeight: 4, borderRadius: BorderRadius.circular(4), color: widget.state.a),
              ),
            ),
          ]),
        ),
      );
}
