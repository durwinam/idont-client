import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:url_launcher/url_launcher.dart';

import 'charts.dart';
import 'data.dart';
import 'icons.dart';
import 'diagnose.dart';
import 'engine.dart';
import 'fx.dart';
import 'login.dart';
import 'map.dart';
import 'notify.dart';
import 'renew.dart';
import 'widgets.dart';

class Home extends StatefulWidget {
  const Home(this.state, {super.key});
  final AppState state;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  final status = ValueNotifier(V2RayStatus());
  late final Engine engine = Engine((s) {
    if (!mounted) return;
    if (s.state == 'CONNECTED' && status.value.state != 'CONNECTED') {
      burstAt = DateTime.now();
      HapticFeedback.mediumImpact();
    }
    status.value = s;
    final live = s.state == 'CONNECTED';
    down.add(live ? s.downloadSpeed : 0);
    up.add(live ? s.uploadSpeed : 0);
    if (down.length > 60) down.removeAt(0);
    if (up.length > 60) up.removeAt(0);
  });
  final down = <int>[], up = <int>[];
  int page = 0;
  DateTime burstAt = DateTime(0);
  BuildContext? homeCard;
  late final AppLifecycleListener lifecycle = AppLifecycleListener(onExitRequested: () async {
    if (Platform.isWindows) await engine.stop(); // restore the system proxy
    return AppExitResponse.exit;
  });
  Subscription? sub;
  Server? selected, best;
  bool loading = false, connecting = false;
  String? error;
  DateTime? updated;

