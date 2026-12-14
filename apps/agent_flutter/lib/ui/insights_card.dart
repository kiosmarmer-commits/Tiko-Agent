import 'package:flutter/material.dart';

import '../l10n/loc.dart';
import 'info_card.dart';
import 'theme.dart';

const List<int> kInsightsDaysChoices = [7, 30, 90];

/// Kartu insight pemakaian (GUI-P4): ringkasan ledger biaya dari
/// `GET /v1/insights?days=N` — paritas `/insights [days]` TUI.
class InsightsCard extends StatelessWidget {
  const InsightsCard({
    super.key,
    required this.report,
    required this.days,
    this.loading = false,
    this.error,
    this.onDaysChanged,
    this.onRefresh,
  });

  final Map<String, dynamic>? report;
  final int days;
  final bool loading;
  final String? error;
  final ValueChanged<int>? onDaysChanged;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final overview =
        report?['overview'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final turns = (overview['turns'] as num?)?.toInt() ?? 0;
    final tokens = (overview['tokens'] as num?)?.toInt() ?? 0;
    final toolCalls = (overview['tool_calls'] as num?)?.toInt() ?? 0;
    final cost = (overview['cost_usd'] as num?)?.toDouble() ?? 0.0;
    final successRate = (overview['success_rate'] as num?)?.toDouble() ?? 0.0;
    final models = report?['models'] as List? ?? const [];
    // docs/78/79 — lampiran observability optimasi (knob off → section
    // 'enabled': false, tidak dirender).
    final cache = report?['cache_accounting'] as Map<String, dynamic>?;
    final cacheOn = cache != null && cache['enabled'] == true;
    final cacheRate =
        ((cache?['aggregate_hit_rate'] as num?) ?? 0.0) * 100.0;
    final toolCache = report?['tool_cache'] as Map<String, dynamic>?;
    final toolCacheOn = toolCache != null && toolCache['enabled'] != false;
    return InfoCard(
      title: loc.insightsCardTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final d in kInsightsDaysChoices)
                ChoiceChip(
                  key: Key('insights-days-$d'),
                  label: Text(loc.insightsDaysLabel(d)),
                  selected: d == days,
                  onSelected: onDaysChanged == null
                      ? null
                      : (_) => onDaysChanged!(d),
                ),
            ],
          ),
          const SizedBox(height: 8),
          loading
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : error != null
                  ? Text(
                      error!,
                      style: TextStyle(color: context.simpulDanger),
                    )
                  : report == null
                      ? Text(
                          loc.insightsNoData,
                          style: TextStyle(color: context.simpulMuted),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              loc.insightsOverviewLine(
                                turns,
                                tokens,
                                toolCalls,
                                cost.toStringAsFixed(2),
                              ),
                              style: const TextStyle(height: 1.5),
                            ),
                            Text(
                              loc.insightsSuccessRateLine(
                                (successRate * 100).toStringAsFixed(0),
                              ),
                              style: TextStyle(
                                color: context.simpulMuted,
                                height: 1.5,
                              ),
                            ),
                            if (cacheOn)
                              Text(
                                loc.insightsCacheHitRateLine(
                                  cacheRate.toStringAsFixed(1),
                                ),
                                style: TextStyle(
                                  color: context.simpulMuted,
                                  height: 1.5,
                                ),
                              ),
                            if (toolCacheOn)
                              Text(
                                loc.insightsToolCacheLine(
                                  (toolCache!['hits'] as num?)?.toInt() ?? 0,
                                  (toolCache['misses'] as num?)?.toInt() ?? 0,
                                  (toolCache['entries'] as num?)?.toInt() ?? 0,
                                ),
                                style: TextStyle(
                                  color: context.simpulMuted,
                                  height: 1.5,
                                ),
                              ),
                            if (models.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                loc.insightsTopModelsTitle,
                                style: TextStyle(color: context.simpulMuted),
                              ),
                              for (final m in models.take(3))
                                if (m is Map)
                                  Text(
                                    '· ${m['model'] ?? '?'} — '
                                    '${loc.insightsModelTokensLine((m['tokens'] as num?)?.toInt() ?? 0)}',
                                  ),
                            ],
                          ],
                        ),
        ],
      ),
    );
  }
}
