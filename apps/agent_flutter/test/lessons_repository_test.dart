import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

/// docs/77 — halaman Lessons di atas fake agentd: `GET /v1/lessons`
/// sukses, `POST /v1/lessons/distill` sukses + validasi 400, dan
/// fail-closed 501 (provider belum di-wiring) diangkat jadi [ApiError].
void main() {
  group('GUI lessons (docs/77)', () {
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

    test('lessons() mengembalikan daftar lesson', () async {
      final lessons = await repo.lessons();
      expect(lessons.single['id'], 'l1');
      expect(lessons.single['times_reinforced'], 3);
      expect(fake.lastAuthHeader, 'Bearer t');
    });

    test('distillLessons() POST body min_reinforce & hasil distilasi',
        () async {
      final result = await repo.distillLessons(minReinforce: 2);
      expect(result['ok'], isTrue);
      expect(result['distilled'], ['lesson-l1']);
      expect(fake.lastDistillBody['min_reinforce'], 2);
    });

    test('501 fail-closed (provider belum di-wiring) menjadi ApiError',
        () async {
      fake.lessonsUnavailable = true;
      try {
        await repo.lessons();
        fail('harusnya melempar');
      } on ApiError catch (e) {
        expect(e.statusCode, 501);
        expect(e.message, isNotEmpty);
      }
      await expectLater(
        repo.distillLessons(),
        throwsA(isA<ApiError>()),
      );
    });
  });
}

class _ApiServer {
  HttpServer? _server;
  bool lessonsUnavailable = false;
  Map<String, dynamic>? lastDistillBody;
  String? lastAuthHeader;

  Future<String> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    _server!.listen((req) async {
      lastAuthHeader = req.headers.value('authorization');
      final path = req.uri.path;
      if (path == '/v1/lessons' && req.method == 'GET') {
        if (lessonsUnavailable) {
          req.response.statusCode = 501;
          req.response.write(
            jsonEncode({
              'error': 'not_implemented',
              'message': 'lessons not configured',
            }),
          );
          await req.response.close();
          return;
        }
        req.response.write(jsonEncode({
          'lessons': [
            {
              'id': 'l1',
              'trigger': 'deploy gagal',
              'insight': 'cek versi SDK',
              'action': 'analyze dulu',
              'times_reinforced': 3,
              'is_successful': true,
            },
          ],
        }));
        await req.response.close();
        return;
      }
      if (path == '/v1/lessons/distill' && req.method == 'POST') {
        final body =
            jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        if (body['min_reinforce'] is! int?) {
          req.response.statusCode = 400;
          req.response.write(jsonEncode({
            'error': 'invalid_request',
            'message': 'min_reinforce harus integer',
          }));
          await req.response.close();
          return;
        }
        lastDistillBody = Map<String, dynamic>.from(body);
        if (lessonsUnavailable) {
          req.response.statusCode = 501;
          req.response.write(jsonEncode({
            'error': 'not_implemented',
            'message': 'lesson distill not configured',
          }));
          await req.response.close();
          return;
        }
        req.response.write(jsonEncode({
          'ok': true,
          'distilled': ['lesson-l1'],
          'skipped': <String>[],
          'findings': <String>[],
          'considered': 1,
        }));
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      req.response.write(jsonEncode({'error': 'not found'}));
      await req.response.close();
    });
    return 'http://127.0.0.1:${_server!.port}';
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}
