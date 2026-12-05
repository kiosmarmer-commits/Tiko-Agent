/// Fase 50 — distilasi/transfer skill antar-agent (SkillWeaver-style).
///
/// Gap audit 2026-12: `skill_share.dart` (D5) sudah bisa export/import
/// paket skill antar-instance secara manual, tapi belum ada mekanisme
/// **distilasi**: mengambil skill dari agent kuat (serta metrik empiisnya)
/// dan memadatkannya menjadi skill draft yang ringan untuk agent/target
/// dengan kapasitas lebih kecil (SkillWeaver: API hasil distilasi agent
/// kuat meningkatkan agent lemah hingga 54% di WebArena).
///
/// Dua mode distilasi:
/// - **LLM (opsional)** — turn ter-inject meringkas body menjadi prosedur
///   imperatif ringkas; gagal/non-valid → fallback heuristik.
/// - **Heuristik (deterministik)** — buang blok kode berlebih, baris
///   naratif panjang, dan contoh; sisakan langkah imperatif + heading,
///   dengan cap panjang. Selalu tersedia (tanpa LLM).
///
/// Kontrak fail-closed (warisan skill_share):
/// - Hasil distilasi SELALU berstatus `draft` — aktivasi tetap harus lewat
///   gerbang [SkillPromotionGate] (scan + golden).
/// - SkillValidator.validate wajib lulus; slug hasil diberi prefix
///   `distilled-` agar tidak menabrak skill sumber.
/// - Never-raises: kegagalan apa pun → laporan `ok: false`.
library;

import 'skill_share.dart';
import 'skills.dart';

/// Turn LLM opsional: menerima prompt, mengembalikan ringkasan prosedur.
typedef CondenseTurn = Future<String?> Function(String prompt);

/// Laporan hasil distilasi.
class SkillDistillResult {
  const SkillDistillResult({required this.ok, this.skill, this.error});

  final bool ok;

  /// Kandidat skill draft bila sukses.
  final Skill? skill;
  final String? error;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        if (skill != null)
          'skill': {
            'slug': skill!.slug,
            'name': skill!.name,
            'version': skill!.version,
            'status': skill!.status.name,
            'body_chars': skill!.body.length,
          },
        if (error != null) 'error': error,
      };
}

/// Distiller skill: SkillPackage (dari skill_share) → skill draft ringan.
class SkillDistiller {
  SkillDistiller({this.maxBodyChars = 2400, this.maxLines = 60})
  : assert(maxBodyChars >= 200 && maxBodyChars <= 20000),
        assert(maxLines >= 10 && maxLines <= 500);

  /// Batas panjang body hasil distilasi.
  final int maxBodyChars;

  /// Batas jumlah baris yang dipertahankan heuristik.
  final int maxLines;

  static final RegExp _imperativeLine = RegExp(
    r'^\s*(?:[-*•]|\d+[.)])\s+',
  );
  static final RegExp _headingLine = RegExp(r'^#{1,6}\s+\S');
  static final RegExp _fenceLine = RegExp(r'^\s*```');

