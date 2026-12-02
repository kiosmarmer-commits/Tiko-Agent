import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  final session = Session(id: 's1', channel: 'cli', userKey: 'u1');

  Map<String, dynamic> jsonOf(ToolResult r) =>
      jsonDecode(r.content) as Map<String, dynamic>;

  group('SessionLensTool', () {
    late Directory workspace;
    late ToolContext ctx;

    setUp(() {
      workspace = Directory.systemTemp.createTempSync('session_lens_ws');
      ctx = ToolContext(session: session, workspacePath: workspace.path);
      final dir = Directory('${workspace.path}/data/trajectories');
      dir.createSync(recursive: true);
      File('${dir.path}/traj-2026-12-01.jsonl').writeAsStringSync([
        jsonEncode({
          'ts': '2026-12-01T01:00:00Z',
          'session': 's-a',
          'input': 'pertanyaan 1',
          'output': 'jawaban 1',
          'tools': ['web_search', 'read_file'],
          'latency_ms': 1200,
          'success': true,
        }),
        jsonEncode({
          'ts': '2026-12-01T02:00:00Z',
          'session': 's-a',
          'input': 'pertanyaan 2',
          'output': 'gagal',
          'tools': ['shell'],
          'latency_ms': 3000,
          'success': false,
        }),
        jsonEncode({
          'ts': '2026-12-01T03:00:00Z',
          'session': 's-b',
          'input': 'pertanyaan 3',
          'output': 'jawaban 3',
          'tools': ['web_search'],
          'latency_ms': 800,
          'success': true,
        }),
      ].join('\n'));
    });

    tearDown(() {
      workspace.deleteSync(recursive: true);
    });

    final tool = SessionLensTool();

    test('statistik lengkap: turns, sessions, success rate, latensi, tools',
        () async {
      final r = await tool.run({}, ctx);
      expect(r.isError, isFalse);
      final out = jsonOf(r);
      expect(out['total_turns'], 3);
      expect(out['sessions'], 2);
      expect(out['success_rate'], closeTo(2 / 3, 1e-9));
      expect(out['avg_latency_ms'], closeTo(1666.67, 0.01));
      final topTools = (out['top_tools'] as List).cast<Map>();
      expect(topTools.first['tool'], anyOf('web_search', 'shell'));
      expect(topTools.first['count'], greaterThanOrEqualTo(1));
    });

    test('filter session', () async {
      final r = await tool.run({'session': 's-b'}, ctx);
      final out = jsonOf(r);
      expect(out['total_turns'], 1);
      expect(out['sessions'], 1);
      expect(out['success_rate'], 1.0);
    });

    test('last N membatasi entri', () async {
      final r = await tool.run({'last': 2}, ctx);
      final out = jsonOf(r);
      expect(out['total_turns'], 2);
      expect(out['sessions'], 2);
      final errors = out['recent_errors'] as List;
      expect(errors, hasLength(1));
      expect((errors.first as Map)['session'], 's-a');
    });

    test('directory kosong tidak error', () async {
      final empty = Directory.systemTemp.createTempSync('lens_empty');
      addTearDown(() => empty.deleteSync(recursive: true));
      final c = ToolContext(session: session, workspacePath: empty.path);
      final r = await tool.run({}, c);
      expect(r.isError, isFalse);
      expect(jsonOf(r)['total_turns'], 0);
    });

    test('baris korup dilewati tanpa menggagalkan analisis', () async {
      final dir = Directory('${workspace.path}/data/trajectories');
      File('${dir.path}/traj-2026-12-02.jsonl').writeAsStringSync(
          '{bukan json}\n${jsonEncode({'session': 's-c', 'success': true, 'tools': []})}\n');
      final r = await tool.run({}, ctx);
      expect(r.isError, isFalse);
      expect(jsonOf(r)['sessions'], 3);
    });

    test('directory traversal ditolak', () async {
      final r = await tool.run({'directory': '../../etc'}, ctx);
      expect(r.isError, isTrue);
    });
  });

  group('TraceverseOtelTool', () {
    test('record + status buffer', () async {
      final tool = TraceverseOtelTool(endpoint: 'http://collector.test');
      await tool.run({
        'action': 'record',
        'name': 'agent.turn',
        'duration_ms': 250,
        'attributes': {'session': 's1'},
      }, ctxOf());
      final status = await tool.run({'action': 'status'}, ctxOf());
      final out = jsonOf(status);
      expect(out['buffered'], 1);
      expect(out['endpoint'], 'http://collector.test');
    });

    test('export POST {endpoint}/v1/traces payload resourceSpans', () async {
      final requests = <http.Request>[];
      final tool = TraceverseOtelTool(
        endpoint: 'http://collector.test',
        httpClient: MockClient((req) async {
          requests.add(req);
          return http.Response('{}', 200);
        }),
      );
      await tool.run({
        'action': 'record',
        'name': 'agent.turn',
        'duration_ms': 100,
        'attributes': {'k': 'v'},
        'status': 'error',
      }, ctxOf());
      final r = await tool.run({'action': 'export'}, ctxOf());
      expect(r.isError, isFalse);
      expect(jsonOf(r)['exported'], 1);
      expect(requests.single.url.toString(), 'http://collector.test/v1/traces');
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      final rs = body['resourceSpans'] as List;
      final spans = ((rs.first as Map)['scopeSpans'] as List)
          .map((s) => (s as Map)['spans'] as List)
          .expand((e) => e)
          .cast<Map>()
          .toList();
      expect(spans, hasLength(1));
      expect(spans.first['name'], 'agent.turn');
      expect(spans.first['status']['code'], 'STATUS_CODE_ERROR');
      final attrs = (spans.first['attributes'] as List).cast<Map>();
      expect(attrs.first['key'], 'k');
      expect((attrs.first['value'] as Map)['stringValue'], 'v');
    });

    test('export buffer kosong tidak POST', () async {
      var called = false;
      final tool = TraceverseOtelTool(
        endpoint: 'http://collector.test',
        httpClient: MockClient((_) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );
      final r = await tool.run({'action': 'export'}, ctxOf());
      expect(r.isError, isFalse);
      expect(jsonOf(r)['exported'], 0);
      expect(called, isFalse);
    });

    test('record tanpa nama = error', () async {
      final tool = TraceverseOtelTool(endpoint: 'http://collector.test');
      final r = await tool.run({'action': 'record'}, ctxOf());
      expect(r.isError, isTrue);
    });
  });

  group('AlibabaObservabilityTool', () {
    test('status tanpa konfigurasi = configured false', () async {
      final tool = AlibabaObservabilityTool(httpClient: MockClient((_) async => http.Response('{}', 200)));
      final r = await tool.run({'action': 'status'}, ctxOf());
      expect(jsonOf(r)['configured'], isFalse);
    });

    test('flush fail-closed tanpa konfigurasi', () async {
      final tool = AlibabaObservabilityTool(
          httpClient: MockClient((_) async => http.Response('{}', 200)));
      await tool.run({'action': 'track', 'event': {'level': 'info'}}, ctxOf());
      final r = await tool.run({'action': 'flush'}, ctxOf());
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('fail-closed'));
    });

    test('track + flush POST ke /track dengan __logs__', () async {
      final requests = <http.Request>[];
      final tool = AlibabaObservabilityTool(
        project: 'proj',
        endpoint: 'cn-hangzhou.log.aliyuncs.com',
        logstore: 'store',
        httpClient: MockClient((req) async {
          requests.add(req);
          return http.Response('{}', 200);
        }),
      );
      await tool.run({
        'action': 'track',
        'event': {'level': 'info', 'msg': 'halo'},
      }, ctxOf());
      final r = await tool.run({'action': 'flush'}, ctxOf());
      expect(r.isError, isFalse);
      expect(jsonOf(r)['flushed'], 1);
      expect(requests.single.url.toString(),
          'https://proj.cn-hangzhou.log.aliyuncs.com/logstores/store/track');
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      final logs = body['__logs__'] as List;
      expect(logs, hasLength(1));
      expect((logs.first as Map)['msg'], 'halo');
      expect((logs.first as Map)['__time__'], isNotNull);
    });

    test('HTTP >= 400 fail-closed dan buffer tidak hilang', () async {
      final tool = AlibabaObservabilityTool(
        project: 'proj',
        endpoint: 'cn-hangzhou.log.aliyuncs.com',
        logstore: 'store',
        httpClient: MockClient((_) async => http.Response('{}', 500)),
      );
      await tool.run({'action': 'track', 'event': {'m': 1}}, ctxOf());
      final r = await tool.run({'action': 'flush'}, ctxOf());
      expect(r.isError, isTrue);
      final status = await tool.run({'action': 'status'}, ctxOf());
      expect(jsonOf(status)['buffered'], 1);
    });
  });
}

ToolContext ctxOf() =>
    ToolContext(session: Session(id: 's', channel: 'cli', userKey: 'u'), workspacePath: '.');
