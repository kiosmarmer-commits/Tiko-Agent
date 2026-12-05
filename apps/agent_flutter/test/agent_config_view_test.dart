import 'package:agent_flutter/ui/agent_config_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fase 56 fase B: halaman pengaturan algoritma agent — render snapshot
/// whitelist, draft perubahan, dan submit patch via onPatch.
void main() {
  final snapshot = {
    'config_path': '/cfg/agent.yaml',
    'revision': 7,
    'restart_required': true,
    'sections': {
      'adversarial_twin': {
        'enabled': false,
        'max_calls_per_day': 10,
        'max_tokens_per_call': 700,
      },
      'group_chat': {
        'enabled': false,
        'speaker_selection': 'round_robin',
      },
      'voice': {
        'tts_provider': 'minimax',
        'tts_api_key': 'env:MY_TTS_KEY',
      },
    },
    'agent': {
      'deliberation': true,
      'daily_credit_limit_usd': 5.0,
    },
  };

  Widget host(AgentConfigPage page) => MaterialApp(home: Scaffold(body: page));

  testWidgets('halaman kosong menampilkan empty state', (tester) async {
    await tester.pumpWidget(host(AgentConfigPage(
      snapshot: null,
      online: true,
      loading: false,
    )));
    expect(find.byKey(const Key('agent-config-save-bar')), findsNothing);
  });

  testWidgets('render grup section + baris agent dengan kontrol sesuai tipe',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(AgentConfigPage(
      snapshot: snapshot,
      online: true,
      loading: false,
    )));
    expect(
      find.byKey(const Key('agent-config-group-adversarial_twin')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('agent-config-group-agent')), findsOneWidget);
    // bool → switch
    expect(
      find.byKey(const Key('agent-config-row-agent.deliberation')),
      findsOneWidget,
    );
    // enum → dropdown
    expect(
      find.byKey(const Key('agent-config-dropdown-group_chat.speaker_selection')),
      findsOneWidget,
    );
    // angka → field
    expect(
      find.byKey(
        const Key('agent-config-field-adversarial_twin.max_calls_per_day'),
      ),
      findsOneWidget,
    );
    // string → field
    expect(
      find.byKey(const Key('agent-config-field-voice.tts_provider')),
      findsOneWidget,
    );
  });

  testWidgets('toggle switch + edit angka → save mengirim updates',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final patches = <Map<String, dynamic>>[];
    await tester.pumpWidget(host(AgentConfigPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onPatch: (updates) async {
        patches.add(updates);
        return {
          'ok': true,
          'revision': 8,
          'applied': 'pending_restart',
          'updated': updates.keys.toList(),
        };
      },
    )));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('agent-config-row-agent.deliberation')),
      warnIfMissed: false,
    );
    await tester.enterText(
      find.byKey(const Key('agent-config-field-adversarial_twin.max_calls_per_day')),
      '20',
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('agent-config-save')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('agent-config-save')));
    await tester.pumpAndSettle();

    expect(patches, hasLength(1));
    expect(patches.single['agent.deliberation'], isFalse);
    expect(patches.single['adversarial_twin.max_calls_per_day'], 20);
    // Snackbar sukses memuat info revisi + restart.
    expect(find.text('Tersimpan (revisi 8) — berlaku setelah restart daemon.'),
        findsOneWidget);
  });

  testWidgets('applied=live → snackbar "langsung aktif" tanpa restart',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(AgentConfigPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onPatch: (updates) async => {
        'ok': true,
        'revision': 9,
        'applied': 'live',
        'updated': updates.keys.toList(),
      },
    )));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('agent-config-row-agent.deliberation')),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const Key('agent-config-save')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('agent-config-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-config-saved-live-snackbar')),
        findsOneWidget);
    expect(find.text('Tersimpan (revisi 9) — langsung aktif tanpa restart.'),
        findsOneWidget);
  });

  testWidgets('discard mengosongkan draft tanpa memanggil onPatch',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var patchCount = 0;
    await tester.pumpWidget(host(AgentConfigPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onPatch: (updates) async {
        patchCount++;
        return const {'ok': true};
      },
    )));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('agent-config-row-agent.deliberation')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(find.byKey(const Key('agent-config-save-bar')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('agent-config-discard')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('agent-config-discard')));
    await tester.pumpAndSettle();

    expect(patchCount, 0);
    expect(find.byKey(const Key('agent-config-save-bar')), findsNothing);
  });

  testWidgets('patch gagal → snackbar error, draft tetap ada', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(AgentConfigPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onPatch: (updates) async =>
          throw Exception("path 'agent.deliberation' tidak valid"),
    )));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('agent-config-row-agent.deliberation')),
      warnIfMissed: false,
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('agent-config-save')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('agent-config-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-config-error-snackbar')), findsOneWidget);
    expect(find.byKey(const Key('agent-config-save-bar')), findsOneWidget);
  });
}
