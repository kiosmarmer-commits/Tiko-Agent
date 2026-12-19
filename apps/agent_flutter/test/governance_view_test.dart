import 'package:agent_flutter/ui/governance_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('menampilkan snapshot governance dan initialization', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var initialized = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GovernancePage(
            snapshot: {
              'initialized': false,
              'summary': {
                'risk_count': 1,
                'high_open_risks': 1,
                'system_count': 1,
                'open_incidents': 1,
                'evaluation_count': 1,
              },
              'policy': {
                'compliance_claim': 'none',
                'automated_deletion': false,
              },
              'monitoring': {'estop_engaged': true},
              'risks': [
                {
                  'id': 'GOV-001',
                  'title': 'Prompt injection',
                  'likelihood': 3,
                  'impact': 5,
                  'status': 'open',
                  'owner': 'operator',
                },
              ],
              'systems': [
                {
                  'id': 'tiko',
                  'name': 'Tiko Agent',
                  'risk_tier': 'high',
                  'status': 'pending',
                  'models': [],
                },
              ],
              'incidents': [
                {
                  'id': 'inc-1',
                  'severity': 'high',
                  'status': 'open',
                  'summary': 'Test incident',
                  'actor': 'test',
                },
              ],
              'evaluations': [
                {'suite': 'security', 'status': 'pass', 'score': 100},
              ],
            },
            online: true,
            onInitialize: () async {
              initialized += 1;
              return {'ok': true};
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('GOV-001 · Prompt injection'), findsOneWidget);
    expect(find.text('inc-1 · high · open'), findsOneWidget);
    expect(find.text('security · pass'), findsOneWidget);

    await tester.tap(find.byKey(const Key('governance-initialize')));
    await tester.pump();
    expect(initialized, 1);
  });
}
