import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Paritas runtime GUI-P4 di atas fake agentd: ESTOP, insights, kompaksi
/// sesi, riset otomatis, tim bot, dan katalog A2UI.
void main() {
  group('GUI-P4: repository estop/insights/compact', () {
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

    test('estop() parse snapshot typed', () async {
      final snap = await repo.estop();
      expect(snap.engaged, isTrue);
      expect(snap.reason, 'deploy');
      expect(snap.engagedAt, '2026-02-10T15:30:00Z');
    });

    test('setEstop(false) POST body tanpa reason', () async {
      final snap = await repo.setEstop(false);
      expect(fake.lastEstopBody, {'engaged': false});
      expect(snap.engaged, isFalse);
    });

    test('setEstop(true, reason) POST body dengan reason', () async {
      final snap = await repo.setEstop(true, reason: 'maintenansi');
      expect(fake.lastEstopBody, {'engaged': true, 'reason': 'maintenansi'});
      expect(snap.engaged, isTrue);
    });

    test('insights() meneruskan days + parse map mentah', () async {
      final report = await repo.insights(days: 7);
      expect(fake.lastInsightsPath, '/v1/insights?days=7');
      expect(report['overview']['turns'], 12);
    });

    test('compactSession() POST endpoint + parse hasil', () async {
      final result = await repo.compactSession('flutter:default');
      expect(fake.lastCompactPath, '/v1/sessions/flutter%3Adefault/compact');
      expect(result['ok'], isTrue);
      expect(result['message'], 'konteks diringkas');
    });
  });

  group('GUI-P4: repository research/teams/catalogs', () {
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

    test('researchRuns() typed list', () async {
      final runs = await repo.researchRuns();
      expect(runs.length, 1);
      expect(runs.first.runId, 'run-1');
      expect(runs.first.ok, isTrue);
      expect(runs.first.tokensUsed, 1200);
    });

    test('researchRun() null untuk 404, map untuk 200', () async {
      expect(await repo.researchRun('missing'), isNull);
      final entry = await repo.researchRun('run-1');
      expect(entry!['report_text'], 'isi laporan');
    });

    test('startResearch() POST body diteruskan', () async {
      final result = await repo.startResearch({
        'question': 'apa itu mcp',
        'max_concurrency': 3,
      });
      expect(fake.lastResearchBody['question'], 'apa itu mcp');
      expect(result['run_id'], 'run-9');
    });

    test('teams() typed list', () async {
      final teams = await repo.teams();
      expect(teams.length, 1);
      expect(teams.first.id, 'marketing');
      expect(teams.first.members.length, 2);
      expect(teams.first.members.first.id, 'planner');
    });

    test('createTeam() POST + parse doc', () async {
      final doc = await repo.createTeam({
        'id': 'qa',
        'name': 'Tim QA',
        'description': '',
        'members': [
          {'id': 'tester', 'prompt': 'uji', 'role': 'custom', 'tier':
              'standard', 'max_turns': 8},
        ],
      });
      expect(fake.lastTeamBody['id'], 'qa');
      expect(doc!.id, 'qa');
    });

    test('updateTeam() PUT + deleteTeam() DELETE', () async {
      final doc = await repo.updateTeam('marketing', {'name': 'Baru'});
      expect(doc!.name, 'Baru');
      expect(await repo.deleteTeam('marketing'), isTrue);
    });

    test('startTeamRun() POST body diteruskan', () async {
      final result = await repo.startTeamRun({
        'goal': 'rilis',
        'team_id': 'marketing',
      });
      expect(fake.lastTeamRunBody['goal'], 'rilis');
      expect(result['run_id'], 'team-run-1');
    });

    test('surfaceCatalogs() parse daftar katalog', () async {
      final catalogs = await repo.surfaceCatalogs();
      expect(catalogs.length, 1);
      expect(catalogs.first.catalogId, 'standard');
      expect(catalogs.first.components.length, 3);
    });
  });
}

