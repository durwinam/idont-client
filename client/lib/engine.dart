import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:http/http.dart' as http;

import 'data.dart';

/// Android uses the VPN plugin; Windows runs xray.exe and sets the system proxy.
abstract class Engine {
  factory Engine(void Function(V2RayStatus) onStatus) =>
      Platform.isWindows ? _WindowsEngine(onStatus) : _AndroidEngine(onStatus);
  /// Windows only: route the whole system through a virtual adapter.
  set tun(bool value);
  Future<void> initialize();
  Future<bool> start(Server server);
  Future<void> stop();
  Future<int> delay(Server server);
}

class _AndroidEngine implements Engine {
  _AndroidEngine(void Function(V2RayStatus) onStatus) : v2ray = V2ray(onStatusChanged: onStatus);
  final V2ray v2ray;
  @override
  bool tun = false; // Android is always a full VPN

  @override
  Future<void> initialize() => v2ray.initialize();

  @override
  Future<bool> start(Server server) async {
    if (!await v2ray.requestPermission()) return false;
    await v2ray.startV2Ray(remark: server.name, config: server.config, notificationDisconnectButtonName: 'قطع');
    return true;
  }

  @override
  Future<void> stop() => v2ray.stopV2Ray();

  @override
  Future<int> delay(Server server) => v2ray.getServerDelay(config: server.config);
}

const _socksPort = 10807, _httpPort = 10808;
const _proxyKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';

/// Tells running programs that the proxy settings changed.
const _refreshScript = r"""
$s='[DllImport("wininet.dll")] public static extern bool InternetSetOption(IntPtr h,int o,IntPtr b,int l);'
$t=Add-Type -MemberDefinition $s -Name W -Namespace N -PassThru
[void]$t::InternetSetOption([IntPtr]::Zero,39,[IntPtr]::Zero,0)
[void]$t::InternetSetOption([IntPtr]::Zero,37,[IntPtr]::Zero,0)
""";

Future<void> _setProxy(bool on) async {
  if (on) {
    await Process.run('reg', ['add', _proxyKey, '/v', 'ProxyServer', '/t', 'REG_SZ', '/d', '127.0.0.1:$_httpPort', '/f']);
    await Process.run('reg', ['add', _proxyKey, '/v', 'ProxyOverride', '/t', 'REG_SZ', '/d', 'localhost;127.*;10.*;192.168.*;<local>', '/f']);
  }
  await Process.run('reg', ['add', _proxyKey, '/v', 'ProxyEnable', '/t', 'REG_DWORD', '/d', on ? '1' : '0', '/f']);
  await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', _refreshScript]);
}

/// Clears a proxy left behind if the app was closed while connected.
Future<void> clearStaleProxy() async {
  if (!Platform.isWindows) return;
  final r = await Process.run('reg', ['query', _proxyKey, '/v', 'ProxyServer']);
  if ('${r.stdout}'.contains('127.0.0.1:$_httpPort')) await _setProxy(false);
}

const _metricsPort = 10809;

/// True when the app runs as administrator (needed for the TUN adapter).
Future<bool> isAdmin() async => (await Process.run('fltmc', [])).exitCode == 0;

/// Restarts the app with the Windows administrator prompt. False when the user refuses.
Future<bool> relaunchAsAdmin() async {
  final exe = Platform.resolvedExecutable.replaceAll("'", "''");
  final r = await Process.run('powershell',
      ['-NoProfile', '-NonInteractive', '-Command', "Start-Process -FilePath '$exe' -Verb RunAs -ErrorAction Stop"]);
  if (r.exitCode != 0) return false;
  exit(0);
}

class _WindowsEngine implements Engine {
  _WindowsEngine(this.onStatus);
  final void Function(V2RayStatus) onStatus;
  @override
  bool tun = false;
  Process? core, tunnel;
  Timer? timer;

  String _path(String name) => '${File(Platform.resolvedExecutable).parent.path}\\$name';

  @override
  Future<void> initialize() async {
    if (!File(_path('idont-core.exe')).existsSync()) throw 'هسته کنار برنامه پیدا نشد';
    // Left over from a crash.
    for (final name in ['idont-tun.exe', 'idont-core.exe']) {
      await Process.run('taskkill', ['/F', '/IM', name]);
    }
    await clearStaleProxy();
  }

  @override
  Future<bool> start(Server server) async {
    try {
      final ok = await _start(server);
      if (!ok) await stop();
      return ok;
    } catch (_) {
      await stop(); // never stay on "connecting"
      rethrow;
    }
  }

  /// Starts one program; null when it exits right away.
  Future<Process?> _run(String name, Map<String, dynamic> config, int waitMs) async {
    final file = File('${Directory.systemTemp.path}\\$name.json');
    await file.writeAsString(jsonEncode(config));
    final p = await Process.start(_path('$name.exe'), ['run', '-c', file.path]);
    p.stdout.drain<void>();
    p.stderr.drain<void>();
    var exited = false;
    p.exitCode.then((_) {
      exited = true;
      // Crashed: never leave the system proxy or routes pointing nowhere.
      if (p == core || p == tunnel) stop();
    });
    await Future<void>.delayed(Duration(milliseconds: waitMs));
    await file.delete().catchError((_) => file);
    return exited ? null : p;
  }

