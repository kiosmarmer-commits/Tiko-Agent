import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('usage_report returns ledger summary and per-turn budget', () async {
    final tmp = Directory.systemTemp.createTempSync('usage_report');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final ledger = CostLedger(persistPath: '${tmp.path}/costs.jsonl');
    await ledger.record(
      CostEntry(
        ts: DateTime.now().toUtc(),
        session: 's1',
        channel: 'cli',
        userKey: 'u1',
        tokensUsed: 1200,
        toolCalls: 3,
        success: true,
        durationMs: 500,
        costUsd: 0.01,
      ),
    );

    final cfg = TikoConfig(
      maxIterations: 24,
      maxTokensPerTask: 100000,
      maxToolCalls: 40,
      maxWallClockSec: 600,
      dailyCreditLimitUsd: 5.0,
    );
    final tool = UsageReportTool(costLedger: ledger, config: cfg);
    final session = Session(id: 's1', channel: 'cli', userKey: 'u1');
    final ctx = ToolContext(session: session, workspacePath: tmp.path);

    final result = await tool.run({'days': 7}, ctx);
    expect(result.isError, isFalse);
    expect(result.content, contains('"max_iterations":24'));
    expect(result.content, contains('tool_calls'));
  });
}
