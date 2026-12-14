import 'package:agent_flutter/ui/lessons_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(LessonsPage page) => MaterialApp(home: Scaffold(body: page));

const _lesson = {
  'id': 'l1',
  'trigger': 'deploy gagal',
  'insight': 'cek versi SDK',
  'action': 'analyze dulu',
  'times_reinforced': 3,
  'is_successful': true,
};

void main() {
  testWidgets('menampilkan daftar lesson (docs/77)', (tester) async {
    await tester.pumpWidget(_wrap(LessonsPage(
      online: true,
      onLoad: () async => [Map<String, dynamic>.from(_lesson)],
      onDistill: ({int? minReinforce}) async => {},
    )));
    await tester.pump();

    expect(find.byKey(const Key('lessons-list')), findsOneWidget);
    expect(find.textContaining('l1 [ok] diperkuat 3x'), findsOneWidget);
    expect(find.textContaining('cek versi SDK → analyze dulu'),
        findsOneWidget);
  });

  testWidgets('kondisi kosong menampilkan pesan', (tester) async {
    await tester.pumpWidget(_wrap(LessonsPage(
      online: true,
      onLoad: () async => const [],
      onDistill: ({int? minReinforce}) async => {},
    )));
    await tester.pump();

    expect(find.textContaining('Belum ada pelajaran'), findsOneWidget);
  });

  testWidgets('tombol distill memanggil onDistill + tampilkan ringkasan',
      (tester) async {
    var distillCalls = 0;
    var loads = 0;
    await tester.pumpWidget(_wrap(LessonsPage(
      online: true,
      onLoad: () async {
        loads++;
        return loads == 1 ? [Map<String, dynamic>.from(_lesson)] : const [];
      },
      onDistill: ({int? minReinforce}) async {
        distillCalls++;
        return {
          'ok': true,
          'distilled': ['lesson-l1'],
          'skipped': <String>[],
          'findings': <String>[],
          'considered': 1,
        };
      },
    )));
    await tester.pump();

    await tester.tap(find.byKey(const Key('lessons-distill')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(distillCalls, 1);
    expect(find.byKey(const Key('lessons-distill-result')), findsOneWidget);
    expect(find.textContaining('1 draft skill dibuat'), findsOneWidget);
  });

  testWidgets('error fetch ditampilkan (fail-visible)', (tester) async {
    await tester.pumpWidget(_wrap(LessonsPage(
      online: true,
      onLoad: () async => throw Exception('daemon lama'),
      onDistill: ({int? minReinforce}) async => {},
    )));
    await tester.pump();

    expect(find.textContaining('Gagal memuat pelajaran'), findsOneWidget);
  });
}
