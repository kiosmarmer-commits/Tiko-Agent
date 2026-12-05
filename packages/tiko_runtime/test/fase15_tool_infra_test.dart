import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Fase 15 (docs/31) — infrastruktur tool & kredensial:
/// - R1/R2: snapshot kredensial (total/provider/max_age_days) + TTL enforce.
/// - R3/R4/R7: tool db_query, xlsx_read/xlsx_write, calendar_ics_write,
///   calendar_gcal, oauth_connect, oauth_status terdaftar di registry.
void main() {
  late Directory temp;
  late TikoRuntime runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_fase15_');
    final config = File(p.join(temp.path, 'config', 'agent.yaml'));
    await config.parent.create(recursive: true);
    await config.writeAsString('''
profile: default
workspace: ${temp.path}
data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  credential_max_age_days: 90
''');
    runtime = await TikoRuntime.create(configPath: config.path, safe: false);
    addTearDown(() => temp.delete(recursive: true));
  });

  tearDown(() async {
    await runtime.close();
  });

  test('R3/R4/R7: tool baru terdaftar di registry', () {
    const expected = [
      'db_query',
      'xlsx_read',
      'xlsx_write',
      'calendar_ics_write',
      'calendar_gcal',
      'oauth_connect',
      'oauth_status',
    ];
    for (final name in expected) {
      expect(runtime.registry.get(name), isNotNull, reason: 'tool $name');
    }
  });

  test('R1/R2: snapshot kredensial memuat total, provider, dan max_age_days',
      () {
    final credentials =
        runtime.securitySnapshot()['credentials'] as Map<dynamic, dynamic>;
    expect(credentials['max_age_days'], 90);
    expect(credentials['total'], 0);
    expect(credentials['providers'], 0);
  });

  test('R2: TTL diterapkan saat startup — kredensial kadaluarsa di-revoke',
      () async {
    final credsFile = File(p.join(temp.path, 'data', 'credentials.json'));
    credsFile.parent.createSync(recursive: true);
    final now = DateTime.now().toUtc();
    await credsFile.writeAsString('''
{
  "legacy": [
    {
      "id": "abc123",
      "provider": "legacy",
      "key": "sk-old",
      "name": "key_1",
      "metadata": {},
      "createdAt": "${now.subtract(const Duration(days: 400)).toIso8601String()}",
      "lastUsed": null,
      "usageCount": 0,
      "failures": 0
    }
  ]
}
''');
    final config2 = File(p.join(temp.path, 'config', 'agent2.yaml'));
    await config2.writeAsString('''
profile: default
workspace: ${temp.path}
data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  credential_max_age_days: 90
''');
    final rt2 = await TikoRuntime.create(configPath: config2.path, safe: false);
    addTearDown(rt2.close);
    final credentials =
        rt2.securitySnapshot()['credentials'] as Map<dynamic, dynamic>;
    expect(credentials['total'], 0);
  });
}
