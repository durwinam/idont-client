import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import 'data.dart';
import 'renew.dart';

/// Account notifications: expiry, volume, renewal answers and messages of the panel.
/// Android only; a background job checks the account even while the app is closed.
const _job = 'idont-account';
final _plugin = FlutterLocalNotificationsPlugin();

class Alert {
  const Alert(this.key, this.title, this.body);
  final String key, title, body;
}

/// What is wrong with the volume or the expiry date right now.
List<Alert> accountAlerts(Subscription sub) {
  final alerts = <Alert>[];
  if (sub.expire > 0) {
    final left = DateTime.fromMillisecondsSinceEpoch(sub.expire * 1000).difference(DateTime.now());
    if (left.isNegative) {
      alerts.add(const Alert('expired', 'اشتراکت تموم شد', 'برای ادامه تمدید کن'));
    } else if (left.inDays < 3) {
      alerts.add(Alert('soon', 'اشتراکت رو به پایانه',
          left.inDays == 0 ? 'کمتر از یک روز مونده' : '${left.inDays} روز دیگه مونده'));
    }
  }
  if (sub.total > 0) {
    final left = sub.total - sub.used;
    if (left <= 0) {
      alerts.add(const Alert('full', 'حجمت تموم شد', 'برای ادامه تمدید کن'));
    } else if (left <= sub.total * .1) {
      alerts.add(Alert('low', 'حجمت رو به پایانه', '${bytes(left)} باقی مونده'));
    }
  }
  return alerts;
}

Future<void> _initPlugin() => _plugin.initialize(
    const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));

/// Shows each alert once; it is shown again only after it went away and came back.
Future<void> notifyAccount(AppState state, Subscription sub) async {
  if (!Platform.isAndroid) return;
  await state.prefs.reload(); // the background job writes too
  final before = state.prefs.getStringList('active') ?? [];
  final alerts = accountAlerts(sub);
  if (state.message.isNotEmpty) alerts.add(Alert('msg:${state.message}', state.brandName, state.message));
  final keep = <String>[];
  final uri = renewUri(state);
  if (uri != null) {
    try {
      final r = await http.get(uri).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw 'x';
      final last = (jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>)['last'] as Map<String, dynamic>?;
      if (last != null && last['status'] != 'pending') {
        final ok = last['status'] == 'approved';
        alerts.add(Alert('renew:${last['status']}:${last['plan']}', ok ? 'تمدید تایید شد' : 'تمدید رد شد',
            ok ? 'پلن «${last['plan']}» فعال شد' : '${last['note'] ?? ''}'.isEmpty ? 'رسیدت تایید نشد' : '${last['note']}'));
      }
    } catch (_) {
      keep.addAll(before.where((k) => k.startsWith('renew:'))); // unknown now, do not repeat later
    }
  }
  const details = NotificationDetails(
      android: AndroidNotificationDetails('account', 'وضعیت اشتراک', importance: Importance.high, priority: Priority.high));
  for (var i = 0; i < alerts.length; i++) {
    if (!before.contains(alerts[i].key)) {
      final key = alerts[i].key;
      final id = key.startsWith('msg:') ? 10 : key.startsWith('renew:') ? 11 : key == 'soon' || key == 'expired' ? 12 : 13;
      await _plugin.show(id, alerts[i].title, alerts[i].body, details);
    }
  }
  await state.prefs.setStringList('active', [...alerts.map((a) => a.key), ...keep]);
}

@pragma('vm:entry-point')
void _background() {
  Workmanager().executeTask((_, __) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      DartPluginRegistrant.ensureInitialized();
      final state = AppState();
      await state.load();
      if (state.subUrl.isEmpty) return true;
      await state.refreshBrand();
      await _initPlugin();
      await notifyAccount(state, await fetchSubscription(state.subUrl, state.deviceId));
    } catch (_) {} // the next run tries again
    return true;
  });
}

/// Asks for the permission and schedules the background check (about every 6 hours).
Future<void> startNotifications() async {
  if (!Platform.isAndroid) return;
  try {
    await _initPlugin();
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await Workmanager().initialize(_background);
    await Workmanager().registerPeriodicTask(_job, _job,
        frequency: const Duration(hours: 6),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
  } catch (_) {} // the app works without notifications
}

Future<void> stopNotifications(AppState state) async {
  await state.prefs.remove('active');
  if (!Platform.isAndroid) return;
  try {
    await Workmanager().cancelByUniqueName(_job);
    await _plugin.cancelAll();
  } catch (_) {}
}
