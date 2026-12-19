import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Provider config wizard (GUI-P0) di atas fake agentd: snapshot config,
/// upsert, delete, probe koneksi, dan katalog preset.
void main() {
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

  test('providerConfig() parsing snapshot typed', () async {
    final snap = await repo.providerConfig();
    expect(snap.defaultId, 'mock');
    expect(snap.providers.length, 2);
    expect(snap.providers[0].id, 'mock');
    expect(snap.providers[0].secretPresent, isFalse);
    expect(snap.providers[1].secretEnvVar, 'OPENAI_API_KEY');
    expect(snap.providers[1].secretPresent, isTrue);
    expect(snap.presets.map((p) => p.id), contains('openai'));
  });

  test('upsertProviderConfig() POST body utuh', () async {
    final result = await repo.upsertProviderConfig(<String, dynamic>{
      'id': 'openai-main',
      'type': 'openai',
      'api_key': 'sk-x',
      'enabled': true,
    });
    expect(result['ok'], isTrue);
    expect(result['revision'], 3);
    expect(fake.lastUpsertPath, '/v1/providers/config');
    expect(fake.lastUpsertBody['id'], 'openai-main');
    expect(fake.lastUpsertBody['api_key'], 'sk-x');
  });

  test('deleteProviderConfig() DELETE path id ter-encode', () async {
    final result = await repo.deleteProviderConfig('old provider');
    expect(result['ok'], isTrue);
    expect(fake.lastDeletePath, '/v1/providers/config/old%20provider');
  });

  test('testProviderConnection() POST probe', () async {
    final result = await repo.testProviderConnection(<String, dynamic>{
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:9/v1',
    });
    expect(result['ok'], isTrue);
    expect(fake.lastTestPath, '/v1/providers/test');
    expect(fake.lastTestBody['type'], 'openai_compat');
  });

  test('providerPresets() parsing daftar preset', () async {
    final presets = await repo.providerPresets();
    expect(presets.map((p) => p.id), containsAll(['openai', 'deepseek']));
    expect(presets.firstWhere((p) => p.id == 'openai').defaultModel, 'gpt-4o');
  });

  test('providerConfig() memakai preset endpoint khusus', () async {
    fake.configPresetsEmpty = true;
    final snap = await repo.providerConfig();
    expect(snap.presets.map((p) => p.id), containsAll(['openai', 'deepseek']));
  });

  test('providerConfig() fallback ke preset snapshot bila endpoint gagal',
      () async {
    fake.presetsEndpointUnavailable = true;
    final snap = await repo.providerConfig();
    expect(snap.presets.map((p) => p.id), contains('openai'));
  });

  test('reloadProviders() POST endpoint hot-reload', () async {
    final result = await repo.reloadProviders();
    expect(result['ok'], isTrue);
    expect(fake.lastReloadPath, '/v1/providers/config/reload');
    expect(result['restart_required'], isFalse);
  });

  test('501 → ApiError (daemon lama)', () async {
    fake.notImplemented = true;
    await expectLater(repo.providerConfig(), throwsA(isA<Exception>()));
  });
}

class _ApiServer {
  HttpServer? _server;
  bool notImplemented = false;
  bool configPresetsEmpty = false;
  bool presetsEndpointUnavailable = false;
  String lastUpsertPath = '';
  Map<String, dynamic> lastUpsertBody = {};
  String lastDeletePath = '';
  String lastTestPath = '';
  String lastReloadPath = '';
  Map<String, dynamic> lastTestBody = {};

  Future<String> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(() async {
      await for (final req in server) {
        final method = req.method;
        final path = req.uri.path;
        req.response.headers.contentType = ContentType.json;
        if (notImplemented) {
          req.response.statusCode = 501;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': false,
            'code': 'not_implemented',
            'error': 'provider config manager not configured',
          }));
          await req.response.close();
          continue;
        }
        if (path == '/v1/providers/config' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'default': 'mock',
            'providers': [
              {'id': 'mock', 'type': 'mock', 'enabled': true},
              {
                'id': 'openai-main',
                'type': 'openai',
                'secret_env_var': 'OPENAI_API_KEY',
                'secret_present': true,
              },
            ],
            'presets': configPresetsEmpty
                ? <Map<String, dynamic>>[]
                : [
                    {
                      'id': 'openai',
                      'base_url': 'https://api.openai.com/v1',
                      'default_model': 'gpt-4o',
                    },
                    {
                      'id': 'deepseek',
                      'base_url': 'https://api.deepseek.com/v1',
                      'default_model': 'deepseek-chat',
                    },
                  ],
          }));
        } else if (path == '/v1/providers/config' && method == 'POST') {
          lastUpsertPath = path;
          lastUpsertBody = jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'id': lastUpsertBody['id'],
            'revision': 3,
            'restart_required': true,
          }));
        } else if (path.startsWith('/v1/providers/config/') &&
            method == 'DELETE') {
          lastDeletePath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'id': Uri.decodeComponent(path.split('/').last),
          }));
        } else if (path == '/v1/providers/test' && method == 'POST') {
          lastTestPath = path;
          lastTestBody = jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>;
          req.response
              .write(jsonEncode(<String, dynamic>{'ok': true, 'status': 200}));
        } else if (path == '/v1/providers/config/reload' &&
            method == 'POST') {
          lastReloadPath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'providers': ['mock'],
            'default': 'mock',
            'restart_required': false,
          }));
        } else if (path == '/v1/providers/presets' && method == 'GET') {
          if (presetsEndpointUnavailable) {
            req.response.statusCode = 501;
            req.response.write(jsonEncode(<String, dynamic>{
              'ok': false,
              'error': 'presets unavailable',
            }));
          } else {
            req.response.write(jsonEncode(<String, dynamic>{
              'presets': [
                {
                  'id': 'openai',
                  'base_url': 'https://api.openai.com/v1',
                  'default_model': 'gpt-4o',
                },
                {
                  'id': 'deepseek',
                  'base_url': 'https://api.deepseek.com/v1',
                  'default_model': 'deepseek-chat',
                },
              ],
            }));
          }
        } else {
          req.response.statusCode = 404;
          req.response
              .write(jsonEncode(<String, dynamic>{'ok': false, 'error': 'nf'}));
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
