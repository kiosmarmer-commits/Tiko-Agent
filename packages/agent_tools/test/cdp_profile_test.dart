import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  test('resolveProfileDir: tanpa param dan env -> null (profil temp)', () {
    expect(
      CdpSession.resolveProfileDir(null, env: const {}),
      isNull,
    );
  });

  test('resolveProfileDir: env kosong/whitespace -> null', () {
    expect(
      CdpSession.resolveProfileDir(null, env: {'TIKO_BROWSER_PROFILE_DIR': '  '}),
      isNull,
    );
  });

  test('resolveProfileDir: param eksplisit dipakai dan direktori dibuat', () {
    final dir = Directory.systemTemp.createTempSync('tiko-profile-test-');
    try {
      final target =
          '${dir.path}${Platform.pathSeparator}nested${Platform.pathSeparator}profile';
      final resolved = CdpSession.resolveProfileDir(target, env: const {});
      expect(resolved, isNotNull);
      expect(resolved!.existsSync(), isTrue);
      expect(resolved.path, target);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('resolveProfileDir: env TIKO_BROWSER_PROFILE_DIR dipakai bila param null',
      () {
    final dir = Directory.systemTemp.createTempSync('tiko-profile-test-');
    try {
      final resolved = CdpSession.resolveProfileDir(null, env: {
        'TIKO_BROWSER_PROFILE_DIR': dir.path,
      });
      expect(resolved, isNotNull);
      expect(resolved!.path, dir.path);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('resolveProfileDir: param eksplisit menang atas env', () {
    final dirA = Directory.systemTemp.createTempSync('tiko-profile-test-');
    final dirB = Directory.systemTemp.createTempSync('tiko-profile-test-');
    try {
      final resolved = CdpSession.resolveProfileDir(dirA.path, env: {
        'TIKO_BROWSER_PROFILE_DIR': dirB.path,
      });
      expect(resolved!.path, dirA.path);
    } finally {
      dirA.deleteSync(recursive: true);
      dirB.deleteSync(recursive: true);
    }
  });

  test('resolveProfileDir: direktori yang sudah ada tidak dibuat ulang', () {
    final dir = Directory.systemTemp.createTempSync('tiko-profile-test-');
    try {
      final before = dir.statSync().modified;
      final resolved = CdpSession.resolveProfileDir(dir.path, env: const {});
      expect(resolved!.path, dir.path);
      expect(dir.existsSync(), isTrue);
      expect(dir.statSync().modified.isBefore(before), isFalse);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
