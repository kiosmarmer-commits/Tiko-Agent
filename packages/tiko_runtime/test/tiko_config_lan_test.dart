// docs/81 — knob config LAN/mDNS: parse `api.host`, `api.allowed_hosts`,
// `api.mdns`, `api.mdns_hostname`, `api.ui_cookie_lan` + default fail-closed.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Future<String> writeConfig(Directory temp, String extra) async {
  final dir = await Directory(p.join(temp.path, 'config')).create();
  final file = File(p.join(dir.path, 'agent.yaml'));
  await file.writeAsString('''
profile: default
workspace: ${temp.path}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
$extra
''');
  return file.path;
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_config_lan_');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('default: loopback, tanpa allowed hosts, mdns off (fail-closed)',
      () async {
    final cfg = TikoConfig.load(
      await writeConfig(temp, ''),
    ).$1;
    expect(cfg.apiHost, '127.0.0.1');
    expect(cfg.apiAllowedHosts, isEmpty);
    expect(cfg.apiMdns, isFalse);
    expect(cfg.apiMdnsHostname, 'tiko.local');
    expect(cfg.apiUiCookieLan, isFalse);
  });

  test('parse section api lengkap + normalisasi', () async {
    final cfg = TikoConfig.load(await writeConfig(temp, '''
api:
  host: "0.0.0.0"
  allowed_hosts: [" TIKO.local ", "Dashboard.Home.Arpa"]
  mdns: true
  mdns_hostname: "Agent.LAN."
  ui_cookie_lan: true
''')).$1;
    expect(cfg.apiHost, '0.0.0.0');
    expect(cfg.apiAllowedHosts, ['tiko.local', 'dashboard.home.arpa']);
    expect(cfg.apiMdns, isTrue);
    expect(cfg.apiMdnsHostname, 'agent.lan');
    expect(cfg.apiUiCookieLan, isTrue);
  });

  test('mdns_hostname kosong → fallback tiko.local; host kosong → loopback',
      () async {
    final cfg = TikoConfig.load(await writeConfig(temp, '''
api:
  host: ""
  mdns_hostname: ""
''')).$1;
    expect(cfg.apiHost, '127.0.0.1');
    expect(cfg.apiMdnsHostname, 'tiko.local');
  });
}
