import 'package:agent_flutter/ui/insights_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kartu insight pemakaian (GUI-P4): chip 7/30/90 hari memanggil
/// onDaysChanged, overview + model teratas tampil dari report map.
void main() {
  final report = <String, dynamic>{
    'days': 30,
    'empty': false,
    'overview': {
      'turns': 12,
      'tokens': 3400,
      'tool_calls': 5,
      'success_rate': 0.9166,
      'cost_usd': 0.42,
    },
    'models': [
      {'model': 'gpt-5', 'tokens': 2400},
      {'model': 'claude-y', 'tokens': 1000},
    ],
  };

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
    );
    await tester.pump();
  }

  testWidgets('report tampil: overview + model teratas', (tester) async {
    await pump(tester, InsightsCard(report: report, days: 30));
    expect(find.text('Insight pemakaian'), findsOneWidget);
    expect(find.textContaining('12 turn'), findsOneWidget);
    expect(find.textContaining('92%'), findsOneWidget);
    expect(find.textContaining('gpt-5'), findsOneWidget);
    expect(find.textContaining('claude-y'), findsOneWidget);
  });

  testWidgets('chip hari: onDaysChanged terpanggil', (tester) async {
    int? selected;
    await pump(
      tester,
      InsightsCard(
        report: report,
        days: 30,
        onDaysChanged: (days) => selected = days,
      ),
    );
    await tester.tap(find.byKey(const Key('insights-days-7')));
    await tester.pump();
    expect(selected, 7);
    await tester.tap(find.byKey(const Key('insights-days-90')));
    await tester.pump();
    expect(selected, 90);
  });

  testWidgets('lampiran cache (docs/78/79): tampil bila knob on',
      (tester) async {
    await pump(
      tester,
      InsightsCard(
        report: {
          ...report,
          'cache_accounting': {'enabled': true, 'aggregate_hit_rate': 0.4234},
          'tool_cache': {'entries': 2, 'hits': 5, 'misses': 7},
        },
        days: 30,
      ),
    );
    expect(find.textContaining('Cache prompt: hit-rate 42.3%'),
        findsOneWidget);
    expect(find.textContaining('Cache tool: 5 hit'), findsOneWidget);
  });

  testWidgets('lampiran cache: knob off tidak dirender', (tester) async {
    await pump(
      tester,
      InsightsCard(
        report: {
          ...report,
          'cache_accounting': {'enabled': false},
          'tool_cache': {'enabled': false},
        },
        days: 30,
      ),
    );
    expect(find.textContaining('Cache prompt'), findsNothing);
    expect(find.textContaining('Cache tool'), findsNothing);
  });

  testWidgets('error + loading + report null', (tester) async {
    await pump(
      tester,
      InsightsCard(report: null, days: 30, error: 'daemon offline'),
    );
    expect(find.text('daemon offline'), findsOneWidget);
    await pump(tester, InsightsCard(report: null, days: 30));
    expect(find.text('Belum ada data pemakaian.'), findsOneWidget);
  });
}
