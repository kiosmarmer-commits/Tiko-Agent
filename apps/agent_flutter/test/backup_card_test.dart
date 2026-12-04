import 'package:agent_flutter/ui/backup_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kartu backup/restore settings + data (GUI-P2/P4): tombol export config &
/// data memanggil callback, hasil (path + daftar backup) tampil, error
/// inline. Restore: dialog pilih snapshot, chips section untuk restore
/// selektif, konfirmasi memanggil onRestore/onRestoreData.
void main() {
  testWidgets('export config sukses: path + daftar backup tampil',
      (tester) async {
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

  testWidgets('export data: tombol memanggil onDataExport', (tester) async {
    var dataCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onDataExport: () async {
              dataCalls++;
              return {
                'ok': true,
                'path': '/data/backups/data-2026.json',
                'file_count': 3,
                'backups': ['data-2026.json'],
              };
            },
          ),
        ),
      ),
    ));

    await tester.scrollUntilVisible(
      find.byKey(const Key('backup-export-data')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('backup-export-data')));
    await tester.pumpAndSettle();

    expect(dataCalls, 1);
    expect(find.textContaining('/data/backups/data-2026.json'),
        findsOneWidget);
  });

  testWidgets('restore config: dialog + konfirmasi memanggil onRestore',
      (tester) async {
    final restored = <String, List<String>?>{};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => {
              'backups': ['config-2026.json', 'config-2025.json'],
              'details': [
                {
                  'name': 'config-2026.json',
                  'kind': 'config',
                  'sections': ['profile', 'providers'],
                },
              ],
            },
            onRestore: (name, sections) async {
              restored[name] = sections;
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

    await tester
        .tap(find.byKey(const Key('backup-restore-option-config-2026.json')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('backup-section-profile')), findsOneWidget);
    expect(find.byKey(const Key('backup-section-providers')), findsOneWidget);

    await tester.tap(find.byKey(const Key('backup-section-providers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(restored, hasLength(1));
    expect(restored['config-2026.json'], ['providers']);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('restore data: snapshot data-* memanggil onRestoreData',
      (tester) async {
    final restoredData = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => {
              'backups': ['data-2026.json'],
              'details': [
                {'name': 'data-2026.json', 'kind': 'data'},
              ],
            },
            onRestore: (name, sections) async =>
                throw StateError('tidak boleh dipanggil'),
            onRestoreData: (name) async {
              restoredData.add(name);
              return {'ok': true, 'restored_from': name, 'file_count': 3};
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
    await tester
        .tap(find.byKey(const Key('backup-restore-option-data-2026.json')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(restoredData, ['data-2026.json']);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('restore: daftar kosong menampilkan pesan + confirm disabled',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => {'backups': [], 'details': []},
            onRestore: (name, sections) async => {'ok': true},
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
            onBackups: () async => {
              'backups': ['broken.json'],
              'details': [],
            },
            onRestore: (name, sections) async =>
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
    await tester
        .tap(find.byKey(const Key('backup-restore-option-broken.json')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-restore-confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining('backup tidak memuat config_yaml'),
        findsOneWidget);
  });

  testWidgets('download: ikon unduh per baris memanggil onDownload + snackbar',
      (tester) async {
    final downloaded = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => {
              'backups': ['config-2026.json'],
              'details': [
                {'name': 'config-2026.json', 'kind': 'config'},
              ],
            },
            onRestore: (name, sections) async => {'ok': true},
            onDownload: (name) async {
              downloaded.add(name);
              return {
                'name': name,
                'content_base64': 'eWFtbC1jb250ZW50cw==',
                'size_bytes': 13,
              };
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
    await tester
        .tap(find.byKey(const Key('backup-download-config-2026.json')));
    await tester.pumpAndSettle();

    expect(downloaded, ['config-2026.json']);
    expect(find.textContaining('tiko-config-2026.json'), findsOneWidget);
  });

  testWidgets('download gagal: snackbar error tampil', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BackupCard(
            onExport: () async => {'ok': true, 'path': '', 'backups': []},
            onBackups: () async => {
              'backups': ['config-2026.json'],
              'details': [],
            },
            onRestore: (name, sections) async => {'ok': true},
            onDownload: (name) async =>
                throw StateError('konten backup kosong'),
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
    await tester
        .tap(find.byKey(const Key('backup-download-config-2026.json')));
    await tester.pumpAndSettle();

    expect(find.textContaining('konten backup kosong'), findsOneWidget);
  });
}
