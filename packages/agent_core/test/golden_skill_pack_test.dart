import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Cari root repo (berisi test/golden/skills_smoke.yaml) dari cwd ke atas.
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
  fail('root repo (test/golden/) tidak ditemukan dari '
      '${Directory.current.path}');
}

void main() {
  final goldenDir = '${_findRepoRoot().path}/test/golden';
  const newSkillSlugs = [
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
    'verification-before-completion',
    'what-could-break',
    'writing-plans',
    'using-git-worktrees',
  ];

  group('golden YAML skill pack (docs/106)', () {
    test('14 file golden ada dan parse valid (1..500 task, id unik)', () {
      for (final slug in newSkillSlugs) {
        final tasks = loadGoldenYaml('$goldenDir/$slug.yaml');
        expect(tasks, isNotEmpty, reason: slug);
        expect(tasks.length <= 500, isTrue, reason: slug);
        final ids = <String>{};
        for (final t in tasks) {
          expect(ids.add(t.id), isTrue, reason: '$slug: id duplikat');
          expect(t.input.trim(), isNotEmpty, reason: slug);
        }
      }
    });

    test('task golden berbasis perilaku (input memuat trigger skill)', () {
      for (final slug in newSkillSlugs) {
        final skill = SkillParser.parse(
          File('${_findRepoRoot().path}/skills/$slug/SKILL.md')
              .readAsStringSync(),
          slug: slug,
        );
        expect(skill, isNotNull);
        final tasks = loadGoldenYaml('$goldenDir/$slug.yaml');
        final lowered =
            tasks.map((t) => t.input.toLowerCase()).join('\n');
        final firstTrigger = skill!.triggers.first.toLowerCase();
        expect(lowered.contains(firstTrigger), isTrue,
            reason: '$slug: input golden harus memuat trigger '
                '"$firstTrigger" agar body skill ter-inject di loop evaluasi');
      }
    });

    test('kriteria jawaban ada (answer_contains atau answer_regex)', () {
      for (final slug in newSkillSlugs) {
        final tasks = loadGoldenYaml('$goldenDir/$slug.yaml');
        for (final t in tasks) {
          expect(
            t.answerContains.isNotEmpty || t.answerRegex != null,
            isTrue,
            reason: '$slug/${t.id}: tanpa kriteria jawaban',
          );
        }
      }
    });
  });
}
