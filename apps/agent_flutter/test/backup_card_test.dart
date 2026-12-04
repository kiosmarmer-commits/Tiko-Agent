import 'package:agent_flutter/ui/backup_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kartu backup/export settings (GUI-P2): tombol export memanggil callback,
/// hasil (path + daftar backup) tampil, error tampil inline. GUI-P4
/// lanjutan: tombol restore membuka dialog pilih backup, konfirmasi
/// memanggil onRestore, snackber sukses, error inline.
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

  testWidgets('restore: dialog daftar backup + konfirmasi memanggil onRestore',
      (tester) async {
    final restored = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {
              'ok': true,
              'path': '/data/backups/config-2026.json',
              'backups': ['config-2026.json'],
            },
            onBackups: () async => ['config-2026.json', 'config-2025.json'],
            onRestore: (name) async {
              restored.add(name);
              return {'ok': true, 'restored_from': name, 'revision': 42};
            },
          ),
        ),
      ),
    ));

    await tester.scrollUntilVisible(
      find.byKey(const Key('backup-restore')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('backup-restore')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('config-2025.json'), findsOneWidget);

    await tester.tap(find.byKey(const Key('backup-restore-option-config-2025.json')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(restored, ['config-2025.json']);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('restore: daftar kosong menampilkan pesan + confirm disabled',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => [],
            onRestore: (name) async => {'ok': true},
          ),
        ),
      ),
    ));

    await tester.scrollUntilVisible(
      find.byKey(const Key('backup-restore')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('backup-restore')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('backup-restore-empty')), findsOneWidget);
    final confirm = tester.widget<FilledButton>(
        find.byKey(const Key('backup-restore-confirm')));
    expect(confirm.onPressed, isNull);
  });

  testWidgets('restore: gagal inline error tampil', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => ['broken.json'],
            onRestore: (name) async =>
                throw ArgumentError('backup tidak memuat config_yaml'),
          ),
        ),
      ),
    ));

    await tester.scrollUntilVisible(
      find.byKey(const Key('backup-restore')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('backup-restore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore-option-broken.json')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(
        find.textContaining('backup tidak memuat config_yaml'), findsOneWidget);
  });
}
