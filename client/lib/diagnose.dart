import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'data.dart';
import 'icons.dart';
import 'engine.dart';

/// Checks step by step why the account does not connect.
class Diagnose extends StatefulWidget {
  const Diagnose(this.state, this.engine, {super.key});
  final AppState state;
  final Engine engine;
  @override
  State<Diagnose> createState() => _DiagnoseState();
}

class _Step {
  _Step(this.ok, this.title, [this.hint = '']);
  final bool ok;
  final String title, hint;
}

class _DiagnoseState extends State<Diagnose> {
  final steps = <_Step>[];
  bool running = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _add(bool ok, String title, [String hint = '']) {
    if (mounted) setState(() => steps.add(_Step(ok, title, hint)));
  }

  Future<bool> _reach(String url) async {
    try {
      await http.head(Uri.parse(url)).timeout(const Duration(seconds: 8));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _run() async {
    setState(() {
      steps.clear();
      running = true;
    });
    final sub = Uri.parse(widget.state.subUrl);
    final panel = await _reach(sub.origin);
    if (panel) {
      _add(true, 'اینترنت و دسترسی به پنل');
    } else {
      final internet = await _reach('https://www.google.com/generate_204') || await _reach('https://www.aparat.com');
      _add(false, internet ? 'پنل در دسترس نیست' : 'اینترنت وصل نیست',
          internet ? 'ممکنه آدرس پنل فیلتر یا خاموش باشه؛ به ادمین خبر بده' : 'وای‌فای یا دیتای گوشی رو چک کن');
    }
    if (panel) await _account();
    if (mounted) setState(() => running = false);
  }

  Future<void> _account() async {
    final Subscription data;
    try {
      data = await fetchSubscription(widget.state.subUrl, widget.state.deviceId);
    } catch (e) {
      _add(false, 'دریافت اشتراک', e is String ? e : 'دریافت نشد؛ از ادمین لینک یا کد جدید بگیر');
      return;
    }
    _add(true, 'دریافت اشتراک');
    final expired = data.expire > 0 && data.expire * 1000 < DateTime.now().millisecondsSinceEpoch;
    _add(!expired, 'تاریخ انقضا', expired ? 'اشتراکت تموم شده؛ تمدید کن' : '');
    final full = data.total > 0 && data.used >= data.total;
    _add(!full, 'حجم', full ? 'حجمت تموم شده؛ تمدید کن' : '');
    if (data.servers.isEmpty) {
      _add(false, 'سرورها', 'سروری برای این اکانت فعال نیست؛ به ادمین خبر بده');
      return;
    }
    var alive = 0;
    for (final server in data.servers.take(12)) {
      try {
        if (await widget.engine.delay(server) > 0) alive++;
      } catch (_) {}
      if (!mounted) return;
    }
    final total = data.servers.length > 12 ? 12 : data.servers.length;
    _add(alive > 0, 'سرورها: $alive از $total جواب دادن',
        alive == 0 ? 'اینترنتت رو عوض کن (مثلاً دیتا به‌جای وای‌فای)؛ اگه درست نشد به ادمین خبر بده' : '');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تست اتصال')),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          for (final s in steps)
            ListTile(
              leading: Ico(s.ok ? 'check' : 'cross',
                  color: s.ok ? Colors.green : Theme.of(context).colorScheme.error),
              title: Text(s.title),
              subtitle: s.hint.isEmpty ? null : Text(s.hint),
            ),
          if (running)
            const LinearProgressIndicator()
          else
            FilledButton(onPressed: _run, child: const Text('تست دوباره')),
        ]),
      );
}