class _ApiServer {
  HttpServer? _server;
  Map<String, dynamic> lastEstopBody = {};
  String lastInsightsPath = '';
  String lastCompactPath = '';
  Map<String, dynamic> lastResearchBody = {};
  Map<String, dynamic> lastTeamBody = {};
  Map<String, dynamic> lastTeamRunBody = {};

  Future<String> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(() async {
      await for (final req in server) {
        final method = req.method;
        final path = req.uri.path;
        final query = req.uri.query;
        final body = await utf8.decoder.bind(req).join();
        req.response.headers.contentType = ContentType.json;
        if (path == '/v1/estop' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'engaged': true,
            'reason': 'deploy',
            'engaged_at': '2026-02-10T15:30:00Z',
          }));
        } else if (path == '/v1/estop' && method == 'POST') {
          lastEstopBody = Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'engaged': lastEstopBody['engaged'],
          }));
        } else if (path == '/v1/insights' && method == 'GET') {
          lastInsightsPath = '$path?$query';
          req.response.write(jsonEncode(<String, dynamic>{
            'days': 7,
            'overview': {'turns': 12},
          }));
        } else if (path.startsWith('/v1/sessions/') &&
            path.endsWith('/compact') &&
            method == 'POST') {
          lastCompactPath = path;
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'message': 'konteks diringkas',
          }));
        } else if (path == '/v1/research/runs' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'runs': [
              {
                'run_id': 'run-1',
                'question': 'apa itu mcp',
                'status': 'ok',
                'tokens_used': 1200,
                'tool_call_count': 4,
              },
            ],
          }));
        } else if (path.startsWith('/v1/research/runs/') &&
            method == 'GET') {
          if (path.endsWith('missing')) {
            req.response.statusCode = 404;
            req.response.write(jsonEncode(<String, dynamic>{
              'ok': false,
              'code': 'not_found',
              'error': 'run not found',
              'retryable': false,
            }));
          } else {
            req.response.write(jsonEncode(<String, dynamic>{
              'run': {'run_id': 'run-1'},
              'report_text': 'isi laporan',
            }));
          }
        } else if (path == '/v1/research/run' && method == 'POST') {
          lastResearchBody =
              Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.write(jsonEncode(<String, dynamic>{
            'run_id': 'run-9',
            'status': 'started',
          }));
        } else if (path == '/v1/teams' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'teams': [
              {
                'id': 'marketing',
                'name': 'Tim Marketing',
                'description': '',
                'members': [
                  {'id': 'planner', 'prompt': 'Buat rencana', 'role':
                      'planner', 'tier': 'standard', 'max_turns': 8},
                  {'id': 'writer', 'prompt': 'Tulis', 'role': 'custom',
                      'tier': 'fast', 'max_turns': 4},
                ],
              },
            ],
          }));
        } else if (path == '/v1/teams' && method == 'POST') {
          lastTeamBody = Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.statusCode = 201;
          req.response.write(jsonEncode(lastTeamBody));
        } else if (path == '/v1/teams/marketing' && method == 'PUT') {
          req.response.write(jsonEncode(<String, dynamic>{
            'id': 'marketing',
            'name': 'Baru',
            'description': '',
            'members': <Map<String, dynamic>>[
              {
                'id': 'planner',
                'prompt': 'Buat rencana',
                'role': 'planner',
                'tier': 'standard',
                'max_turns': 8,
              },
            ],
          }));
        } else if (path == '/v1/teams/marketing' && method == 'DELETE') {
          req.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'id': 'marketing',
            'deleted': true,
          }));
        } else if (path == '/v1/teams/run' && method == 'POST') {
          lastTeamRunBody = Map<String, dynamic>.from(jsonDecode(body) as Map);
          req.response.write(jsonEncode(<String, dynamic>{
            'run_id': 'team-run-1',
            'status': 'running',
          }));
        } else if (path == '/v1/surfaces/catalogs' && method == 'GET') {
          req.response.write(jsonEncode(<String, dynamic>{
            'version': 1,
            'catalogs': [
              {
                'catalog_id': 'standard',
                'components': ['Text', 'Button', 'Image'],
              },
            ],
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
