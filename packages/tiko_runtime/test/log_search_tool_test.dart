import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late CostLedger ledger;
  late ActivityTracker tracker;
  late JobOutputStore jobOutputs;
  late ErrorMemoryStore errors;
  late LogSearchTool tool;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('log_search_test_');
    ledger = CostLedger(persistPath: '${tmp.path}/turn_costs.jsonl');
    tracker = ActivityTracker(persistPath: '${tmp.path}/session_activity.jsonl');
    jobOutputs = JobOutputStore(persistPath: '${tmp.path}/job_outputs.json');
    errors = ErrorMemoryStore(persistPath: '${tmp.path}/errors.json');
    await tracker.load();
    await ledger.load();
    tool = LogSearchTool(
      costLedger: ledger,
      activityTracker: tracker,
      jobOutputs: jobOutputs,
      errorMemory: errors,
    );
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  test('query kosong ditolak', () async {
    final r = await tool.run({'query': ' '}, _ctx());
    expect(r.isError, isTrue);
  });

  test('log kosong mengembalikan total_docs 0 tanpa error', () async {
    final r = await tool.run({'query': 'deploy'}, _ctx());
    expect(r.isError, isFalse);
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['total_docs'], 0);
    expect((out['results'] as List), isEmpty);
  });

  test('menemukan turn cost berdasarkan kata kunci session/model', () async {
    await ledger.record(CostEntry(
      ts: DateTime.utc(2026, 12, 1),
      session: 'sess-alpha',
      channel: 'telegram',
      userKey: 'alice',
      tokensUsed: 1200,
      toolCalls: 3,
      success: true,
      durationMs: 2500,
      model: 'hermes-large',
      costUsd: 0.02,
    ));
    await ledger.record(CostEntry(
      ts: DateTime.utc(2026, 12, 2),
      session: 'sess-beta',
      channel: 'web',
      userKey: 'bob',
      tokensUsed: 50,
      toolCalls: 0,
      success: false,
      durationMs: 400,
      model: 'hermes-small',
      costUsd: 0.001,
    ));
    final r = await tool.run({'query': 'sess-alpha tokens'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['total_docs'], 2);
    final results = (out['results'] as List).cast<Map<String, dynamic>>();
    expect(results, isNotEmpty);
    expect(results.first['text'], contains('sess-alpha'));
    expect(results.first['score'], greaterThan(0));
  });

  test('filter source=cost mengecualikan error dan job', () async {
    await ledger.record(CostEntry(
      ts: DateTime.utc(2026, 12, 1),
      session: 'sess-gamma',
      channel: 'web',
      userKey: 'carol',
      tokensUsed: 10,
      toolCalls: 0,
      success: true,
      durationMs: 100,
    ));
    await errors.record(ErrorMemoryEntry(
      signature: 'build failure hook',
      cause: 'git hook timeout',
      fix: 'increase hook timeout',
    ));
    final r =
        await tool.run({'query': 'timeout', 'source': 'cost'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    final results = (out['results'] as List).cast<Map<String, dynamic>>();
    for (final res in results) {
      expect(res['id'] as String, startsWith('cost:'));
    }
  });

  test('sumber job dan error dapat dicari', () async {
    await jobOutputs.record('job-42', 'nightly deploy succeeded');
    await errors.record(ErrorMemoryEntry(
      signature: 'deploy timeout hook',
      cause: 'git hook timed out after 30s',
      fix: 'bump hook timeout to 120s',
    ));
    final r = await tool.run({'query': 'deploy timeout'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    final results = (out['results'] as List).cast<Map<String, dynamic>>();
    final ids = results.map((e) => e['id'] as String).toList();
    expect(ids.where((id) => id.startsWith('job:')), isNotEmpty);
    expect(ids.where((id) => id.startsWith('error:')), isNotEmpty);
  });


  test('R13b: filter last mengecualikan entri lama', () async {
    await ledger.record(CostEntry(
      ts: DateTime.now().toUtc().subtract(const Duration(days: 30)),
      session: 'sess-old',
      channel: 'web',
      userKey: 'dave',
      tokensUsed: 100,
      toolCalls: 0,
      success: true,
      durationMs: 100,
    ));
    await ledger.record(CostEntry(
      ts: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
      session: 'sess-recent',
      channel: 'web',
      userKey: 'erin',
      tokensUsed: 200,
      toolCalls: 1,
      success: true,
      durationMs: 150,
    ));
    final r = await tool.run({'query': 'sess tokens', 'last': '24h'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['total_docs'], 1);
    expect(out['total_before_time_filter'], 2);
    final results = (out['results'] as List).cast<Map<String, dynamic>>();
    expect(results, isNotEmpty);
    expect(results.first['text'], contains('sess-recent'));
  });

  test('R13b: format last tidak valid ditolak jujur', () async {
    final r = await tool.run({'query': 'x', 'last': 'seminggu'}, _ctx());
    expect(r.isError, isTrue);
  });

  test('R13b: since/until ISO 8601 memfilter rentang', () async {
    await ledger.record(CostEntry(
      ts: DateTime.utc(2026, 1, 1),
      session: 'sess-jan',
      channel: 'web',
      userKey: 'fay',
      tokensUsed: 10,
      toolCalls: 0,
      success: true,
      durationMs: 50,
    ));
    await ledger.record(CostEntry(
      ts: DateTime.utc(2026, 6, 1),
      session: 'sess-jun',
      channel: 'web',
      userKey: 'gus',
      tokensUsed: 20,
      toolCalls: 0,
      success: true,
      durationMs: 60,
    ));
    final r = await tool.run({
      'query': 'sess',
      'since': '2026-03-01T00:00:00Z',
    }, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['total_docs'], 1);
    final results = (out['results'] as List).cast<Map<String, dynamic>>();
    expect(results.first['text'], contains('sess-jun'));
  });

  test('sumber activity ikut terindeks', () async {
    await tracker.recordTurn('sess-delta', 'cli', success: false);
    await tracker.recordTurn('sess-delta', 'cli', success: true);
    final r = await tool.run({'query': 'sess-delta failed'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    final results = (out['results'] as List).cast<Map<String, dynamic>>();
    expect(results, isNotEmpty);
    expect(results.first['id'], 'activity:sess-delta');
  });
}

Session _session() => Session(
      id: 'log-search-test',
      channel: 'test',
      userKey: 'tester',
    );

ToolContext _ctx() => ToolContext(
      session: _session(),
      workspacePath: Directory.systemTemp.path,
    );
