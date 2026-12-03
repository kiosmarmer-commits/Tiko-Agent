import 'package:agent_flutter/ui/backup_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kartu backup/export settings (GUI-P2): tombol export memanggil callback,
/// hasil (path + daftar backup) tampil, error tampil inline.
void main() {
  testWidgets('export sukses: path + daftar backup tampil', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async {
              calls++;
              return {
                'ok': true,
                'path': '/data/backups/config-2026.json',
                'backups': ['config-2026.json', 'config-2025.json'],
              };
            },
          ),
        ),
      ),
    ));

    await tester.scrollUntilVisible(
      find.byKey(const Key('backup-export')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('backup-export')));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.textContaining('/data/backups/config-2026.json'),
        findsOneWidget);
    expect(find.text('Backup tersedia (2)'), findsOneWidget);
    expect(find.text('config-2025.json'), findsOneWidget);
  });

  testWidgets('export gagal: error inline tampil', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => throw StateError('config tidak ditemukan'),
          ),
        ),
      ),
    ));
    await tester.scrollUntilVisible(
      find.byKey(const Key('backup-export')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('backup-export')));
    await tester.pumpAndSettle();

    expect(find.textContaining('config tidak ditemukan'), findsOneWidget);
  });
}
