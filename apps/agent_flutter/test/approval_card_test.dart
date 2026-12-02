import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/approval_card.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(ConfirmRequest confirm, {VoidCallback? onAllow, VoidCallback? onDeny}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('id'),
    home: Scaffold(
      body: ApprovalCard(
        confirm: confirm,
        onAllow: onAllow ?? () {},
        onDeny: onDeny ?? () {},
      ),
    ),
  );
}

void main() {
  testWidgets('chip risiko + nama tool + args tampil di kartu approval',
      (tester) async {
    await tester.pumpWidget(_wrap(
      ConfirmRequest(
        id: 'a-1',
        prompt: 'Tulis file /tmp/x.txt?',
        tool: 'write_file',
        risk: 'high',
        args: '{"path": "/tmp/x.txt"}',
      ),
    ));

    expect(find.byKey(const Key('chip-approval-risk')), findsOneWidget);
    expect(find.text('Risiko: high'), findsOneWidget);
    expect(find.text('write_file'), findsOneWidget);
    expect(find.text('{"path": "/tmp/x.txt"}'), findsOneWidget);
    expect(find.byKey(const Key('btn-approval-allow')), findsOneWidget);
    expect(find.byKey(const Key('btn-approval-deny')), findsOneWidget);
  });

  testWidgets('tanpa data approval (transport lama): chip disembunyikan, '
      'nama tool fallback', (tester) async {
    await tester.pumpWidget(_wrap(
      ConfirmRequest(id: 'a-2', prompt: 'Izinkan tool?'),
    ));

    expect(find.byKey(const Key('chip-approval-risk')), findsNothing);
    expect(find.text('tool tidak diketahui'), findsOneWidget);
    expect(find.byKey(const Key('btn-approval-allow')), findsOneWidget);
    expect(find.byKey(const Key('btn-approval-deny')), findsOneWidget);
  });

  testWidgets('tombol deny dan allow memanggil callback terpisah',
      (tester) async {
    var allowed = false;
    var denied = false;
    await tester.pumpWidget(_wrap(
      ConfirmRequest(id: 'a-3', prompt: 'p', tool: 'patch_file', risk: 'medium'),
      onAllow: () => allowed = true,
      onDeny: () => denied = true,
    ));

    await tester.tap(find.byKey(const Key('btn-approval-deny')));
    expect(denied, isTrue);
    expect(allowed, isFalse);

    await tester.tap(find.byKey(const Key('btn-approval-allow')));
    expect(allowed, isTrue);
  });
}
