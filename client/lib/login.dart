import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';
import 'icons.dart';
import 'home.dart';
import 'map.dart';
import 'widgets.dart';

class Login extends StatefulWidget {
  const Login(this.state, {super.key});
  final AppState state;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> with SingleTickerProviderStateMixin {
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  final code = TextEditingController();
  final link = TextEditingController();
  bool useLink = false, busy = false;
  int fails = 0;
  String? error;

  @override
  void dispose() {
    pulse.dispose();
    code.dispose();
    link.dispose();
    super.dispose();
  }

  Future<void> _enter(String input) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = latinDigits(input.trim());
      final url = RegExp(r'^\d{6}$').hasMatch(value) ? await widget.state.redeem(value) : value;
      if (!url.startsWith('https://') && !url.startsWith('http://')) throw 'لینک ساب معتبر نیست';
      // A code is single use: keep the link even if the first download fails.
      if (value == url) await fetchSubscription(url, widget.state.deviceId);
      await widget.state.set('sub', url);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => Home(widget.state)));
    } catch (e) {
      code.clear(); // a full field would ignore the next attempt
      HapticFeedback.heavyImpact();
      fails++;
      if (mounted) setState(() => error = e is String ? e : 'ارتباط برقرار نشد');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _Scanner()));
    if (value != null) await _enter(value);
  }

  Widget _codeBoxes() => Stack(children: [
        TweenAnimationBuilder<double>(
          key: ValueKey(fails),
          tween: Tween(begin: fails == 0 ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 450),
          builder: (_, t, row) => Transform.translate(offset: Offset(sin(t * pi * 4) * 12 * (1 - t), 0), child: row),
          child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (var i = 0; i < 6; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 42,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: Colors.white.withOpacity(.08),
                  border: Border.all(
                      color: i == code.text.length ? widget.state.b : widget.state.a.withOpacity(.35), width: 2),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutBack,
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Text(i < code.text.length ? code.text[i] : '',
                      key: ValueKey(i < code.text.length),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                ),
              ),
          ]),
        )),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: code,
              autofocus: true,
              keyboardType: TextInputType.number,
              // Persian and Arabic keyboards type their own digits.
              inputFormatters: [TextInputFormatter.withFunction((_, v) => v.copyWith(text: latinDigits(v.text))),
                  FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              onChanged: (v) {
                setState(() {});
                if (v.length == 6) _enter(v);
              },
            ),
          ),
        ),
      ]);

  /// Logo of the brand inside slowly spreading rings.
  Widget _hero() => SizedBox(
        width: 220,
        height: 220,
        child: AnimatedBuilder(
          animation: pulse,
          child: Logo(state: widget.state, size: 104),
          builder: (_, logo) => Stack(alignment: Alignment.center, children: [
            for (var i = 0; i < 3; i++)
              Builder(builder: (_) {
                final wave = (pulse.value + i / 3) % 1;
                return Container(
                  width: 110 + 110 * wave,
                  height: 110 + 110 * wave,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: widget.state.a.withOpacity(.55 * (1 - wave)), width: 1.5),
                  ),
                );
              }),
            logo!,
          ]),
        ),
      );

  /// Everything here comes from the brand of the panel: logo, name, colours, message and support.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final state = widget.state;
          return Scaffold(
            body: Backdrop(
              state: state,
              child: Stack(children: [
                Positioned(
                    top: 0, left: 0, right: 0, height: 320, child: WorldMap(accent: state.a, server: 'germany', on: true)),
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.center,
                            colors: [look.bg.withOpacity(0), look.bg.withOpacity(.85)]),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(22),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Column(children: [
                          Rise(child: _hero()),
                          Rise(
                            order: 1,
                            child: Text(state.brandName,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
                          ),
                          Rise(
                            order: 2,
                            child: Text(state.message.isEmpty ? 'اینترنت آزاد و امن، با یک لمس' : state.message,
                                textAlign: TextAlign.center, style: const TextStyle(color: mist)),
                          ),
                          const SizedBox(height: 22),
                          Rise(
                            order: 3,
                            child:
                  Glass(
                    child: Column(children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('کد ۶ رقمی'), icon: Ico('hash', size: 18)),
                          ButtonSegment(value: true, label: Text('لینک ساب'), icon: Ico('link', size: 18)),
                        ],
                        selected: {useLink},
                        onSelectionChanged: (s) => setState(() => useLink = s.first),
                      ),
                      const SizedBox(height: 20),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: useLink
                            ? Column(key: const ValueKey('link'), children: [
                                TextField(
                                  controller: link,
                                  textDirection: TextDirection.ltr,
                                  decoration: const InputDecoration(hintText: 'https://…', border: OutlineInputBorder()),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                    onPressed: busy ? null : () => _enter(link.text), child: const Text('ورود')),
                              ])
                            : KeyedSubtree(key: const ValueKey('code'), child: _codeBoxes()),
                      ),
                      const SizedBox(height: 16),
                      if (busy) const CircularProgressIndicator(),
                      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      if (!Platform.isWindows) TextButton.icon(
                          onPressed: busy ? null : _scan,
                          icon: const Ico('qr', size: 20),
                          label: const Text('اسکن QR')),
                    ]),
                  ),
                          ),
                          if (state.supportUrl.isNotEmpty)
                            TextButton.icon(
                              onPressed: () =>
                                  launchUrl(Uri.parse(state.supportUrl), mode: LaunchMode.externalApplication),
                              icon: const Ico('headset', size: 18),
                              label: const Text('پشتیبانی'),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}

class _Scanner extends StatefulWidget {
  const _Scanner();
  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('اسکن QR')),
        body: MobileScanner(onDetect: (capture) {
          final value = capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
          if (done || value == null) return;
          done = true;
          Navigator.of(context).pop(value);
        }),
      );
}
