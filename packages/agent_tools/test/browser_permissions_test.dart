import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/src/browser_permissions.dart';
import 'package:agent_tools/src/browser_recording.dart';
import 'package:test/test.dart';

void main() {
  group('BrowserPermissions', () {
    test('default mengizinkan semua kategori', () {
      final perms = const BrowserPermissions();
      expect(perms.denialFor('navigate'), isNull);
      expect(perms.denialFor('evaluate'), isNull);
      expect(
        perms.denialFor('screenshot', writesFile: true),
        isNull,
      );
    });

    test('readUrl=false menolak aksi baca termasuk turunannya', () {
      final perms = const BrowserPermissions(
        readUrl: false,
        executeUrl: true,
        downloadUrl: true,
      );
      for (final action in ['navigate', 'read_text', 'screenshot', 'pdf']) {
        expect(perms.denialFor(action), contains('read_url'));
      }
      expect(perms.denialFor('screenshot', writesFile: true),
          contains('read_url'));
    });

    test('executeUrl=false hanya menolak aksi eksekusi', () {
      final perms = const BrowserPermissions(
        readUrl: true,
        executeUrl: false,
        downloadUrl: true,
      );
      for (final action in ['evaluate', 'click', 'type', 'fill_form']) {
        expect(perms.denialFor(action), contains('execute_url'));
      }
      expect(perms.denialFor('navigate'), isNull);
      expect(perms.denialFor('screenshot'), isNull);
    });

    test('downloadUrl=false hanya menolak aksi tulis-file', () {
      final perms = const BrowserPermissions(
        readUrl: true,
        executeUrl: true,
        downloadUrl: false,
      );
      expect(
        perms.denialFor('screenshot', writesFile: true),
        contains('download_url'),
      );
      expect(
        perms.denialFor('screenshot', writesFile: false),
        isNull,
      );
      // Menulis file ke disk selalu butuh download_url, apa pun aksinya.
      expect(
        perms.denialFor('navigate', writesFile: true),
        contains('download_url'),
      );
    });

    test('aksi tak dikenal fail-closed sebagai aksi baca', () {
      final perms = const BrowserPermissions(
        readUrl: false,
        executeUrl: false,
        downloadUrl: false,
      );
      expect(perms.denialFor('unknown_action'), contains('read_url'));

      final allowAll = const BrowserPermissions();
      expect(allowAll.denialFor('unknown_action'), isNull);
    });
  });

  group('saveBrowserRecording', () {
    test('menyimpan frame + manifest sebagai artifact browser', () {
      final workspace =
          Directory.systemTemp.createTempSync('tiko-recording-test');
      addTearDown(() => workspace.deleteSync(recursive: true));
      final frame = base64.encode(List<int>.filled(4, 1));

      final result = saveBrowserRecording(
        workspace: workspace.path,
        framesBase64: [frame, frame],
        url: 'https://contoh.dev',
        durationMs: 2000,
        now: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );

      expect(result['dir'], '.tiko/browser/recording-1700000000000');
      expect(result['frames'], 2);
      final manifest = jsonDecode(
        File(
          '${workspace.path}/.tiko/browser/recording-1700000000000/manifest.json',
        ).readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(manifest['url'], 'https://contoh.dev');
      expect(manifest['frames'], 2);
      expect(manifest['fps'], closeTo(1.0, 0.001));
      expect(
        File(
          '${workspace.path}/.tiko/browser/recording-1700000000000/frame-0002.png',
        ).readAsBytesSync(),
        List<int>.filled(4, 1),
      );
    });

    test('workspace kosong gagal eksplisit', () {
      expect(
        () => saveBrowserRecording(
          workspace: '',
          framesBase64: const [],
          url: 'https://contoh.dev',
          durationMs: 100,
        ),
        throwsArgumentError,
      );
    });
  });
}