  Future<bool> _start(Server server) async {
    await stop();
    if (tun && !await isAdmin()) return false;
    onStatus(V2RayStatus(state: 'CONNECTING'));
    final config = jsonDecode(server.config) as Map<String, dynamic>;
    config['inbounds'] = [
      {'tag': 'socks', 'listen': '127.0.0.1', 'port': _socksPort, 'protocol': 'socks', 'settings': {'udp': true}},
      {'tag': 'http', 'listen': '127.0.0.1', 'port': _httpPort, 'protocol': 'http'},
    ];
    final proxy = (config['outbounds'] as List).first as Map<String, dynamic>;
    final tag = (proxy['tag'] ??= 'proxy') as String;
    config['stats'] = <String, dynamic>{};
    config['metrics'] = {'tag': 'metrics', 'listen': '127.0.0.1:$_metricsPort'};
    config['policy'] = {
      ...?config['policy'] as Map<String, dynamic>?,
      'system': {'statsOutboundUplink': true, 'statsOutboundDownlink': true},
    };
    if (tun && InternetAddress.tryParse(server.host) == null) {
      // Resolve the server before the tunnel owns DNS, or it would have to resolve through itself.
      final found = await InternetAddress.lookup(server.host, type: InternetAddressType.IPv4);
      config['dns'] = {
        ...?config['dns'] as Map<String, dynamic>?,
        'hosts': {server.host: found.first.address},
      };
      final stream = (proxy['streamSettings'] ??= <String, dynamic>{}) as Map<String, dynamic>;
      stream['sockopt'] = {...?stream['sockopt'] as Map<String, dynamic>?, 'domainStrategy': 'UseIP'};
    }
    core = await _run('idont-core', config, 900);
    if (core == null) return false;
    if (tun) {
      tunnel = await _run('idont-tun', _tunConfig, 3000);
      if (tunnel == null || core == null) return false; // the core may have died meanwhile
    } else {
      await _setProxy(true);
    }
    _watch(tag);
    return true;
  }

  /// Sends the time and the speed (from the counters of the core) every second.
  void _watch(String tag) {
    final since = DateTime.now();
    var up = 0, down = 0, asking = false;
    var last = since;
    timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (asking) return;
      asking = true;
      var upSpeed = 0, downSpeed = 0;
      try {
        final r = await http
            .get(Uri.parse('http://127.0.0.1:$_metricsPort/debug/vars'))
            .timeout(const Duration(seconds: 2));
        final c = (jsonDecode(r.body) as Map)['stats']['outbound'][tag] as Map;
        final u = (c['uplink'] as num).toInt(), d = (c['downlink'] as num).toInt();
        final now = DateTime.now();
        final ms = now.difference(last).inMilliseconds.clamp(1, 60000);
        upSpeed = (u - up) * 1000 ~/ ms;
        downSpeed = (d - down) * 1000 ~/ ms;
        up = u;
        down = d;
        last = now;
      } catch (_) {} // the chart just shows zero
      asking = false;
      if (!t.isActive) return; // disconnected while asking
      final x = DateTime.now().difference(since);
      String two(int v) => v.toString().padLeft(2, '0');
      onStatus(V2RayStatus(
          state: 'CONNECTED',
          duration: '${two(x.inHours)}:${two(x.inMinutes % 60)}:${two(x.inSeconds % 60)}',
          uploadSpeed: upSpeed,
          downloadSpeed: downSpeed));
    });
  }

  @override
  Future<void> stop() async {
    timer?.cancel();
    final a = tunnel, b = core;
    tunnel = core = null;
    a?.kill();
    if (b != null) {
      b.kill();
      if (a == null) await _setProxy(false);
    }
    onStatus(V2RayStatus());
  }

  /// TCP connect time to the server.
  @override
  Future<int> delay(Server server) async {
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(server.host, server.port, timeout: const Duration(seconds: 4));
      socket.destroy();
      return watch.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }
}

/// sing-box owns the virtual adapter and hands all traffic to the core.
const _tunConfig = <String, dynamic>{
  'log': {'level': 'warn'},
  'dns': {
    'servers': [
      {'type': 'https', 'tag': 'remote', 'server': '1.1.1.1', 'detour': 'proxy'}
    ],
    'strategy': 'ipv4_only',
  },
  'inbounds': [
    {
      'type': 'tun',
      'interface_name': 'IDONT',
      'address': ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'],
      'auto_route': true,
      'strict_route': true,
      'stack': 'mixed',
    }
  ],
  'outbounds': [
    {'type': 'socks', 'tag': 'proxy', 'server': '127.0.0.1', 'server_port': _socksPort},
    {'type': 'direct', 'tag': 'direct'},
  ],
  'route': {
    'rules': [
      {
        'process_name': ['idont-core.exe', 'idont_client.exe'],
        'outbound': 'direct'
      },
      {'action': 'sniff'},
      {'protocol': 'dns', 'action': 'hijack-dns'},
      {'ip_is_private': true, 'outbound': 'direct'},
    ],
    'final': 'proxy',
    'auto_detect_interface': true,
    'default_domain_resolver': 'remote',
  },
};
