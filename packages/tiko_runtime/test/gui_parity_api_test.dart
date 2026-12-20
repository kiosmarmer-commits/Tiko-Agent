import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Paritas runtime GUI-P4: `usageInsights` (laporan insight dari ledger
/// biaya) dan `compactSessionNow` (kompaksi manual sesi dari REST/GUI).
void main() {
  late Directory temp;
  late TikoRuntime rt;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-gui-parity-');
    final configDir = await Directory(p.join(temp.path, 'config')).create();
    await File(p.join(configDir.path, 'agent.yaml')).writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  max_iterations: 4
''');
    rt = await TikoRuntime.create(
      configPath: p.join(configDir.path, 'agent.yaml'),
    );
  });

  tearDown(() async {
    await rt.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('usageInsights: overview + per model dari ledger terisi', () async {
    final now = DateTime.now().toUtc();
    await rt.costLedger.record(CostEntry(
      ts: now.subtract(const Duration(days: 1)),
      session: 's-a',
      channel: 'gui',
      userKey: 'u1',
      tokensUsed: 400,
      toolCalls: 4,
      success: true,
      durationMs: 500,
      model: 'openai/gpt-5',
      costUsd: 0.02,
    ));
    await rt.costLedger.record(CostEntry(
      ts: now.subtract(const Duration(days: 2)),
      session: 's-b',
      channel: 'telegram',
      userKey: 'u1',
      tokensUsed: 100,
      toolCalls: 0,
      success: false,
      durationMs: 300,
      model: 'anthropic/claude-y',
      costUsd: 0.01,
    ));

    final report = rt.usageInsights(days: 30);
    expect(report['empty'], isFalse);
    final o = report['overview'] as Map<String, dynamic>;
    expect(o['turns'], 2);
    expect(o['tokens'], 500);
    final models = report['models'] as List;
    expect((models.first as Map)['model'], 'gpt-5');
  });

  test('usageInsights: ledger kosong -> empty', () {
    final report = rt.usageInsights(days: 7);
    expect(report['empty'], isTrue);
  });

  test(
    'compactSessionNow: sesi pendek -> ok false dengan pesan',
    () async {
      final r = await rt.compactSessionNow('gui:kosong');
      expect(r.ok, isFalse);
      expect(r.message, isNotEmpty);
    },
  );

  test(
    'compactSessionNow: sesi cukup panjang -> pipeline kompaksi jalan',
    () async {
      const sessionId = 'gui:panjang';
      await rt.sessions.getOrCreate(
        sessionId,
        channel: 'gui',
        userKey: 'u1',
      );
      for (var i = 0; i < 6; i++) {
        await rt.sessions.appendTurn(
          sessionId,
          user: 'pertanyaan $i tentang arsitektur sistem terdistribusi',
          assistant:
              'jawaban $i yang cukup panjang untuk membuat riwayat bernilai '
              'kompaksi: poin-poin desain, trade-off, dan keputusan penting.',
        );
      }
      final r = await rt.compactSessionNow(sessionId);
      expect(r.ok, isTrue);
      expect(r.message, isNotEmpty);
    },
  );

  test(
    'usageInsights (docs/78): knob off -> section observability fail-closed',
    () {
      final report = rt.usageInsights(days: 7);
      expect((report['cache_accounting'] as Map)['enabled'], isFalse);
      expect((report['tool_cache'] as Map)['enabled'], isFalse);
      expect((report['otel'] as Map)['enabled'], isFalse);
      expect(rt.agentMonitorStatus()['token_efficiency'],
          isA<Map<dynamic, dynamic>>());
    },
  );

  test(
    'usageInsights (docs/78): knob on -> cache_accounting + tool_cache stats',
    () async {
      final configDir = await Directory(p.join(temp.path, 'config-on')).create();
      await File(p.join(configDir.path, 'agent.yaml')).writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data-on')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  max_iterations: 4
  cache_accounting: true
  tool_result_cache: true
''');
      final rtOn = await TikoRuntime.create(
        configPath: p.join(configDir.path, 'agent.yaml'),
      );
      try {
        final report = rtOn.usageInsights(days: 7);
        final cache = report['cache_accounting'] as Map<String, dynamic>;
        expect(cache['enabled'], isTrue);
        expect(cache['aggregate_hit_rate'], isA<num>());
        final toolCache = report['tool_cache'] as Map<String, dynamic>;
        expect(toolCache['enabled'], isNull);
        expect(toolCache['entries'], 0);
        expect(toolCache['hits'], 0);
        final te = rtOn.agentMonitorStatus()['token_efficiency']
            as Map<String, dynamic>;
        expect((te['tool_cache'] as Map)['entries'], 0);
      } finally {
        await rtOn.close();
      }
    },
  );
}
