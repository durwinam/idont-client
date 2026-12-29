import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const panelUrl = String.fromEnvironment('PANEL_URL');
const brandId = String.fromEnvironment('BRAND_ID', defaultValue: '0');
const appName = String.fromEnvironment('APP_NAME', defaultValue: 'IDONT');

String latinDigits(String s) => s.replaceAllMapped(
    RegExp('[۰-۹٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) & 0xF}');

Color hex(String? value, Color fallback) {
  final n = int.tryParse((value ?? '').replaceFirst('#', ''), radix: 16);
  return n == null ? fallback : Color(0xFF000000 | n);
}

class Palette {
  const Palette(this.name, this.a, this.b, this.bg, this.card, this.dots, this.radius);
  final String name;
  final Color a, b, bg, card, dots;
  final double radius;
}

const palettes = [
  Palette('برند', Color(0xFFB7F34A), Color(0xFF38E8C6), Color(0xFF070B14), Color(0xFF111827), Color(0xFF33476A), 24),
  Palette('غروب', Color(0xFFFF5F8F), Color(0xFFFFB347), Color(0xFF1A0B14), Color(0xFF2E1624), Color(0xFF6B3550), 30),
  Palette('اقیانوس', Color(0xFF2F80FF), Color(0xFF00D4FF), Color(0xFF031226), Color(0xFF0A2342), Color(0xFF1F5285), 20),
  Palette('جنگل', Color(0xFF00C97B), Color(0xFFB6F36A), Color(0xFF04140E), Color(0xFF0C271C), Color(0xFF1F5C43), 28),
  Palette('یاقوت', Color(0xFFE5386D), Color(0xFF8A2BE2), Color(0xFF10061C), Color(0xFF22103A), Color(0xFF4C2A78), 12),
];

/// The theme in use; set whenever the app theme is rebuilt.
Palette look = palettes.first;

/// Saved settings plus the brand received from the panel.
class AppState extends ChangeNotifier {
  late SharedPreferences prefs;
  String brandName = appName, logoUrl = '', supportUrl = '', message = '';
  Color brandA = palettes.first.a, brandB = palettes.first.b;

  /// Random id of this install, stable until the app is removed.
  String get deviceId {
    var id = prefs.getString('device');
    if (id == null) {
      final random = Random.secure();
      id = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      prefs.setString('device', id);
    }
    return id;
  }

  String get subUrl => prefs.getString('sub') ?? '';
  int get palette => prefs.getInt('palette') ?? 0;
  Color get a => palette == 0 ? brandA : palettes[palette].a;
  Color get b => palette == 0 ? brandB : palettes[palette].b;

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    _applyBrand(prefs.getString('brand'));
  }

  void _applyBrand(String? raw) {
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      brandName = (j['name'] as String?)?.isNotEmpty == true ? j['name'] as String : appName;
      logoUrl = j['logo_url'] as String? ?? '';
      supportUrl = j['support_url'] as String? ?? '';
      message = j['message'] as String? ?? '';
      brandA = hex(j['primary'] as String?, brandA);
      brandB = hex(j['accent'] as String?, brandB);
    } catch (_) {}
  }

  Future<void> refreshBrand() async {
    if (panelUrl.isEmpty) return;
    try {
      final r = await http.get(Uri.parse('$panelUrl/api/client/brand?id=$brandId')).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final body = utf8.decode(r.bodyBytes);
        await prefs.setString('brand', body);
        _applyBrand(body);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> set(String key, Object value) async {
    if (value is int) await prefs.setInt(key, value);
    if (value is String) await prefs.setString(key, value);
    notifyListeners();
  }

  /// Returns the subscription link for a 6-digit code.
  Future<String> redeem(String code) async {
    if (panelUrl.isEmpty) throw 'ورود با کد در این نسخه فعال نیست';
    final r = await http
        .post(Uri.parse('$panelUrl/api/client/redeem'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode({'code': code, 'device': deviceId}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 429) throw 'تلاش زیاد بود؛ ۱۰ دقیقه بعد امتحان کن';
    if (r.statusCode == 409) throw 'این کد روی دستگاه دیگری فعال است؛ از ادمین کد جدید بگیر';
    if (r.statusCode != 200) throw 'کد اشتباه است';
    final url = (jsonDecode(r.body) as Map<String, dynamic>)['subscription_url'] as String;
    return Uri.parse(panelUrl).resolve(url).toString();
  }
}

class Server {
  Server(this.name, this.config, this.host, this.port);
  final String name, config, host;
  final int port;
  int? ping; // null: not tested, -1: failed
}

class Subscription {
  Subscription(this.servers, this.used, this.total, this.expire);
  final List<Server> servers;
  final int used, total, expire;
}

Future<Subscription> fetchSubscription(String url, String deviceId) async {
  // Panels with a device limit require X-HWID.
  final headers = {'User-Agent': 'v2rayNG/1.10.0', 'X-HWID': deviceId, 'X-Device-OS': Platform.isWindows ? 'Windows' : 'Android'};
  Future<http.Response> get(Uri uri) => http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
  final uri = Uri.parse(url);
  // Ask the panel for share links explicitly; other providers answer on the plain link.
  var r = await get(uri.replace(path: '${uri.path.replaceAll(RegExp(r'/+$'), '')}/links_base64'));
  if (r.statusCode != 200) r = await get(uri);
  if (r.statusCode == 403) throw 'دسترسی رد شد؛ شاید تعداد دستگاه‌ها پر شده';
  if (r.statusCode == 409) throw 'برای این اکانت هنوز سروری فعال نیست';
  if (r.statusCode != 200) throw 'دریافت سرورها ناموفق بود (${r.statusCode})';
  var body = utf8.decode(r.bodyBytes).trim();
  if (!body.contains('://')) {
    body = utf8.decode(base64.decode(base64.normalize(body.replaceAll(RegExp(r'\s'), ''))));
  }
  final servers = <Server>[];
  for (final line in const LineSplitter().convert(body)) {
    try {
      final parsed = V2ray.parseFromURL(line.trim());
      servers.add(Server(parsed.remark.isEmpty ? 'سرور ${servers.length + 1}' : parsed.remark,
          parsed.getFullConfiguration(), parsed.address, parsed.port));
    } catch (_) {} // unsupported or informational line
  }
  final info = <String, int>{};
  for (final part in (r.headers['subscription-userinfo'] ?? '').split(';')) {
    final kv = part.split('=');
    if (kv.length == 2) info[kv[0].trim()] = int.tryParse(kv[1].trim()) ?? 0;
  }
  return Subscription(servers, (info['upload'] ?? 0) + (info['download'] ?? 0), info['total'] ?? 0, info['expire'] ?? 0);
}

String bytes(int value) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = value.toDouble(), i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
}
