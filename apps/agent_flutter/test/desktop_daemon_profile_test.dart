import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/daemon/desktop_daemon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempHome;

  setUp(() {
    tempHome = Directory.systemTemp.createTempSync('tiko-profile-test-');
  });

  tearDown(() {
    tempHome.deleteSync(recursive: true);
  });

  group('M3 (docs/30): DesktopDaemon.isValidProfileName', () {
    test('nama valid diterima', () {
      expect(DesktopDaemon.isValidProfileName('kerja'), isTrue);
      expect(DesktopDaemon.isValidProfileName('a'), isTrue);
      expect(DesktopDaemon.isValidProfileName('p_1-x'), isTrue);
      expect(DesktopDaemon.isValidProfileName('a${'b' * 31}'), isTrue);
    });

    test('nama tidak valid ditolak (anti path-traversal)', () {
      expect(DesktopDaemon.isValidProfileName(''), isFalse);
      expect(DesktopDaemon.isValidProfileName(' Kerja'), isFalse);
      expect(DesktopDaemon.isValidProfileName('Kerja'), isFalse);
      expect(DesktopDaemon.isValidProfileName('../x'), isFalse);
      expect(DesktopDaemon.isValidProfileName('a/b'), isFalse);
      expect(DesktopDaemon.isValidProfileName('-x'), isFalse);
      expect(DesktopDaemon.isValidProfileName('_x'), isFalse);
      expect(DesktopDaemon.isValidProfileName('a${'b' * 32}'), isFalse);
    });
  });

  group('M3 (docs/30): DesktopDaemon.profileHome', () {
    test('nama valid → <home>/profiles/<name>', () {
      expect(
        DesktopDaemon.profileHome('kerja', homeOverride: tempHome.path),
        p.join(tempHome.path, 'profiles', 'kerja'),
      );
    });

    test('null/kosong/tidak valid → null (pakai home default)', () {
      expect(
        DesktopDaemon.profileHome(null, homeOverride: tempHome.path),
        isNull,
      );
      expect(
        DesktopDaemon.profileHome('', homeOverride: tempHome.path),
        isNull,
      );
      expect(
        DesktopDaemon.profileHome('../escape', homeOverride: tempHome.path),
        isNull,
      );
      expect(
        DesktopDaemon.profileHome('  kerja  ', homeOverride: tempHome.path),
        p.join(tempHome.path, 'profiles', 'kerja'),
      );
    });
  });

  group('M3 (docs/30): DesktopDaemon.listProfiles', () {
    test('tanpa registry → kosong', () {
      expect(
        DesktopDaemon.listProfiles(homeOverride: tempHome.path),
        isEmpty,
      );
    });

    test('registry valid → nama terurut', () {
      Directory(p.join(tempHome.path, 'profiles', 'kerja'))
          .createSync(recursive: true);
      File(p.join(tempHome.path, 'profiles.json')).writeAsStringSync(
        jsonEncode({
          'active': 'pribadi',
          'profiles': [
            {'name': 'pribadi', 'home': 'profiles/pribadi'},
            {'name': 'kerja', 'home': 'profiles/kerja'},
          ],
        }),
      );
      expect(
        DesktopDaemon.listProfiles(homeOverride: tempHome.path),
        ['kerja', 'pribadi'],
      );
    });

    test('registry korup → kosong (fail-closed, tidak throw)', () {
      File(p.join(tempHome.path, 'profiles.json'))
          .writeAsStringSync('{bukan json');
      expect(
        DesktopDaemon.listProfiles(homeOverride: tempHome.path),
        isEmpty,
      );
    });

    test('entry tanpa nama valid di-skip', () {
      File(p.join(tempHome.path, 'profiles.json')).writeAsStringSync(
        jsonEncode({
          'profiles': [
            {'name': 'OK-profil'},
            {'name': 'Bad Name'},
            {'nope': true},
            'bukan-map',
          ],
        }),
      );
      expect(
        DesktopDaemon.listProfiles(homeOverride: tempHome.path),
        ['OK-profil'],
      );
    });

    test('registry bukan objek → kosong', () {
      File(p.join(tempHome.path, 'profiles.json'))
          .writeAsStringSync(jsonEncode(['kerja']));
      expect(
        DesktopDaemon.listProfiles(homeOverride: tempHome.path),
        isEmpty,
      );
    });
  });
}
