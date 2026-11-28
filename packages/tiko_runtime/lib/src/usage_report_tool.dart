part of 'tiko_runtime.dart';

/// usage_report — ekspos laporan pemakaian ke LLM (sumber kebenaran sama
/// dengan slash command `/usage`): ringkasan CostLedger, kredit harian,
/// dan anggaran per turn. Read-only; tidak mengubah state.
class UsageReportTool implements Tool {
  UsageReportTool({
    required this.costLedger,
    required this.config,
  });

  final CostLedger costLedger;
  final TikoConfig config;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'usage_report',
    description:
        'Laporan pemakaian sesi/token/biaya: ringkasan 7 hari terakhir '
        '(turn, token, tool calls, estimasi biaya), kredit harian, dan '
        'anggaran per turn. Read-only.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'days': {
          'type': 'integer',
          'description': 'Jangkauan ringkasan 1-30 hari (default 7).',
        },
        'group_by': {
          'type': 'string',
          'description': 'user | channel | day (default user).',
        },
      },
    },
    risk: 'low',
    parallelSafe: true,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final days = ((args['days'] as num?)?.toInt() ?? 7).clamp(1, 30);
    final groupByRaw = (args['group_by'] as String?)?.trim() ?? 'user';
    final groupBy =
        {'user', 'channel', 'day'}.contains(groupByRaw) ? groupByRaw : 'user';

    final output = <String, dynamic>{};
    try {
      final s = costLedger.summary(days: days, groupBy: groupBy);
      output['window_days'] = days;
      output['group_by'] = groupBy;
      output['summary'] = s;
    } catch (e) {
      output['summary_error'] = '$e';
    }

    if (config.dailyCreditLimitUsd > 0) {
      output['daily_credit_limit_usd'] = config.dailyCreditLimitUsd;
      output['credit_note'] =
          'Lacak spentToday via slash command /usage — tracker kredit '
          'berada pada runtime, bukan tool.';
    }

    output['per_turn_budget'] = {
      'max_iterations': config.maxIterations,
      'max_tokens': config.maxTokensPerTask,
      'max_tool_calls': config.maxToolCalls,
      'max_wall_clock_sec': config.maxWallClockSec,
    };

    return ToolResult(callId: '', content: jsonEncode(output));
  }
}
