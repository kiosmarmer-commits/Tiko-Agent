import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/tool_hooks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// GUI-PH (docs/26 §4): halaman GUI Tool hooks — daftar aturan pre/post,
/// form add/edit, dan delete.
void main() {
  final snapshot = ToolHooksSnapshot(
    live: true,
    rules: [
      const ToolHookRuleInfo(
        phase: 'pre',
        tool: 'shell',
        script: 'hooks/deny-rm.sh',
        timeoutSec: 5,
        env: {'MODE': 'strict'},
      ),
      const ToolHookRuleInfo(
        phase: 'post',
        tool: '*',
        script: 'hooks/observe.sh',
      ),
    ],
  );

  Widget host(ToolHooksPage page) => MaterialApp(home: Scaffold(body: page));

  testWidgets('halaman kosong menampilkan empty state', (tester) async {
    await tester.pumpWidget(host(ToolHooksPage(
      snapshot: ToolHooksSnapshot(),
      online: true,
      loading: false,
      onAdd: (_) async {},
      onRefresh: null,
    )));
    expect(find.text('Belum ada tool hook'), findsOneWidget);
  });

  testWidgets('render kartu rule pre/post + chips script/timeout',
      (tester) async {
    await tester.pumpWidget(host(ToolHooksPage(
      snapshot: snapshot,
      online: true,
      loading: false,
    )));
    expect(find.byKey(const Key('tool-hook-card-0')), findsOneWidget);
    expect(find.byKey(const Key('tool-hook-card-1')), findsOneWidget);
    expect(find.text('shell'), findsOneWidget);
    expect(find.text('Semua tool'), findsOneWidget);
    expect(find.text('script \u00b7 hooks/deny-rm.sh'), findsOneWidget);
    expect(find.text('timeout \u00b7 5s'), findsOneWidget);
    expect(find.text('env: MODE'), findsOneWidget);
  });

  testWidgets('tombol add membuka form dan submit memanggil onAdd',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final payloads = <Map<String, dynamic>>[];
    await tester.pumpWidget(host(ToolHooksPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onAdd: (body) async => payloads.add(body),
    )));
    await tester.tap(find.byKey(const Key('tool-hooks-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('tool-hook-form-tool')), 'web_fetch');
    await tester.enterText(
        find.byKey(const Key('tool-hook-form-script')), 'hooks/gate.sh');
    await tester.enterText(
        find.byKey(const Key('tool-hook-form-timeout')), '20');
    await tester.tap(find.byKey(const Key('tool-hook-form-save')));
    await tester.pumpAndSettle();
    expect(payloads.single, {
      'phase': 'pre',
      'tool': 'web_fetch',
      'script': 'hooks/gate.sh',
      'timeout_sec': 20,
    });
  });

  testWidgets('form menolak script absolut dengan pesan error',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(ToolHooksPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onAdd: (_) async {},
    )));
    await tester.tap(find.byKey(const Key('tool-hooks-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('tool-hook-form-script')), '/etc/passwd');
    await tester.tap(find.byKey(const Key('tool-hook-form-save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Script harus path relatif workspace (tanpa ../ ~)'),
      findsOneWidget,
    );
  });

  testWidgets('delete dengan konfirmasi memanggil onDelete', (tester) async {
    final deleted = <int>[];
    await tester.pumpWidget(host(ToolHooksPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onDelete: (index) async => deleted.add(index),
    )));
    await tester.tap(find.byKey(const Key('tool-hook-delete-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(deleted, [0]);
  });
}
