import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Concrete [SkillApi] backed by the live [TikoRuntime] state.
///
/// Closes the feedback loop end-to-end: `POST /v1/skills/<slug>/feedback` now
/// reaches [SkillRegistry.applyFeedback], which updates in-memory reliability
/// and writes through the durable [SkillMetricsLedger] sink. Metrics are
/// telemetry only — feedback never promotes a draft/trial skill.
class RuntimeSkillApi implements SkillApi {
  RuntimeSkillApi(this._rt);

  final TikoRuntime _rt;

  SkillRegistry get _skills => _rt.skills;

  Map<String, dynamic> _metricsJson(String slug) {
    final m = _rt.skillMetrics.of(slug);
    return {
      'uses': m?.uses ?? 0,
      'successes': m?.successes ?? 0,
      'positive': m?.positive ?? 0,
      'negative': m?.negative ?? 0,
      'last_used_at': m?.lastUsedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> _skillJson(Skill s) => {
        ...s.toJson(),
        'metrics': _metricsJson(s.slug),
      };

  @override
  Future<Map<String, dynamic>> listSkills(HttpRequest req) async => {
        'skills': [for (final s in _skills.all) _skillJson(s)],
      };

  @override
  Future<Map<String, dynamic>> getSkill(HttpRequest req, String slug) async {
    final s = _skills.get(slug);
    if (s == null) return {'error': 'skill not found: $slug'};
    return _skillJson(s);
  }

  @override
  Future<Map<String, dynamic>> getSkillHistory(
    HttpRequest req,
    String slug,
  ) async => {
        'slug': slug,
        'history': [
          for (final r in _rt.skillLedger.records)
            if (r.slug == slug) r.toJson(),
        ],
      };

  @override
  Future<Map<String, dynamic>> getSkillMetrics(
    HttpRequest req,
    String slug,
  ) async =>
      {'slug': slug, 'metrics': _metricsJson(slug)};

  @override
  Future<Map<String, dynamic>> recordFeedback(HttpRequest req, String slug) async {
    final s = _skills.get(slug);
    if (s == null) return {'error': 'skill not found: $slug'};
    if (s.status == SkillStatus.draft || s.status == SkillStatus.retired) {
      return {
        'error': 'skill $slug is ${s.status.name}; feedback applies to '
            'active skills only',
      };
    }
    Map<String, dynamic> body;
    try {
      final raw = await utf8.decoder.bind(req).join();
      body = raw.isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {'error': 'invalid JSON body'};
    }
    final positive = body['positive'];
    if (positive is! bool) {
      return {'error': "field 'positive' (bool) is required"};
    }
    _skills.applyFeedback(slug, positive: positive);
    // The registry tracks sink writes; awaiting them guarantees the durable
    // metrics ledger has absorbed this feedback before the response returns.
    await _skills.flushPendingSinks();
    return {
      'slug': slug,
      'recorded': true,
      'positive': positive,
      'metrics': _metricsJson(slug),
    };
  }

  @override
  Future<Map<String, dynamic>> recordSessionFeedback(
    HttpRequest req,
    String sessionId,
  ) async {
    Map<String, dynamic> body;
    try {
      final raw = await utf8.decoder.bind(req).join();
      body = raw.isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {'error': 'invalid JSON body'};
    }
    final positive = body['positive'];
    if (positive is! bool) {
      return {'error': "field 'positive' (bool) is required"};
    }
    final skills = await _rt.applyTurnFeedback(
      sessionId: sessionId,
      positive: positive,
      actor: 'api',
    );
    return {
      'session': sessionId,
      'recorded': true,
      'positive': positive,
      'skills': skills,
    };
  }

  @override
  Future<Map<String, dynamic>> evaluateSkill(HttpRequest req, String slug) async {
    try {
      final result = await _rt.evaluateSkill(slug, actor: 'api');
      return {'slug': slug, ...result.toJson()};
    } on ArgumentError {
      return {'error': 'skill not found: $slug'};
    }
  }

  @override
  Future<Map<String, dynamic>> approveSkill(HttpRequest req, String slug) async {
    try {
      final result = await _rt.approveSkill(slug, actor: 'api');
      return {'slug': slug, ...result.toJson()};
    } on ArgumentError {
      return {'error': 'skill not found: $slug'};
    }
  }

  @override
  Future<Map<String, dynamic>> rollbackSkill(HttpRequest req, String slug) async {
    try {
      final result = await _rt.rollbackSkill(slug, actor: 'api');
      return {'slug': slug, ...result.toJson()};
    } on ArgumentError {
      return {'error': 'skill not found: $slug'};
    }
  }

  @override
  Future<Map<String, dynamic>> updateSkillTools(
    HttpRequest req,
    String slug,
  ) async {
    final s = _skills.get(slug);
    if (s == null) return {'error': 'skill not found: $slug'};
    Map<String, dynamic> body;
    try {
      final raw = await utf8.decoder.bind(req).join();
      body = raw.isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {'error': 'invalid JSON body'};
    }
    final rawTools = body['tools'];
    if (rawTools is! List) {
      return {'error': "field 'tools' (list of strings) is required"};
    }
    final tools = <String>[];
    for (final t in rawTools) {
      final v = '$t'.trim();
      if (v.isEmpty) return {'error': 'tools must not contain empty entries'};
      if (!tools.contains(v)) tools.add(v);
    }
    if (tools.length > 64) {
      return {'error': 'tools max 64 entries'};
    }
    final prev = List<String>.from(s.tools);
    s.tools = tools;
    final persistError = await _persistToolsFrontmatter(s);
    if (persistError != null) {
      s.tools = prev;
      return {'error': persistError};
    }
    _rt.events.emit('skill.tools_updated', {
      'slug': slug,
      'tools': tools,
    });
    return {'slug': slug, 'tools': tools};
  }

  /// R4: tulis ulang baris `tools:` pada frontmatter SKILL.md secara atomik
  /// (tmp + rename) agar izin bertahan lintas restart. Skill tanpa path
  /// hanya berlaku in-memory (null = tidak ada yang dipersist).
  Future<String?> _persistToolsFrontmatter(Skill s) async {
    final path = s.path;
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists()) return 'SKILL.md tidak ditemukan: $path';
    final content = await file.readAsString();
    if (!content.startsWith('---')) {
      return 'SKILL.md tanpa frontmatter: $path';
    }
    final end = content.indexOf('\n---', 3);
    if (end < 0) return 'SKILL.md frontmatter tidak tertutup: $path';
    final fm = content.substring(0, end);
    final rest = content.substring(end);
    final toolsValue = s.tools.isEmpty
        ? '[]'
        : '[${s.tools.map((t) => "'$t'").join(', ')}]';
    final lines = fm.split('\n');
    final toolsLine = 'tools: $toolsValue';
    var replaced = false;
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trim().startsWith('tools:')) {
        lines[i] = toolsLine;
        replaced = true;
        break;
      }
    }
    if (!replaced) lines.insert(lines.length, toolsLine);
    final updated = lines.join('\n') + rest;
    try {
      final tmp = File('$path.tmp');
      await tmp.writeAsString(updated);
      await tmp.rename(path);
    } catch (e) {
      return 'gagal menulis SKILL.md: $e';
    }
    return null;
  }
}
