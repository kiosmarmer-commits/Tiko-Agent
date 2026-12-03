import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/channels_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Form kredensial channel (GUI-P2): dialog env per channel — nilai
/// diteruskan ke callback, field kosong tidak dikirim, error tampil inline.
void main() {
  const snapshot = ChannelsSnapshot(channels: [
    ChannelInfo(
      channel: 'telegram',
      active: false,
      env: ['TG_TOKEN', 'TG_ALLOW'],
      envSet: {'TG_TOKEN': true},
    ),
  ]);

  Future<(List<(String, Map<String, String>)>, ChannelsPage)> host(
    WidgetTester tester, {
    bool failOnSave = false,
  }) async {
    final calls = <(String, Map<String, String>)>[];
    final page = ChannelsPage(
      snapshot: snapshot,
      online: true,
      loading: false,
      onSetChannelEnv: (channel, values) async {
        if (failOnSave) throw StateError('gagal simpan');
        calls.add((channel, values));
        return {'ok': true, 'channel': channel};
      },
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
    return (calls, page);
  }

  Future<List<(String, Map<String, String>)>> openAndSave(
    WidgetTester tester, {
    Map<String, String> input = const {'TG_TOKEN': 'abc', 'TG_ALLOW': ''},
    bool failOnSave = false,
  }) async {
    final (calls, _) = await host(tester, failOnSave: failOnSave);
    await tester
        .tap(find.byKey(const Key('channel-env-open-telegram')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('channel-env-dialog')), findsOneWidget);
    for (final e in input.entries) {
      await tester.enterText(find.byKey(Key('channel-env-field-${e.key}')),
          e.value);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('channel-env-save')));
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('kartu channel: indikator env terisi + progress', (tester) async {
    await host(tester);
    expect(find.byKey(const Key('channel-env-chip-TG_TOKEN')), findsOneWidget);
    expect(find.text('TG_TOKEN terisi'), findsOneWidget);
    expect(find.text('TG_ALLOW belum diisi'), findsOneWidget);
    expect(find.text('1/2 kredensial terisi'), findsOneWidget);
  });

  testWidgets('dialog: hanya nilai non-kosong yang dikirim', (tester) async {
    final calls = await openAndSave(tester);
    expect(calls, hasLength(1));
    expect(calls.first.$1, 'telegram');
    expect(calls.first.$2, {'TG_TOKEN': 'abc'});
  });

  testWidgets('dialog: sukses -> snackbar restart note', (tester) async {
    await openAndSave(tester);
    expect(find.byKey(const Key('channel-env-dialog')), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('dialog: gagal simpan -> error inline tetap terbuka',
      (tester) async {
    await openAndSave(tester, failOnSave: true);
    expect(find.byKey(const Key('channel-env-dialog')), findsOneWidget);
    expect(find.textContaining('gagal simpan'), findsOneWidget);
  });

  testWidgets('dialog: tanpa isi apa pun -> pesan tidak ada nilai baru',
      (tester) async {
    await openAndSave(tester, input: const {});
    expect(find.byKey(const Key('channel-env-dialog')), findsOneWidget);
    expect(find.textContaining('Tidak ada nilai baru'), findsOneWidget);
  });
}
