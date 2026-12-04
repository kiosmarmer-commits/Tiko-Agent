import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Restore/import backup config (GUI-P4 lanjutan): GET `/v1/backup/list`
/// dan POST `/v1/backup/restore` — 501 bila callback null, 400 name
/// kosong, 404 backup tidak ditemukan, 400 backup tidak valid.
void main() {
  late HttpApiServer server;
  late bool withHandlers;
  late String? lastRestoreName;
  late List<String>? lastRestoreSections;

  HttpApiServer build() => HttpApiServer(
        onMessage: (_) async => 'ok',
        authToken: 'manager-token-0123456789abcdef',
        port: 0,
        backupListProvider: withHandlers
            ? () async => {
                  'backups': ['config-2026.json', 'config-2025.json'],
                  'details': [
                    {
                      'name': 'config-2026.json',
                      'kind': 'config',
                      'sections': ['profile', 'providers'],
                    },
                  ],
                }
            : null,
        backupRestoreHandler: withHandlers
            ? (name, sections) async {
                lastRestoreSections = sections;
                if (name == 'missing.json') {
                  throw StateError('backup tidak ditemukan: $name');
                }
                if (name == 'invalid.json') {
                  throw ArgumentError('backup tidak memuat config_yaml');
                }
                lastRestoreName = name;
                return {
                  'ok': true,
                  'restored_from': name,
                  'revision': 42,
                };
              }
            : null,
        backupDataExportHandler: withHandlers
            ? () async => {
                  'ok': true,
                  'path': '/tmp/backups/data-1.json',
                  'file_count': 2,
                }
            : null,
        backupDataRestoreHandler: withHandlers
            ? (name) async => {
                  'ok': true,
                  'restored_from': name,
                  'restored': ['sessions.json'],
                  'skipped': <String>[],
                }
            : null,
        backupContentProvider: withHandlers
            ? (name) async => name == 'config-2026.json'
                ? {
                    'name': name,
                    'content_base64':
                        base64Encode(utf8.encode('yaml-contents')),
                    'size_bytes': 13,
                  }
                : null
            : null,
      );

  setUp(() async {
    lastRestoreName = null;
    lastRestoreSections = null;
    withHandlers = true;
    server = build();
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl(method, uri);
      request.headers.set('content-type', 'application/json');
      request.headers.set(
        'authorization',
        'Bearer manager-token-0123456789abcdef',
      );
      if (body != null) request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return {
        'status': response.statusCode,
        'body': text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>,
      };
    } finally {
      client.close(force: true);
    }
  }

  test('backup restore: ok — nama diteruskan ke callback', () async {
    final res = await send('POST', '/v1/backup/restore',
        body: {'name': 'config-2026.json'});
    expect(res['status'], 200);
    expect(res['body']['ok'], true);
    expect(res['body']['restored_from'], 'config-2026.json');
    expect(res['body']['revision'], 42);
    expect(lastRestoreName, 'config-2026.json');
    expect(lastRestoreSections, isNull);
  });

  test('backup restore selektif: sections diteruskan ke callback', () async {
    final res = await send('POST', '/v1/backup/restore',
        body: {'name': 'config-2026.json', 'sections': ['providers']});
    expect(res['status'], 200);
    expect(lastRestoreSections, ['providers']);
  });

  test('backup list: ok — detail + sections disertakan', () async {
    final res = await send('GET', '/v1/backup/list');
    expect(res['status'], 200);
    expect(res['body']['backups'], ['config-2026.json', 'config-2025.json']);
    expect((res['body']['details'] as List).first['sections'],
        ['profile', 'providers']);
  });

  test('backup data: export ok', () async {
    final res = await send('POST', '/v1/backup/export-data');
    expect(res['status'], 200);
    expect(res['body']['ok'], true);
    expect(res['body']['file_count'], 2);
  });

  test('backup data: restore ok — nama diteruskan', () async {
    final res = await send('POST', '/v1/backup/restore-data',
        body: {'name': 'data-2026.json'});
    expect(res['status'], 200);
    expect(res['body']['ok'], true);
    expect(res['body']['restored'], ['sessions.json']);
  });

  test('backup data: name kosong -> 400; tidak dikonfigurasi -> 501',
      () async {
    final empty = await send('POST', '/v1/backup/restore-data', body: {});
    expect(empty['status'], 400);

    await server.stop();
    withHandlers = false;
    server = build();
    await server.start();
    final missing = await send('POST', '/v1/backup/export-data');
    expect(missing['status'], 501);
    final restore = await send('POST', '/v1/backup/restore-data',
        body: {'name': 'data-x.json'});
    expect(restore['status'], 501);
  });

  test('backup restore: name kosong/hilang -> 400', () async {
    final empty = await send('POST', '/v1/backup/restore', body: {});
    expect(empty['status'], 400);
    expect(empty['body']['code'], 'invalid_request');

    final blank = await send('POST', '/v1/backup/restore', body: {'name': ' '});
    expect(blank['status'], 400);
    expect(blank['body']['code'], 'invalid_request');
  });

  test('backup restore: backup tidak ditemukan -> 404', () async {
    final res = await send('POST', '/v1/backup/restore',
        body: {'name': 'missing.json'});
    expect(res['status'], 404);
    expect(res['body']['code'], 'not_found');
  });

  test('backup restore: isi backup tidak valid -> 400', () async {
    final res = await send('POST', '/v1/backup/restore',
        body: {'name': 'invalid.json'});
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('callback null -> 501 not_implemented', () async {
    await server.stop();
    withHandlers = false;
    server = build();
    await server.start();

    final list = await send('GET', '/v1/backup/list');
    expect(list['status'], 501);
    expect(list['body']['code'], 'not_implemented');

    final restore = await send('POST', '/v1/backup/restore',
        body: {'name': 'x.json'});
    expect(restore['status'], 501);
    expect(restore['body']['code'], 'not_implemented');

    final download = await send('GET', '/v1/backup/download/config-x.json');
    expect(download['status'], 501);
    expect(download['body']['code'], 'not_implemented');
  });

  test('backup download: ok — base64 + size dikembalikan', () async {
    final res = await send('GET', '/v1/backup/download/config-2026.json');
    expect(res['status'], 200);
    expect(res['body']['name'], 'config-2026.json');
    expect(utf8.decode(base64Decode('${res['body']['content_base64']}')),
        'yaml-contents');
    expect(res['body']['size_bytes'], 13);
  });

  test('backup download: tidak ditemukan -> 404', () async {
    final res = await send('GET', '/v1/backup/download/data-hilang.json');
    expect(res['status'], 404);
    expect(res['body']['code'], 'not_found');
  });

  test('backup download: path traversal -> 400', () async {
    final res =
        await send('GET', '/v1/backup/download/..%2Fagent.yaml');
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });
}
