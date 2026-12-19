// docs/82/127 — knob config HTTPS/CA lokal: parse `api.tls`, `api.tls_port`,
// `api.tls_ca_dir`, `api.client_certs`, `api.mtls` + default fail-closed
// (semua off).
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
    temp = await Directory.systemTemp.createTemp('tiko_config_tls_');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('default: tls off, port 8443, ca dir kosong, client certs off (fail-closed)', () async {
    final cfg = TikoConfig.load(await writeConfig(temp, '')).$1;
    expect(cfg.apiTls, isFalse);
    expect(cfg.apiTlsPort, 8443);
    expect(cfg.apiTlsCaDir, '');
    expect(cfg.apiClientCerts, isFalse);
    expect(cfg.apiMtls, isFalse);
  });

  test('parse section api.tls lengkap', () async {
    final cfg = TikoConfig.load(await writeConfig(temp, '''
api:
  tls: true
  tls_port: 9443
  tls_ca_dir: /tmp/tiko-ca-custom
  client_certs: true
  mtls: true
''')).$1;
    expect(cfg.apiTls, isTrue);
    expect(cfg.apiTlsPort, 9443);
    expect(cfg.apiTlsCaDir, '/tmp/tiko-ca-custom');
    expect(cfg.apiClientCerts, isTrue);
    expect(cfg.apiMtls, isTrue);
  });

  test('tls_port di luar rentang → fallback 8443; ca_dir kosong → ""',
      () async {
    final cfg = TikoConfig.load(await writeConfig(temp, '''
api:
  tls: true
  tls_port: 70000
  tls_ca_dir: "  "
''')).$1;
    expect(cfg.apiTlsPort, 8443);
    expect(cfg.apiTlsCaDir, '');
  });
}
