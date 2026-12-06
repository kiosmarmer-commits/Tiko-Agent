import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Kontrak skema endpoint yang dikonsumsi GUI (agent_flutter):
///
/// - `GET /v1/status`  -> kartu Dashboard + `RoutingSummary.fromStatus`
///   (tiko_widgets/status_view.dart) membaca `routing.default`,
///   `routing.tiers`, `routing.providers`, `routing.health`, `mcp.servers`.
/// - `GET /v1/skills`  -> `SkillItem.fromMap` (agent_flutter/data/models.dart)
///   membaca `slug`, `name`, `description`, `triggers`, `tools`, `version`,
///   `status`, `uses`, `successes`, `metrics.positive`, `metrics.negative`,
///   `golden_score`, `golden_total`, `approved_by`.
///
/// Payload fixture dicerminkan dari wiring produksi `apps/agentd`:
/// `statusProvider` (agentd.dart) dan `RuntimeSkillApi._skillJson`
/// (runtime_skill_api.dart). Bentuk key dipin persis — perubahan skema
/// di salah satu sisi harus gagal di sini, bukan di runtime GUI.
void main() {
  late HttpApiServer server;

  setUp(() async {
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      statusProvider: () => {
        'ok': true,
        'provider': 'ollama',
        'memory': 'sqlite',
        'safe_mode': false,
        'resource_profile': 'standard',
        'sandbox': 'none',
        'routing': {
          'default': 'ollama',
          'tiers': {'1': 'ollama', '2': 'ollama-cloud'},
          'providers': ['ollama', 'ollama-cloud'],
          'health': {
            'ollama': {'open': false, 'failures': 0},
          },
        },
        'mcp': {
          'servers': [
            {'id': 'docs', 'type': 'http', 'enabled': true, 'risk': 'low'},
          ],
        },
      },
      skillApi: _FakeSkillApi(),
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> get(String path) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl('GET', uri);
      request.headers.set(
        'authorization',
        'Bearer manager-token-0123456789abcdef',
      );
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      expect(response.statusCode, 200, reason: '$path -> $text');
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  test('/v1/status: kunci routing & mcp yang dibaca RoutingSummary',
      () async {
    final body = await get('/v1/status');

    final routing = body['routing'] as Map<String, dynamic>;
    expect(routing.keys,
        containsAll(['default', 'tiers', 'providers', 'health']));
    expect((routing['tiers'] as Map).keys, everyElement(isIn(['1', '2', '3'])));
    expect(routing['providers'], isA<List<dynamic>>());
    expect((routing['health'] as Map)['ollama'], isA<Map<dynamic, dynamic>>());

    final mcp = body['mcp'] as Map<String, dynamic>;
    final servers = mcp['servers'] as List<dynamic>;
    expect(servers, isNotEmpty);
    expect(
      (servers.single as Map).keys,
      containsAll(['id', 'type', 'enabled', 'risk']),
    );

    expect(body.keys, containsAll(['ok', 'provider', 'safe_mode']));
  });

  test('/v1/skills: kunci item yang dibaca SkillItem.fromMap', () async {
    final body = await get('/v1/skills');
    final skills = body['skills'] as List<dynamic>;
    expect(skills, isNotEmpty);

    final item = Map<String, dynamic>.from(skills.single as Map);
    expect(
      item.keys,
      containsAll([
        'slug',
        'name',
        'description',
        'triggers',
        'tools',
        'version',
        'status',
        'uses',
        'successes',
        'metrics',
        'golden_score',
        'golden_total',
        'approved_by',
      ]),
    );

    final metrics = item['metrics'] as Map<String, dynamic>;
    expect(
      metrics.keys,
      containsAll(['uses', 'successes', 'positive', 'negative']),
    );
    expect(metrics['positive'], isA<num>());
    expect(metrics['negative'], isA<num>());

    expect(
      item['status'],
      isNot('draft'),
      reason: 'GUI gate feedbackAllowed membedakan draft/retired',
    );
  });
}

/// SkillApi minimal: hanya listSkills yang dipakai kontrak ini.
class _FakeSkillApi implements SkillApi {
  @override
  Future<Map<String, dynamic>> listSkills(HttpRequest req) async => {
        'skills': [
          {
            'slug': 'ringkas-rapor',
            'name': 'Ringkas Rapor',
            'description': 'Merangkum rapor siswa.',
            'triggers': ['ringkas rapor'],
            'tools': ['read_file'],
            'version': 3,
            'status': 'approved',
            'uses': 12,
            'successes': 11,
            'golden_score': 0.92,
            'golden_total': 1.0,
            'approved_by': 'maintainer',
            'metrics': {
              'uses': 12,
              'successes': 11,
              'positive': 7,
              'negative': 2,
              'last_used_at': '2026-01-01T00:00:00.000Z',
            },
          },
        ],
      };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
