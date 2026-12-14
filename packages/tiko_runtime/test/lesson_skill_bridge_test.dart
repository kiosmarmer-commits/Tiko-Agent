// docs/77 — test jembatan "Lessons → Skills" (LessonSkillBridge).
//
// Semua skenario deterministik (tmp dir + now injeksi) tanpa LLM:
// distilasi buat SKILL.md + register draft, dedup, cap, filter
// reinforcement, dan fail-closed frontmatter tidak valid.
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Lesson _lesson(
  String id, {
  int reinforced = 2,
  bool success = true,
  String trigger = 'deploy gagal',
  String insight = 'cek versi SDK sebelum build',
  String action = 'jalankan flutter analyze dulu',
}) {
  return Lesson(
    id: id,
    trigger: trigger,
    insight: insight,
    action: action,
    createdAt: DateTime.utc(2026, 12, 1, 8),
    timesReinforced: reinforced,
    sourceSession: 'sess-1',
    isSuccessful: success,
  );
}

void main() {
  late Directory tmp;
  late String skillsRoot;
  late SkillRegistry registry;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('lesson-skills-test');
    skillsRoot = p.join(tmp.path, 'skills');
    registry = SkillRegistry();
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  LessonSkillBridge bridge({int cap = 25}) => LessonSkillBridge(
        skillsRoot: skillsRoot,
        skills: registry,
        maxLessonSkills: cap,
      );

  test('distill membuat SKILL.md, register draft, dan valid via parser',
      () async {
    final result = await bridge().distill(
      lessons: [_lesson('l1', reinforced: 1)],
      now: DateTime.utc(2026, 12, 2),
    );

    expect(result.distilled, ['lesson-l1']);
    expect(result.findings, isEmpty);
    final file = File(p.join(skillsRoot, 'lesson-l1', 'SKILL.md'));
    expect(file.existsSync(), isTrue);

    final skill = registry.get('lesson-l1');
    expect(skill, isNotNull);
    expect(skill!.status, SkillStatus.draft);
    expect(skill.name, contains('Lesson'));
    expect(SkillValidator.validate(skill), isNull);

    final roundtrip = SkillParser.parse(
      await file.readAsString(),
      slug: 'lesson-l1',
      path: file.path,
    );
    expect(roundtrip, isNotNull);
    expect(roundtrip!.name, skill.name);
    expect(roundtrip.triggers, isNotEmpty);
  });

  test('filter minReinforce melewatkan lesson yang jarang diperkuat',
      () async {
    final result = await bridge().distill(
      minReinforce: 2,
      lessons: [_lesson('l1', reinforced: 0), _lesson('l2', reinforced: 3)],
    );
    expect(result.distilled, ['lesson-l2']);
    expect(result.skipped.single, contains('l1'));
  });

  test('dedup: lesson yang sama tidak didistilasi dua kali', () async {
    final bridgeOne = bridge();
    await bridgeOne.distill(lessons: [_lesson('l1')]);
    final second = await bridgeOne.distill(
      lessons: [_lesson('l1', reinforced: 5)],
    );
    expect(second.distilled, isEmpty);
    expect(second.skipped.single, contains('sudah didistilasi'));
    expect(
      Directory(p.join(skillsRoot, 'lesson-l1')).existsSync(),
      isTrue,
    );
  });

  test('cap maxLessonSkills menghentikan distilasi berikutnya', () async {
    final b = bridge(cap: 1);
    await b.distill(lessons: [_lesson('l1')]);
    final result = await b.distill(lessons: [_lesson('l2')]);
    expect(result.distilled, isEmpty);
    expect(result.findings.single, contains('cap'));
  });

  test('onlyIds memaksa distilasi meski reinforcement di bawah ambang',
      () async {
    final result = await bridge().distill(
      minReinforce: 5,
      onlyIds: ['l9'],
      lessons: [_lesson('l9', reinforced: 0)],
    );
    expect(result.distilled, ['lesson-l9']);
  });

  test('lessonSlug stabil dan aman untuk id aneh', () {
    expect(LessonSkillBridge.lessonSlug('l12'), 'lesson-l12');
    expect(LessonSkillBridge.lessonSlug('L 12/a'), 'lesson-l-12-a');
    expect(
      LessonSkillBridge.lessonSlug('!!!'),
      matches(RegExp(r'^lesson-[a-z0-9]{8}$')),
    );
  });

  test('lesson korektif tetap terdistilasi (deskripsi diberi awalan Hindari)',
      () async {
    await bridge().distill(
      lessons: [_lesson('l1', success: false)],
    );
    final skill = registry.get('lesson-l1')!;
    expect(skill.description, startsWith('Hindari:'));
  });
}
