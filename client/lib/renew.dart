import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'data.dart';
import 'icons.dart';
import 'widgets.dart';

/// The renewal address of this account, or null when the link is not from this app's panel.
Uri? renewUri(AppState state) {
  final sub = Uri.tryParse(state.subUrl), panel = Uri.tryParse(panelUrl);
  if (sub == null || panel == null || panelUrl.isEmpty || sub.host != panel.host) return null;
  final parts = sub.pathSegments.where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? null : Uri.parse('$panelUrl/api/client/renew/${parts.last}');
}

class Renew extends StatefulWidget {
  const Renew(this.state, {super.key});
  final AppState state;
  @override
  State<Renew> createState() => _RenewState();
}

class _RenewState extends State<Renew> {
  Map<String, dynamic>? info;
  String? plan, error;
  List<int>? receipt;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(renewUri(widget.state)!).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw 'x';
      info = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      error = 'ارتباط با پنل برقرار نشد';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _pick() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final file = picked?.files.firstOrNull;
    if (file == null) return;
    final data = file.bytes ?? await File(file.path!).readAsBytes();
    if (!mounted) return;
    setState(() {
      final valid = data.length > 8 && ((data[0] == 0xFF && data[1] == 0xD8) || (data[0] == 0x89 && data[1] == 0x50));
      receipt = valid && data.length <= 2000000 ? data : null;
      error = receipt == null ? 'عکس رسید باید JPG یا PNG و زیر ۲ مگابایت باشه (اسکرین‌شات بگیر)' : null;
    });
  }

  Future<void> _send() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await http
          .post(renewUri(widget.state)!,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'plan_id': plan, 'receipt_base64': base64Encode(receipt!)}))
          .timeout(const Duration(seconds: 40));
      if (r.statusCode == 409) throw 'یه درخواست در انتظار داری یا تمدید فعال نیست';
      if (r.statusCode == 429) throw 'امروز زیاد درخواست دادی؛ فردا امتحان کن';
      if (r.statusCode != 201) throw 'ارسال ناموفق بود';
      receipt = null;
      // Forget the previous answer, so the answer to this request is notified too.
      final seen = widget.state.prefs.getStringList('active') ?? [];
      await widget.state.prefs.setStringList('active', seen.where((k) => !k.startsWith('renew:')).toList());
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is String ? e : 'ارسال ناموفق بود';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = info;
    final last = data?['last'] as Map<String, dynamic>?;
    final pending = last?['status'] == 'pending';
    final card = data?['card'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('تمدید')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (busy) const LinearProgressIndicator(),
        if (last != null)
          Glass(
              child: Row(children: [
            Ico(pending ? 'wait' : last['status'] == 'approved' ? 'check' : 'cross',
                color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
                child: Text(pending
                    ? 'درخواست «${last['plan']}» در انتظار تایید ادمینه'
                    : last['status'] == 'approved'
                        ? 'درخواست «${last['plan']}» تایید شد'
                        : 'درخواست «${last['plan']}» رد شد ${last['note'] ?? ''}')),
          ])),
        if (data != null && data['available'] != true) const Text('تمدید از داخل برنامه برای این اکانت فعال نیست'),
        if (data?['available'] == true && !pending) ...[
          const SizedBox(height: 12),
          for (final p in (data!['plans'] as List).cast<Map<String, dynamic>>())
            RadioListTile<String>(
              value: p['id'] as String,
              groupValue: plan,
              onChanged: (v) => setState(() => plan = v),
              title: Text('${p['name']} — ${p['price']}'),
              subtitle: Text('${p['gb'] == 0 ? 'حجم نامحدود' : '${p['gb']} گیگ'}'
                  '${p['days'] == 0 ? '' : ' · ${p['days']} روز'}'),
            ),
          const SizedBox(height: 12),
          Glass(
            child: Column(children: [
              const Text('مبلغ رو به این کارت بزن'),
              const SizedBox(height: 8),
              SelectableText(card.replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ').trim(),
                  textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 22, letterSpacing: 2)),
              Text('${data['holder'] ?? ''}'),
              if ('${data['note'] ?? ''}'.isNotEmpty) Text('${data['note']}'),
              TextButton.icon(
                  onPressed: () => Clipboard.setData(ClipboardData(text: card)),
                  icon: const Ico('copy', size: 18),
                  label: const Text('کپی شماره کارت')),
            ]),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: busy ? null : _pick,
              icon: Ico(receipt == null ? 'receipt' : 'check', size: 20),
              label: Text(receipt == null ? 'انتخاب عکس رسید' : 'رسید انتخاب شد')),
          const SizedBox(height: 8),
          FilledButton(
              onPressed: busy || plan == null || receipt == null ? null : _send, child: const Text('ارسال رسید')),
        ],
        if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
    );
  }
}
