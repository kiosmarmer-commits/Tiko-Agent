import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Cari direktori skills/ repo (dari cwd atau induknya — `dart test`
/// bisa dijalankan dari root repo atau root package).
Directory _findSkillsDir() {
  var dir = Directory.current;
  for (var i = 0; i < 6; i++) {
    final candidate = Directory('${dir.path}/skills');
    if (candidate.existsSync() &&
        File('${candidate.path}/agent-ops/SKILL.md').existsSync()) {
      return candidate;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  fail('direktori skills/ tidak ditemukan dari ${Directory.current.path}');
}

void main() {
  final skillsDir = _findSkillsDir();

  group('workspace skills pack (docs/105)', () {
    final slugs = skillsDir
        .listSync()
        .whereType<Directory>()
        .map((d) => d.path.split(Platform.pathSeparator).last)
        .toList()
      ..sort();

    test('14 skill prosedural baru tersedia', () {
      const expected = [
        'brainstorming',
        'executing-plans',
        'finishing-a-development-branch',
        'planning-with-files',
        'pr-review',
        'receiving-code-review',
        'requesting-code-review',
        'session-handoff',
        'systematic-debugging',
        'test-driven-development',
        'using-git-worktrees',
        'verification-before-completion',
        'what-could-break',
        'writing-plans',
      ];
      for (final slug in expected) {
        expect(slugs, contains(slug), reason: 'skill $slug harus ada');
      }
    });

    test('semua SKILL.md parse valid dan lolos SkillValidator', () {
      final failures = <String>[];
      for (final slug in slugs) {
        final file = File('${skillsDir.path}/$slug/SKILL.md');
        if (!file.existsSync()) {
          failures.add('$slug: SKILL.md hilang');
          continue;
        }
        final skill = SkillParser.parse(file.readAsStringSync(), slug: slug);
        if (skill == null) {
          failures.add('$slug: parse gagal');
          continue;
        }
        final err = SkillValidator.validate(skill);
        if (err != null) failures.add('$slug: $err');
        expect(skill.slug, slug, reason: 'slug frontmatter = nama folder');
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });

    test('semua skill baru status draft (lifecycle: promosi via golden)',
        () {
      const newSlugs = [
        'brainstorming',
        'executing-plans',
        'finishing-a-development-branch',
        'planning-with-files',
        'pr-review',
        'receiving-code-review',
        'requesting-code-review',
        'session-handoff',
        'systematic-debugging',
        'test-driven-development',
        'using-git-worktrees',
        'verification-before-completion',
        'what-could-break',
        'writing-plans',
      ];
      for (final slug in newSlugs) {
        final skill = SkillParser.parse(
          File('${skillsDir.path}/$slug/SKILL.md').readAsStringSync(),
          slug: slug,
        );
        expect(skill, isNotNull);
        expect(skill!.status, SkillStatus.draft, reason: slug);
        expect(skill.version, 1, reason: slug);
        expect(skill.triggers, isNotEmpty, reason: slug);
      }
    });

    test('registry memuat seluruh skills/ dan match trigger bekerja',
        () async {
      final registry = SkillRegistry();
      final loaded = await registry.loadFromDirectory(skillsDir.path);
      expect(loaded, slugs.length);
      final hit = registry.match('jalankan debugging root cause ini');
      expect(hit.map((s) => s.slug), contains('systematic-debugging'));
    });
  });
}
