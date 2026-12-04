import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

/// Channels setup (GUI-P1-07) di atas fake agentd: status channel gateway +
/// nama env + flag env_set (GUI-P2), form kredensial channel, backup/export.
void main() {
  group('GUI-P1-07: repository channels', () {
    late _ApiServer fake;
    late AgentApiClient client;
    late HttpAgentRepository repo;

    setUp(() async {
      fake = _ApiServer();
      client = AgentApiClient(baseUrl: await fake.start(), token: 't');
      repo = HttpAgentRepository(client);
    });

    tearDown(() async {
      client.close();
      await fake.close();
    });

    test('channels() mengembalikan snapshot typed lengkap', () async {
      final snap = await repo.channels();
      expect(snap.channels.length, 3);
      expect(snap.channels[0].channel, 'telegram');
      expect(snap.channels[0].active, isTrue);
      expect(snap.channels[0].env, ['TG_TOKEN', 'TG_ALLOW']);
      expect(snap.channels[1].active, isFalse);
      expect(snap.channels[2].env, isEmpty);
    });

    test('bearer tetap di header', () async {
      await repo.channels();
      expect(fake.lastAuthHeader, 'Bearer t');
    });

    test('daemon tanpa callback 501 not_implemented', () async {
      fake.nextErrorCode = 501;
      fake.nextErrorCodeName = 'not_implemented';
      try {
        await repo.channels();
        fail('harusnya melempar');
      } on ApiError catch (e) {
        expect(e.code, ApiErrorCode.notImplemented);
      }
    });
  });

  group('GUI-P2: env_set + form kredensial + backup', () {
    late _ApiServer fake;
    late AgentApiClient client;
    late HttpAgentRepository repo;

    setUp(() async {
      fake = _ApiServer();
      client = AgentApiClient(baseUrl: await fake.start(), token: 't');
      repo = HttpAgentRepository(client);
    });

    tearDown(() async {
      client.close();
      await fake.close();
    });

    test('env_set diparse ke ChannelInfo', () async {
      final snap = await repo.channels();
      expect(
          snap.channels.first.envSet, {'TG_TOKEN': true, 'TG_ALLOW': false});
    });

    test('setChannelEnv() POST path + body map string', () async {
      final result =
          await repo.setChannelEnv('telegram', {'TG_TOKEN': 'abc'});
      expect(result['ok'], isTrue);
      expect(fake.lastEnvPath, '/v1/channels/telegram/env');
      expect(fake.lastEnvBody, {'TG_TOKEN': 'abc'});
    });

    test('exportBackup() POST /v1/backup/export', () async {
      final result = await repo.exportBackup();
      expect(result['ok'], isTrue);
      expect(fake.lastBackupPath, '/v1/backup/export');
      expect(result['backups'], ['config-2026.json']);
    });

    test('backups() GET /v1/backup/list — backups + details', () async {
      final result = await repo.backups();
      expect(fake.lastListPath, '/v1/backup/list');
      expect(result['backups'], ['config-2026.json', 'config-2025.json']);
      expect(
          (result['details'] as List).first['sections'], ['profile']);
    });

    test('restoreBackup() POST /v1/backup/restore + body name', () async {
      final result = await repo.restoreBackup('config-2026.json');
      expect(result['ok'], isTrue);
      expect(fake.lastRestorePath, '/v1/backup/restore');
      expect(fake.lastRestoreBody, {'name': 'config-2026.json'});
      expect(result['revision'], 42);
    });

    test('restoreBackup selektif: sections dikirim di body', () async {
      await repo.restoreBackup('config-2026.json', sections: ['providers']);
      expect(fake.lastRestoreBody, {
        'name': 'config-2026.json',
        'sections': ['providers'],
      });
    });

    test('exportDataBackup() POST /v1/backup/export-data', () async {
      final result = await repo.exportDataBackup();
      expect(fake.lastDataExportPath, '/v1/backup/export-data');
      expect(result['ok'], isTrue);
      expect(result['file_count'], 2);
    });

    test('restoreDataBackup() POST /v1/backup/restore-data', () async {
      final result = await repo.restoreDataBackup('data-2026.json');
      expect(fake.lastDataRestorePath, '/v1/backup/restore-data');
      expect(fake.lastDataRestoreBody, {'name': 'data-2026.json'});
      expect(result['restored'], ['sessions.json']);
    });

    test('downloadBackup() GET /v1/backup/download/<name>', () async {
      final result = await repo.downloadBackup('config-2026.json');
      expect(fake.lastDownloadPath,
          '/v1/backup/download/config-2026.json');
      expect(result['name'], 'config-2026.json');
      expect(utf8.decode(base64Decode('${result['content_base64']}')),
          'yaml-contents');
      expect(result['size_bytes'], 13);
    });
  });
}

