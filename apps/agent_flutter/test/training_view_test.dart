import 'package:agent_flutter/ui/training_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Training pipeline AI lokal (T0–T5, docs/21) di GUI: consent chips,
/// build dataset, review kandidat workflow, dan unlearning.
void main() {
  final status = {
    'config': {'enabled': true, 'min_quality': 55, 'format': 'messages'},
    'scopes': {'chat': true, 'memory': false, 'files': false},
    'audit': const <Map<String, dynamic>>[],
  };

  Widget host(TrainingPage page) => MaterialApp(home: Scaffold(body: page));

  Future<void> pumpFull(WidgetTester tester, TrainingPage page) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(page));
    await tester.pumpAndSettle();
  }

  testWidgets('render consent chips + status config', (tester) async {
    await pumpFull(tester, TrainingPage(
      status: status,
      online: true,
      loading: false,
    ));
    expect(find.byKey(const Key('training-scope-chat')), findsOneWidget);
    expect(find.byKey(const Key('training-scope-memory')), findsOneWidget);
    expect(find.byKey(const Key('training-scope-files')), findsOneWidget);
    expect(find.byKey(const Key('training-build-run')), findsOneWidget);
    expect(find.byKey(const Key('training-induce-run')), findsOneWidget);
    expect(find.byKey(const Key('training-unlearn-run')), findsOneWidget);
  });

  testWidgets('ketuk chip scope memanggil grant/revoke sesuai status',
      (tester) async {
    final calls = <(String, String)>[];
    await pumpFull(tester, TrainingPage(
      status: status,
      online: true,
      loading: false,
      onSetConsent: (action, scope) async => calls.add((action, scope)),
      onRefresh: () async {},
    ));
    await tester.tap(find.byKey(const Key('training-scope-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('training-scope-memory')));
    await tester.pumpAndSettle();
    expect(calls, contains(('revoke', 'chat')));
    expect(calls, contains(('grant', 'memory')));
  });

  testWidgets('build mengirim body lengkap (format, kualitas, flag)',
      (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await pumpFull(tester, TrainingPage(
      status: status,
      online: true,
      loading: false,
      onBuild: (body) async {
        bodies.add(body);
        return {'counts': {'written': 3}};
      },
      onRefresh: () async {},
    ));
    await tester.tap(find.byKey(const Key('training-build-run')));
    await tester.pumpAndSettle();
    expect(bodies.single['out'], 'data/training/dataset.jsonl');
    expect(bodies.single['format'], 'messages');
    expect(bodies.single['min_quality'], 55);
    expect(bodies.single['sensitive'], isFalse);
  });

  testWidgets('induce menampilkan kandidat + meta review-only',
      (tester) async {
    await pumpFull(tester, TrainingPage(
      status: status,
      online: true,
      loading: false,
      onInduce: (body) async => {
        'candidates': [
          {
            'id': 'wf-abc123',
            'suggested_name': 'workflow-memory_store-web_search-code_write',
            'sequence': ['memory_store', 'web_search', 'code_write'],
            'occurrences': 5,
            'sessions': 4,
            'avg_quality': 92.5,
          },
        ],
        'skill_drafts_written': 1,
      },
      onRefresh: () async {},
    ));
    await tester.tap(find.byKey(const Key('training-induce-run')));
    await tester.pumpAndSettle();
    expect(find.text('memory_store → web_search → code_write'),
        findsOneWidget);
    expect(find.textContaining('5x'), findsOneWidget);
  });

  testWidgets('unlearn wajib konfirmasi, lalu memanggil handler',
      (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await pumpFull(tester, TrainingPage(
      status: status,
      online: true,
      loading: false,
      onUnlearn: (body) async {
        bodies.add(body);
        return {'action': 'dataset_deleted', 'files_deleted': 2};
      },
      onRefresh: () async {},
    ));
    await tester.tap(find.byKey(const Key('training-unlearn-run')));
    await tester.pumpAndSettle();
    expect(bodies, isEmpty, reason: 'dialog konfirmasi masih terbuka');
    await tester.tap(find.text('Hapus dataset').last);
    await tester.pumpAndSettle();
    expect(bodies.single['scope'], 'chat');
    expect(bodies.single['actor'], 'gui');
  });
}
