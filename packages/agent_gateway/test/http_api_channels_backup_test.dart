import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Form kredensial channel + backup/export settings (GUI-P2):
/// POST `/v1/channels/<channel>/env` dan POST `/v1/backup/export` — 501
/// bila callback null, 400 body invalid, 404 channel tidak dikenal.
void main() {
  late HttpApiServer server;
  late String? lastChannel;
  late Map<String, String>? lastValues;
  late bool exportCalled;
  late bool withHandlers;

  HttpApiServer build() => HttpApiServer(
        onMessage: (_) async => 'ok',
        authToken: 'manager-token-0123456789abcdef',
        port: 0,
        channelsProvider: withHandlers
            ? () async => {
                  'channels': [
                    {
                      'channel': 'telegram',
                      'active': false,
                      'env': ['TG_TOKEN'],
                      'env_set': {'TG_TOKEN': true},
                    },
                  ],
                }
            : null,
        channelEnvSetter: withHandlers
            ? (channel, values) async {
                if (channel == 'unknown') {
                  throw StateError('channel tidak dikenal: $channel');
                }
                if (channel == 'bad') {
                  throw ArgumentError('env var "X" tidak berlaku');
                }
                lastChannel = channel;
                lastValues = values;
                return {
                  'ok': true,
                  'channel': channel,
                  'env_vars': values.keys.toList(),
                  'restart_required': true,
                };
              }
            : null,
        backupExportHandler: withHandlers
            ? () async {
                exportCalled = true;
                return {
                  'ok': true,
                  'path': '/tmp/backups/config-1.json',
                  'size_bytes': 12,
                  'revision_count': 3,
                  'backups': ['config-1.json'],
                };
              }
            : null,
      );

  setUp(() async {
    lastChannel = null;
    lastValues = null;
    exportCalled = false;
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

  test('set env channel: ok + nilai diteruskan ke callback', () async {
    final res = await send('POST', '/v1/channels/telegram/env',
        body: {'TG_TOKEN': 'abc', 'TG_ALLOW': '123'});
    expect(res['status'], 200);
    expect(res['body']['ok'], true);
    expect(res['body']['restart_required'], true);
    expect(lastChannel, 'telegram');
    expect(lastValues, {'TG_TOKEN': 'abc', 'TG_ALLOW': '123'});
  });

  test('set env channel: body kosong -> 400', () async {
    final res = await send('POST', '/v1/channels/telegram/env', body: {});
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('set env channel: nilai bukan string non-kosong -> 400', () async {
    final res = await send('POST', '/v1/channels/telegram/env',
        body: {'TG_TOKEN': ''});
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('set env channel: channel tidak dikenal -> 404', () async {
    final res = await send('POST', '/v1/channels/unknown/env',
        body: {'X': 'y'});
    expect(res['status'], 404);
    expect(res['body']['code'], 'not_found');
  });

  test('set env channel: env var tak berlaku -> 400', () async {
    final res = await send('POST', '/v1/channels/bad/env', body: {'X': 'y'});
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('backup export: ok', () async {
    final res = await send('POST', '/v1/backup/export');
    expect(res['status'], 200);
    expect(res['body']['ok'], true);
    expect(exportCalled, true);
    expect(res['body']['backups'], ['config-1.json']);
  });

  test('callback null -> 501 not_implemented', () async {
    await server.stop();
    withHandlers = false;
    server = build();
    await server.start();

    final env = await send('POST', '/v1/channels/telegram/env',
        body: {'TG_TOKEN': 'abc'});
    expect(env['status'], 501);
    expect(env['body']['code'], 'not_implemented');

    final backup = await send('POST', '/v1/backup/export');
    expect(backup['status'], 501);
    expect(backup['body']['code'], 'not_implemented');
  });
}