  bool get on => status.value.state == 'CONNECTED';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lifecycle;
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lifecycle.dispose();
    status.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final old = updated == null || DateTime.now().difference(updated!) > const Duration(minutes: 10);
    if (s == AppLifecycleState.resumed && old) _refresh();
  }

  Future<void> _init() async {
    await startNotifications();
    try {
      await engine.initialize();
    } catch (_) {
      // Servers are still listed; connecting reports its own error.
    }
    await _refresh();
  }

  /// Updates the servers, tests them and suggests the fastest one.
  Future<void> _refresh() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final fresh = await fetchSubscription(widget.state.subUrl, widget.state.deviceId);
      if (!mounted) return;
      final previous = selected?.name ?? widget.state.prefs.getString('server');
      _record(fresh.used);
      setState(() {
        sub = fresh;
        best = null;
        selected = fresh.servers.where((s) => s.name == previous).firstOrNull ?? fresh.servers.firstOrNull;
        updated = DateTime.now();
      });
      notifyAccount(widget.state, fresh).catchError((_) {});
      await _pingAll(fresh.servers);
    } catch (e) {
      if (mounted) setState(() => error = e is String ? e : 'به‌روزرسانی ناموفق بود');
    }
    if (mounted) setState(() => loading = false);
  }

  /// Daily usage, measured between refreshes since the app was installed.
  Map<String, int> get _days30 => (jsonDecode(widget.state.prefs.getString('usage') ?? '{}') as Map).cast<String, int>();

  void _record(int used) {
    final prefs = widget.state.prefs;
    final last = prefs.getInt('lastUsed');
    prefs.setInt('lastUsed', used);
    if (last == null) return;
    final usage = _days30;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    // A smaller number means the volume was renewed or reset.
    usage[today] = (usage[today] ?? 0) + (used >= last ? used - last : used);
    final keys = usage.keys.toList()..sort();
    while (keys.length > 30) {
      usage.remove(keys.removeAt(0));
    }
    prefs.setString('usage', jsonEncode(usage));
  }

  Future<void> _pingAll(List<Server> servers) async {
    for (var i = 0; i < servers.length && mounted; i += 4) {
      await Future.wait(servers.sublist(i, min(i + 4, servers.length)).map((s) async {
        try {
          s.ping = await engine.delay(s);
        } catch (_) {
          s.ping = -1;
        }
      }));
      if (mounted) setState(() {});
    }
    if (!mounted) return;
    final alive = servers.where((s) => (s.ping ?? -1) > 0).toList()..sort((x, y) => x.ping!.compareTo(y.ping!));
    setState(() {
      best = alive.firstOrNull;
      if (widget.state.prefs.getString('server') == null && !on) selected = best ?? selected;
    });
  }

  Future<void> _toggle() async {
    if (connecting) return; // a second tap must not start twice
    HapticFeedback.selectionClick();
    if (on || status.value.state == 'CONNECTING') {
      await engine.stop();
      return;
    }
    final server = selected;
    if (server == null) return;
    if (_tun && !await _admin()) return;
    engine.tun = _tun;
    setState(() => connecting = true);
    try {
      if (!await engine.start(server)) throw 'failed';
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتصال ناموفق بود')));
    }
    if (mounted) setState(() => connecting = false);
  }

  Widget _ping(Server s) {
    final p = s.ping;
    final color = p == null || p < 0 ? mist : p < 400 ? const Color(0xFF3DDC84) : Colors.orange;
    final bars = p == null || p < 0 ? 0 : p < 200 ? 4 : p < 400 ? 3 : p < 800 ? 2 : 1;
    if (p == null && loading) return Wave(widget.state.a);
    return Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
      Text(p == null ? '…' : p < 0 ? '—' : '$p ms',
          textDirection: TextDirection.ltr, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      const SizedBox(width: 8),
      for (var i = 0; i < 4; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          width: 4,
          height: 6.0 + i * 4,
          margin: const EdgeInsets.only(right: 2),
          decoration: BoxDecoration(
              color: i < bars ? color : const Color(0x22FFFFFF), borderRadius: BorderRadius.circular(2)),
        ),
    ]);
  }

  Future<void> _choose(Server? s) async {
    if (s == null) {
      await widget.state.prefs.remove('server');
      s = best ?? selected;
    } else {
      await widget.state.set('server', s.name);
    }
    if (s == null || !mounted) return;
    final restart = on && s != selected;
    setState(() {
      selected = s;
      page = 0;
    });
    if (restart) {
      setState(() => connecting = true);
      try {
        await engine.stop();
        if (!await engine.start(s)) throw 'failed';
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتصال ناموفق بود')));
      }
      if (mounted) setState(() => connecting = false);
    }
  }

  Rect? _rect(BuildContext? c) {
    if (c == null || !c.mounted) return null;
    final box = c.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  /// The chosen server card flies to its place on the home screen.
  void _fly(BuildContext from, Server s) {
    final start = _rect(from);
    homeCard = null;
    _choose(s);
    if (start == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
        onEnd: () {
          entry.remove();
          entry.dispose();
        },
        builder: (_, t, __) => Positioned.fromRect(
          rect: Rect.lerp(start, _rect(homeCard) ?? start, t)!,
          child: IgnorePointer(
            child: Opacity(
              opacity: 1 - t * t * t,
              child: Glass(
                child: Text(s.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
  }

  bool get _tun => Platform.isWindows && widget.state.prefs.getInt('tun') == 1;

  /// TUN needs administrator rights; the app restarts to get them.
  Future<bool> _admin() async {
    if (await isAdmin()) return true;
    if (!await relaunchAsAdmin() && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('بدون دسترسی ادمین، TUN کار نمی‌کنه')));
    }
    return false;
  }

  Future<void> _setTun(bool value) async {
    await engine.stop();
    await widget.state.set('tun', value ? 1 : 0);
    engine.tun = value;
    if (value && !await _admin()) await widget.state.set('tun', 0);
  }

  Future<void> _logout() async {
    final navigator = Navigator.of(context);
    final state = widget.state;
    await engine.stop();
    await stopNotifications(state);
    for (final key in ['server', 'usage', 'lastUsed']) {
      await state.prefs.remove(key);
    }
    await state.set('sub', '');
    navigator.pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => Login(state)), (_) => false);
  }

  String _days() {
    final expire = sub?.expire ?? 0;
    if (expire <= 0) return '∞';
    final left = DateTime.fromMillisecondsSinceEpoch(expire * 1000).difference(DateTime.now());
    return left.isNegative ? '۰ روز' : '${left.inDays} روز';
  }

  String _left() {
    final data = sub;
    if (data == null) return '…';
    return data.total == 0 ? '∞' : bytes(max(0, data.total - data.used));
  }

  Widget _stat(String label, String value, String icon) => Expanded(
        child: Glass(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          child: Column(children: [
            Ico(icon, size: 22, color: widget.state.a),
            const SizedBox(height: 4),
            Text(value, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w900)),
            Text(label, style: const TextStyle(color: mist, fontSize: 11)),
          ]),
        ),
      );

  Widget _header(String title, {Widget? action}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [
          Logo(state: widget.state, size: 36),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900))),
          if (action != null) action,
        ]),
      );

  Widget get _refreshButton =>
      IconButton(onPressed: loading ? null : _refresh, icon: const Ico('refresh'));

  Widget _notice() {
    final alert = sub == null ? null : accountAlerts(sub!).firstOrNull;
    final text = error ?? (alert == null ? widget.state.message : '${alert.title} — ${alert.body}');
    if (text.isEmpty) return const SizedBox.shrink();
    final renew = error == null && alert != null && renewUri(widget.state) != null;
    return Glass(
      padding: const EdgeInsets.all(12),
      onTap: renew
          ? () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Renew(widget.state)));
              await _refresh();
            }
          : null,
      child: Row(children: [
        Expanded(child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis)),
        if (renew) Ico('renew', color: widget.state.a),
      ]),
    );
  }

  Widget _home(V2RayStatus s) {
    final state = widget.state;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
      child: Column(children: [
        _header(state.brandName, action: _refreshButton),
        _notice(),
        // The map takes whatever height is left, so short screens stay usable.
        Expanded(child: WorldMap(
                accent: state.a,
                server: selected?.name ?? '',
                on: on,
                busy: connecting || s.state == 'CONNECTING',
                zoom: true)),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Text(on ? 'اتصال امن برقراره' : connecting ? 'در حال اتصال…' : 'برای اتصال لمس کن',
              key: ValueKey('$on$connecting'),
              style: TextStyle(color: on ? state.a : mist, fontWeight: FontWeight.w700)),
        ),
        Text(on ? s.duration : '00:00:00',
            textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w500)),
        Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          if (DateTime.now().difference(burstAt) < const Duration(seconds: 1))
            Burst(state.a, key: ValueKey(burstAt)),
          ConnectButton(
              a: state.a, b: state.b, on: on, busy: connecting || s.state == 'CONNECTING', onTap: _toggle),
        ]),
        const SizedBox(height: 8),
        Builder(builder: (c) {
          homeCard = c;
          return Glass(
          onTap: () => setState(() => page = 1),
          child: Row(children: [
            Ico('globe', color: state.a),
            const SizedBox(width: 12),
            Expanded(
                child: Text(selected?.name ?? 'سروری نیست',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
            if (selected != null) _ping(selected!),
          ]),
          );
        }),
      ]),
    );
  }

  Widget _serverList() {
    final servers = sub?.servers ?? <Server>[];
    return ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 18), children: [
      _header('سرورها', action: _refreshButton),
      if (loading) LinearProgressIndicator(minHeight: 2, color: widget.state.a),
      _notice(),
      Rise(
        child: Glass(
          onTap: () => _choose(null),
          child: Row(children: [
            Ico('bolt', color: widget.state.a),
            const SizedBox(width: 12),
            const Expanded(child: Text('انتخاب خودکار بهترین سرور')),
          ]),
        ),
      ),
      for (var i = 0; i < servers.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Rise(
            order: min(i + 1, 8),
            child: Builder(builder: (card) {
              final tile = AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(look.radius + 1),
                  border: Border.all(
                      color: servers[i] == selected ? widget.state.a : Colors.transparent, width: 1.5),
                ),
                child: Glass(
                  onTap: () => _fly(card, servers[i]),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(servers[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (servers[i] == best)
                          Text('پیشنهادی', style: TextStyle(color: widget.state.a, fontSize: 12)),
                      ]),
                    ),
                    _ping(servers[i]),
                  ]),
                ),
              );
              return servers[i] == best ? Shine(radius: look.radius + 1, child: tile) : tile;
            }),
          ),
        ),
    ]);
  }

  Widget _stats(V2RayStatus s) {
    final state = widget.state;
    final data = sub;
    final usage = _days30;
    final today = DateTime.now();
    final week = [
      for (var i = 6; i >= 0; i--)
        usage[DateTime(today.year, today.month, today.day - i).toIso8601String().substring(0, 10)] ?? 0,
    ];
    const names = ['د', 'س', 'چ', 'پ', 'ج', 'ش', 'ی'];
    Widget title(String text, [String note = '']) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(children: [
            Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w900))),
            Text(note, style: const TextStyle(color: mist, fontSize: 11)),
          ]),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 18), children: [
      _header('آمار', action: _refreshButton),
      Rise(
        child: Glass(
          child: Column(children: [
            title('حجم'),
            VolumeRing(used: data?.used ?? 0, total: data?.total ?? 0, color: state.a),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        _stat('مصرف', data == null ? '…' : bytes(data.used), 'usage'),
        const SizedBox(width: 10),
        _stat('مانده', _left(), 'battery'),
        const SizedBox(width: 10),
        _stat('زمان', data == null ? '…' : _days(), 'clock'),
      ]),
      ...[
        const SizedBox(height: 12),
        Rise(
          order: 1,
          child: Glass(
            child: Column(children: [
              title('سرعت زنده', 'دانلود ${bytes(s.downloadSpeed)}/s · آپلود ${bytes(s.uploadSpeed)}/s'),
              Directionality(
                textDirection: TextDirection.ltr,
                child: SizedBox(
                  height: 130,
                  width: double.infinity,
                  child: CustomPaint(painter: SpeedChart(down, up, state.a, state.b, 1)),
                ),
              ),
            ]),
          ),
        ),
      ],
      const SizedBox(height: 12),
      Rise(
        order: 2,
        child: Glass(
          child: Column(children: [
            title('مصرف ۷ روز اخیر', 'از زمان نصب برنامه'),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Column(children: [
                Grow(height: 130, painter: (t) => DayBars(week, state.a, t)),
                const SizedBox(height: 6),
                Row(children: [
                  for (var i = 6; i >= 0; i--)
                    Expanded(
                      child: Text(names[DateTime(today.year, today.month, today.day - i).weekday - 1],
                          textAlign: TextAlign.center, style: const TextStyle(color: mist, fontSize: 11)),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _profile() {
    final state = widget.state;
    Widget item(int order, String icon, String text, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Rise(
            order: order,
            child: Glass(
              onTap: onTap,
              child: Row(children: [
                Ico(icon, color: state.a),
                const SizedBox(width: 14),
                Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700))),
                const Ico('chevron', color: mist),
              ]),
            ),
          ),
        );
    Future<void> open(Widget page) async {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    }

    return ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 18), children: [
      _header('حساب من'),
      Rise(
        child: Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('رنگ برنامه', style: TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            SizedBox(
              height: 168,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: palettes.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => ThemePreview(
                  name: palettes[i].name,
                  a: i == 0 ? state.brandA : palettes[i].a,
                  b: i == 0 ? state.brandB : palettes[i].b,
                  look: palettes[i],
                  selected: state.palette == i,
                  onTap: (at) => revealKey.currentState?.run(at, () => state.set('palette', i)),
                ),
              ),
            ),
          ]),
        ),
      ),
      if (Platform.isWindows)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Glass(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('حالت TUN (VPN کامل)', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('همه‌ی برنامه‌ها از VPN رد می‌شن', style: TextStyle(color: mist, fontSize: 12)),
              value: _tun,
              onChanged: _setTun,
            ),
          ),
        ),
      if (renewUri(state) != null)
        item(1, 'renew', 'تمدید اشتراک', () async {
          await open(Renew(state));
          await _refresh();
        }),
      item(2, 'pulse', 'تست اتصال', () => open(Diagnose(state, engine))),
      if (state.supportUrl.isNotEmpty)
        item(3, 'headset', 'پشتیبانی',
            () => launchUrl(Uri.parse(state.supportUrl), mode: LaunchMode.externalApplication)),
      item(4, 'logout', 'خروج', _logout),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    const tabs = [
      ('home', 'خانه'),
      ('server', 'سرورها'),
      ('stats', 'آمار'),
      ('user', 'حساب'),
    ];
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => Scaffold(
        body: Backdrop(
          state: state,
          child: SafeArea(
            child: ValueListenableBuilder(
              valueListenable: status,
              builder: (context, V2RayStatus s, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                      position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(anim), child: child),
                ),
                child: KeyedSubtree(
                  key: ValueKey(page),
                  child: switch (page) { 0 => _home(s), 1 => _serverList(), 2 => _stats(s), _ => _profile() },
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          backgroundColor: look.card,
          indicatorColor: state.a.withOpacity(.18),
          selectedIndex: page,
          onDestinationSelected: (i) => setState(() => page = i),
          destinations: [
            for (final (icon, label) in tabs)
              NavigationDestination(icon: Ico(icon, color: mist), selectedIcon: Ico(icon, color: state.a), label: label),
          ],
        ),
      ),
    );
  }
}