  /// Distilasi paket skill sumber menjadi skill draft untuk [targetProfile].
  Future<SkillDistillResult> distill({
    required SkillPackage source,
    String targetProfile = 'default',
    CondenseTurn? llmTurn,
  }) async {
    if (source.body.trim().isEmpty) {
      return const SkillDistillResult(
        ok: false,
        error: 'body skill sumber kosong',
      );
    }
    String body;
    if (llmTurn != null) {
      try {
        final raw = await llmTurn(_condensePrompt(source, targetProfile));
        final cleaned = _cleanLlmBody(raw);
        if (cleaned != null && _isValidBody(cleaned)) {
          body = cleaned;
        } else {
          body = heuristicBody(source.body);
        }
      } catch (_) {
        body = heuristicBody(source.body);
      }
    } else {
      body = heuristicBody(source.body);
    }
    final metrics = source.metrics;
    final provenance = StringBuffer()
      ..writeln('> Didistilasi dari skill `${source.slug}` (v${source.version}'
          '${metrics == null ? '' : ', uses=${metrics.uses}, '
              'successes=${metrics.successes}'}) untuk profil target '
          '\'$targetProfile\'.')
      ..writeln('> Status draft: wajib lolos gerbang evaluasi sebelum aktif.');
    final fullBody = '${provenance.toString()}\n$body'.trim();

    final slug = _distilledSlug(source.slug);
    final skill = Skill(
      slug: slug,
      name: '${source.name} (distilasi)',
      description: _distilledDescription(source),
      body: fullBody,
      triggers: source.triggers,
      tools: source.tools,
      version: 1,
      status: SkillStatus.draft,
    );
    final err = SkillValidator.validate(skill);
    if (err != null) {
      return SkillDistillResult(
        ok: false,
        error: 'hasil distilasi gagal validasi: $err',
      );
    }
    return SkillDistillResult(ok: true, skill: skill);
  }

  /// Distilasi heuristik deterministik: heading + baris imperatif, buang
  /// blok kode setelah yang pertama, cap baris & karakter.
  String heuristicBody(String rawBody) {
    final lines = rawBody.split('\n');
    final out = <String>[];
    var fenceOpen = false;
    var codeBlocks = 0;
    for (final line in lines) {
      if (_fenceLine.hasMatch(line)) {
        if (!fenceOpen) {
          codeBlocks++;
          fenceOpen = true;
          if (codeBlocks > 1) out.add('```');
          continue;
        }
        fenceOpen = false;
        if (codeBlocks > 1) out.add('```');
        continue;
      }
      if (fenceOpen) {
        if (codeBlocks <= 1) out.add(line);
        continue;
      }
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        if (out.isNotEmpty && out.last.trim().isNotEmpty) out.add('');
        continue;
      }
      final keep = _headingLine.hasMatch(line) ||
          _imperativeLine.hasMatch(line) ||
          out.isEmpty;
      if (!keep) continue;
      out.add(trimmed.length > 200 ? '${trimmed.substring(0, 200)}…' : trimmed);
      if (out.length >= maxLines) break;
    }
    var body = out.join('\n').trim();
    while (body.contains('\n\n\n')) {
      body = body.replaceAll('\n\n\n', '\n\n');
    }
    if (body.length > maxBodyChars) {
      body = '${body.substring(0, maxBodyChars)}…';
    }
    if (body.isEmpty) {
      body = rawBody.length > maxBodyChars
          ? rawBody.substring(0, maxBodyChars)
          : rawBody;
    }
    return body;
  }

  String _condensePrompt(SkillPackage source, String targetProfile) {
    final body = source.body.length > 6000
        ? '${source.body.substring(0, 6000)}…'
        : source.body;
    return '''
Kamu adalah SKILL DISTILLER. Tugas: meringkas skill berikut menjadi prosedur
imperatif ringkas (maks 200 kata) untuk agent dengan kapasitas lebih kecil
(profil target: $targetProfile). Pertahankan HANYA langkah langkah yang
penting, urutan eksekusi, dan batasan keamanan. Buang contoh panjang,
transkrip, dan detail non-esensial. Balas HANYA isi markdown skill — tanpa
pembuka/penutup.

Skill sumber (${source.slug} v${source.version}):
$body''';
  }

  String? _cleanLlmBody(String? raw) {
    var text = (raw ?? '').trim();
    final fence = RegExp(r'```(?:markdown)?\s*(.*?)```', dotAll: true);
    final m = fence.firstMatch(text);
    if (m != null) text = m.group(1)!.trim();
    if (text.isEmpty) return null;
    if (text.length > maxBodyChars) {
      text = text.substring(0, maxBodyChars);
    }
    return text;
  }

  bool _isValidBody(String body) {
    if (body.trim().length < 40) return false;
    if (body.toLowerCase().contains('skill sumber (')) return false;
    return true;
  }

  String _distilledSlug(String sourceSlug) {
    var base = sourceSlug.toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]'), '-');
    if (base.startsWith('-')) base = base.substring(1);
    if (base.endsWith('-')) base = base.substring(0, base.length - 1);
    final prefixed = 'distilled-$base';
    return prefixed.length > 64 ? prefixed.substring(0, 64) : prefixed;
  }

  String _distilledDescription(SkillPackage source) {
    final desc = source.description.trim();
    const suffix = ' (distilasi; draft, wajib gerbang evaluasi)';
    final maxLen = 300 - suffix.length;
    final base = desc.length > maxLen ? desc.substring(0, maxLen) : desc;
    return '$base$suffix';
  }
}