class _ApiServer {
  HttpServer? _server;
  String lastAuthHeader = '';
  int nextErrorCode = 0;
  String? nextErrorCodeName;
  String lastEnvPath = '';
  Map<String, dynamic> lastEnvBody = {};
  String lastBackupPath = '';
  String lastListPath = '';
  String lastRestorePath = '';
  Map<String, dynamic> lastRestoreBody = {};
  String lastDataExportPath = '';
  String lastDataRestorePath = '';
  Map<String, dynamic> lastDataRestoreBody = {};
  String lastDownloadPath = '';

  Future<String> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(() async {
      await for (final req in server) {
        final method = req.method;
        final path = req.uri.path;
        final body = await utf8.decoder.bind(req).join();
        req.response.headers.contentType = ContentType.json;
        final auth = req.headers.value('authorization') ?? '';
        if (path.startsWith('/v1/channels')) lastAuthHeader = auth;

        if (nextErrorCode != 0) {
          req.response.statusCode = nextErrorCode;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': false,
            'code': nextErrorCodeName ?? 'server',
            'error': 'channels not configured',
            'retryable': false,
          }));
        } else if (path == '/v1/channels' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'channels': [
              {
                'channel': 'telegram',
                'active': true,
                'env': ['TG_TOKEN', 'TG_ALLOW'],
                'env_set': {'TG_TOKEN': true, 'TG_ALLOW': false},
              },
              {
                'channel': 'discord',
                'active': false,
                'env': ['DISCORD_BOT_TOKEN', 'DISCORD_ALLOW'],
              },
              {
                'channel': 'http',
                'active': true,
                'env': <String>[],
              },
            ],
          }));
        } else if (path == '/v1/channels/telegram/env' && method == 'POST') {
          lastEnvPath = path;
          lastEnvBody = Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'channel': 'telegram',
            'env_vars': ['TG_TOKEN'],
            'restart_required': true,
          }));
        } else if (path == '/v1/backup/export' && method == 'POST') {
          lastBackupPath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'path': '/data/backups/config-2026.json',
            'size_bytes': 128,
            'backups': ['config-2026.json'],
          }));
        } else if (path == '/v1/backup/list' && method == 'GET') {
          lastListPath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'backups': ['config-2026.json', 'config-2025.json'],
            'details': [
              {
                'name': 'config-2026.json',
                'kind': 'config',
                'sections': ['profile'],
              },
            ],
          }));
        } else if (path == '/v1/backup/restore' && method == 'POST') {
          lastRestorePath = path;
          lastRestoreBody = Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'restored_from': lastRestoreBody['name'],
            'revision': 42,
          }));
        } else if (path == '/v1/backup/export-data' && method == 'POST') {
          lastDataExportPath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'path': '/data/backups/data-2026.json',
            'file_count': 2,
            'files': ['sessions.json', 'layered_memory.json'],
          }));
        } else if (path.startsWith('/v1/backup/download/') &&
            method == 'GET') {
          lastDownloadPath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'name': path.substring('/v1/backup/download/'.length),
            'content_base64': base64Encode(utf8.encode('yaml-contents')),
            'size_bytes': 13,
          }));
        } else if (path == '/v1/backup/restore-data' && method == 'POST') {
          lastDataRestorePath = path;
          lastDataRestoreBody =
              Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'restored_from': lastDataRestoreBody['name'],
            'restored': ['sessions.json'],
            'skipped': <String>[],
          }));
        } else {
          req.response.statusCode = 404;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': false,
            'code': 'not_found',
            'error': 'not found',
            'retryable': false,
          }));
        }
        await req.response.close();
      }
    }());
    return 'http://127.0.0.1:${server.port}';
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}
