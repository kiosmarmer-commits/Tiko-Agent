import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as path;

import 'reflection_loop.dart';

/// docs/77 — jembatan "Lessons → Skills".
///
/// Melengkapi loop refleksi ([ReflectionEngine]): lesson yang cukup sering
/// diperkuat (`timesReinforced >= minReinforce`) didistilasi menjadi draft
/// skill di `skillsRoot/lesson-<id>/SKILL.md` sehingga bisa melewati gate
/// existing (`evaluateSkill` → `approveSkill`) dan dipakai ulang lintas
/// sesi — bukan hanya diinjeksi ke prompt.
///
/// Prinsip (konsisten docs/69–76):
/// - **Deterministik, tanpa LLM** — body skill ditemplate dari field lesson
///   (trigger/insight/action/tools), murah dan teruji.
/// - **Fail-closed & opt-in** — host menyalakan via `agent.lesson_skills`;
///   kegagalan satu lesson tidak pernah menggagalkan yang lain.
/// - **Human-in-the-loop** — hasil selalu `SkillStatus.draft`; aktivasi
///   tetap wajib lewat SkillPromotionGate + approval ledger.
class LessonSkillBridge {
  LessonSkillBridge({
    required this.skillsRoot,
    required this.skills,
    this.maxLessonSkills = 25,
  });

  /// Direktori skill runtime (sama dengan `skillsRoot` runtime) agar skill
  /// hasil distilasi ikut dimuat ulang otomatis saat restart
  /// (`SkillRegistry.loadFromDirectory`).
  final String skillsRoot;
  final SkillRegistry skills;

  /// Batas jumlah skill `lesson-*` (anti-nestle growth tanpa batas).
  final int maxLessonSkills;

  /// Distilasi lesson menjadi draft skill.
  ///
  /// [minReinforce] filter: hanya lesson dengan `timesReinforced >= nilai`
  /// (default 1 = pola berulang minimal dua kali). [onlyIds] memaksa
  /// distilasi lesson tertentu (abaikan filter reinforcement). [now]
  /// diinjeksi untuk pengujian deterministik.
  Future<LessonDistillResult> distill({
    int minReinforce = 1,
    List<String>? onlyIds,
    List<Lesson>? lessons,
    DateTime? now,
  }) async {
    final at = (now ?? DateTime.now()).toUtc();
    final all = lessons ?? const <Lesson>[];
    final existingLessonSlugs =
        skills.all.where((s) => s.slug.startsWith('lesson-')).length;
    final distilled = <String>[];
    final skipped = <String>[];
    final findings = <String>[];

    for (final lesson in all) {
      if (existingLessonSlugs + distilled.length >= maxLessonSkills) {
        findings.add('cap $maxLessonSkills skill lesson tercapai — '
            'sisa lesson dilewati');
        break;
      }
      final forced = onlyIds != null && onlyIds.contains(lesson.id);
      if (!forced && lesson.timesReinforced < minReinforce) {
        skipped.add('${lesson.id} (diperkuat ${lesson.timesReinforced}x '
            '< $minReinforce)');
        continue;
      }
      final slug = lessonSlug(lesson.id);
      if (skills.get(slug) != null) {
        skipped.add('${lesson.id} sudah didistilasi → $slug');
        continue;
      }
      final content = _skillMarkdown(lesson, at);
      final dir = Directory(path.join(skillsRoot, slug));
      try {
        await dir.create(recursive: true);
        final file = File(path.join(dir.path, 'SKILL.md'));
        await file.writeAsString(content, flush: true);
        final parsed = SkillParser.parse(content, slug: slug, path: file.path);
        final error = parsed == null
            ? 'frontmatter SKILL.md tidak valid'
            : SkillValidator.validate(parsed);
        if (error != null) {
          findings.add('${lesson.id}: $error');
          await file.delete();
          continue;
        }
        skills.register(parsed!);
        distilled.add(slug);
      } catch (e) {
        findings.add('${lesson.id}: gagal menulis skill — $e');
      }
    }
    return LessonDistillResult(
      distilled: distilled,
      skipped: skipped,
      findings: findings,
      considered: all.length,
    );
  }

  /// Slug stabil dari id lesson (id lesson bertahan di lessons.json).
  static String lessonSlug(String lessonId) {
    final clean = lessonId
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return 'lesson-${clean.isEmpty ? _hash8(lessonId) : clean}';
  }

  static String _skillMarkdown(Lesson lesson, DateTime at) {
    final name = _oneLine(lesson.trigger.isEmpty ? 'Pelajaran' : lesson.trigger,
        48);
    final description = _oneLine(
      '${lesson.isSuccessful ? '' : 'Hindari: '}'
      '${lesson.insight} → ${lesson.action}',
      160,
    );
    final triggers = _triggers(lesson.trigger);
    final buf = StringBuffer()
      ..writeln('---')
      ..writeln("name: 'Lesson: $name'")
      ..writeln("description: '$description'")
      ..writeln('triggers: [${triggers.join(', ')}]')
      ..writeln('---')
      ..writeln()
      ..writeln('# Lesson ${lesson.id}')
      ..writeln()
      ..writeln('Didistilasi otomatis dari loop refleksi (docs/77); status')
      ..writeln('draft — aktivasi wajib lewat gate evaluate/approve.')
      ..writeln()
      ..writeln('- **Sumber**: sesi `${lesson.sourceSession ?? '-'}`'
          ' (${lesson.createdAt.toUtc().toIso8601String()}),'
          ' diperkuat ${1 + lesson.timesReinforced}x')
      ..writeln('- **Jenis**: '
          '${lesson.isSuccessful ? 'pola berhasil' : 'korektif (hindari)'}')
      ..writeln()
      ..writeln('## Pemicu')
      ..writeln()
      ..writeln(lesson.trigger.isEmpty ? '(tanpa pemicu)' : lesson.trigger)
      ..writeln()
      ..writeln('## Insight')
      ..writeln()
      ..writeln(lesson.insight.isEmpty ? '(tanpa insight)' : lesson.insight)
      ..writeln()
      ..writeln('## Aksi')
      ..writeln()
      ..writeln(lesson.action.isEmpty ? '(tanpa aksi)' : lesson.action)
      ..writeln();
    return buf.toString();
  }

  /// 1-3 kata kunci pemicu (huruf, >= 4 char) untuk frontmatter triggers.
  static List<String> _triggers(String text) {
    final words = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 4)
        .toSet()
        .take(3)
        .toList();
    return words.isEmpty ? const ['lesson'] : words;
  }

  static String _oneLine(String text, int max) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final clipped = flat.length <= max ? flat : flat.substring(0, max);
    return clipped.replaceAll("'", '');
  }
}

String _hash8(String input) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(input)) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

class LessonDistillResult {
  const LessonDistillResult({
    required this.distilled,
    required this.skipped,
    required this.findings,
    required this.considered,
  });

  final List<String> distilled;
  final List<String> skipped;
  final List<String> findings;
  final int considered;

  Map<String, dynamic> toJson() => {
        'ok': findings.isEmpty,
        'distilled': distilled,
        'skipped': skipped,
        'findings': findings,
        'considered': considered,
      };
}
