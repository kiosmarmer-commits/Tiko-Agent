import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 6; i++) {
    if (File('${dir.path}/test/golden/skills_smoke.yaml').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  fail('root repo tidak ditemukan dari ${Directory.current.path}');
}

void main() {
  group('hub catalog kureasi (docs/106)', () {
    test('parse valid: >=20 entri, slug unik, source https', () {
      final entries =
          loadHubCatalog('${_findRepoRoot().path}/skills/hub_catalog.yaml');
      expect(entries.length, greaterThanOrEqualTo(20));
      final slugs = <String>{};
      for (final e in entries) {
        expect(slugs.add(e.slug), isTrue, reason: 'slug duplikat ${e.slug}');
        expect(e.source.startsWith('https://'), isTrue, reason: e.slug);
        expect(e.description, isNotEmpty, reason: e.slug);
        expect(e.category, isNotEmpty, reason: e.slug);
      }
    });

    test('filter query bekerja (slug/kategori/deskripsi)', () {
      final entries =
          loadHubCatalog('${_findRepoRoot().path}/skills/hub_catalog.yaml');
      expect(
        entries.where((e) => e.matches('keamanan')).isNotEmpty,
        isTrue,
      );
      expect(
        entries.where((e) => e.matches('pdf')).map((e) => e.slug),
        contains('pdf'),
      );
      expect(entries.where((e) => e.matches('')).length, entries.length);
    });

    test('katalog rusak → FormatException (fail-closed)', () {
      final tmp = Directory.systemTemp.createTempSync('hubcat');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final bad = File('${tmp.path}/bad.yaml')
        ..writeAsStringSync('- slug: X\n  name: n\n');
      expect(() => loadHubCatalog(bad.path), throwsFormatException);
      final dup = File('${tmp.path}/dup.yaml')
        ..writeAsStringSync(
          '- slug: alfa\n  name: n\n  category: c\n'
          '  source: https://a.example/x\n  description: d\n'
          '- slug: alfa\n  name: n\n  category: c\n'
          '  source: https://a.example/y\n  description: d\n',
        );
      expect(() => loadHubCatalog(dup.path), throwsFormatException);
      final http = File('${tmp.path}/http.yaml')
        ..writeAsStringSync(
          '- slug: alfa\n  name: n\n  category: c\n'
          '  source: http://a.example/x\n  description: d\n',
        );
      expect(() => loadHubCatalog(http.path), throwsFormatException);
    });
  });
}
