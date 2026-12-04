import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

/// GUI-PH (docs/26 §4): repository tool hooks di atas fake agentd —
/// GET/POST/PATCH/DELETE `/v1/tool-hooks*`.
void main() {
  group('GUI-PH: repository tool hooks', () {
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

    test('toolHooks() mengembalikan snapshot typed + flag live', () async {
      final snap = await repo.toolHooks();
      expect(snap.rules.length, 2);
      expect(snap.live, isTrue);
      expect(snap.rules[0].phase, 'pre');
      expect(snap.rules[0].tool, 'shell');
      expect(snap.rules[0].script, 'hooks/deny-rm.sh');
      expect(snap.rules[0].timeoutSec, 5);
      expect(snap.rules[0].env, {'MODE': 'strict'});
      expect(snap.rules[1].phase, 'post');
      expect(snap.rules[1].tool, '*');
    });

    test('addToolHook POST body phase/tool/script/timeout_sec', () async {
      await repo.addToolHook({
        'phase': 'pre',
        'tool': 'execute_code',
        'script': 'hooks/gate.sh',
        'timeout_sec': 10,
      });
      expect(fake.lastAddPath, '/v1/tool-hooks');
      expect(fake.lastAddBody, {
        'phase': 'pre',
        'tool': 'execute_code',
        'script': 'hooks/gate.sh',
        'timeout_sec': 10,
      });
    });

    test('updateToolHook PATCH berindeks + deleteToolHook DELETE', () async {
      await repo.updateToolHook(1, {
        'phase': 'post',
        'tool': '*',
        'script': 'hooks/observe.sh',
      });
      expect(fake.lastUpdatePath, '/v1/tool-hooks/1');
      await repo.deleteToolHook(2);
      expect(fake.lastDeletePath, '/v1/tool-hooks/2');
    });

    test('payload invalid 400 → ApiError invalidRequest', () async {
      try {
        await repo.addToolHook({'phase': 'salah'});
        fail('harusnya melempar');
      } on ApiError catch (e) {
        expect(e.statusCode, 400);
      }
    });

    test('bearer tetap di header', () async {
      await repo.toolHooks();
      expect(fake.lastAuthHeader, 'Bearer t');
    });
  });
}

class _ApiServer {
  HttpServer? _server;
  String lastAuthHeader = '';
  String lastAddPath = '';
  Map<String, dynamic> lastAddBody = {};
  String lastUpdatePath = '';
  String lastDeletePath = '';

  Future<String> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(() async {
      await for (final req in server) {
        final method = req.method;
        final path = req.uri.path;
        req.response.headers.contentType = ContentType.json;
        final auth = req.headers.value('authorization') ?? '';
        if (path.startsWith('/v1/tool-hooks')) lastAuthHeader = auth;

        if (path == '/v1/tool-hooks' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'rules': [
              {
                'phase': 'pre',
                'tool': 'shell',
                'script': 'hooks/deny-rm.sh',
                'timeout_sec': 5,
                'env': {'MODE': 'strict'},
              },
              {
                'phase': 'post',
                'tool': '*',
                'script': 'hooks/observe.sh',
                'timeout_sec': 30,
              },
            ],
            'live': true,
          }));
        } else if (path == '/v1/tool-hooks' && method == 'POST') {
          lastAddPath = path;
          lastAddBody = Map<String, dynamic>.from(
              jsonDecode(await utf8.decoder.bind(req).join()) as Map);
          final valid = lastAddBody['phase'] == 'pre' ||
              lastAddBody['phase'] == 'post';
          if (!valid) {
            req.response.statusCode = 400;
            req.response.write(jsonEncode(<String, dynamic>{
              'ok': false,
              'code': 'invalid_request',
              'error': "phase harus 'pre' atau 'post'",
              'retryable': false,
            }));
          } else {
            req.response.write(jsonEncode(<String, dynamic>{
              'ok': true,
              'rules': <Map<String, dynamic>>[],
              'live': true,
            }));
          }
        } else if (RegExp(r'^/v1/tool-hooks/\d+$').hasMatch(path) &&
            method == 'PATCH') {
          lastUpdatePath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'rules': <Map<String, dynamic>>[],
            'live': true,
          }));
        } else if (RegExp(r'^/v1/tool-hooks/\d+$').hasMatch(path) &&
            method == 'DELETE') {
          lastDeletePath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'rules': <Map<String, dynamic>>[],
            'live': true,
          }));
        } else {
          req.response.statusCode = 404;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': false,
            'code': 'not_found',
            'error': 'endpoint tidak dikenal: $method $path',
            'retryable': false,
          }));
        }
        await req.response.close();
      }
    }());
    return 'http://localhost:${server.port}';
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}
