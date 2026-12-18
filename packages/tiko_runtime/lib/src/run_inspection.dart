import 'dart:async';

import 'package:agent_core/agent_core.dart' show ToolCallTrace;
import 'package:agent_memory/agent_memory.dart';
import 'package:agent_tools/agent_tools.dart' show ErrorMemoryMatch;

/// Model & inspector hasil run agent (GUI-P2-04, F3): hasil turn, rekaman
/// run live/terkini, post-mortem verify_project, dan cek doctor. Dipisah
/// dari tiko_runtime.dart (fase 1 strangler) — tanpa perilaku baru,
/// TikoRuntime tetap satu-satunya composition root.

enum CheckStatus { ok, warn, fail }

/// Result of one agent turn. Callers that schedule or queue work must inspect
/// [success] and retry failures instead of acknowledging any returned string.
class ChatRunResult {
  const ChatRunResult({
    required this.text,
    required this.success,
    this.retryable = false,
    this.tokensUsed = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.toolCallCount = 0,
    this.toolCallTraces = const [],
    this.skillsUsed = const [],
    this.model = '',
    this.contextPressureTokens,
    this.taskMode = '',
  });
  final String text;
  final bool success;
  final bool retryable;

  /// Real token usage reported by providers during the turn.
  final int tokensUsed;

  /// S20-C: rincian prompt tokens dari provider (0 bila tidak dilaporkan).
  final int promptTokens;

  /// S20-C: rincian completion tokens dari provider (0 bila tidak
  /// dilaporkan).
  final int completionTokens;

  /// Number of tool adapters that actually ran in the turn.
  final int toolCallCount;

  /// Per-call traces (sanitized args, error status, duration) of the turn.
  final List<ToolCallTrace> toolCallTraces;

  /// Slugs of skills whose use was recorded during the turn. Hosts route
  /// user feedback 👍/👎 back to these via SkillRegistry.applyFeedback.
  final List<String> skillsUsed;

  /// Hermes fase-7: model terpilih router untuk turn ini (kosong bila tak
  /// diketahui) — dipakai untuk estimasi biaya usage.
  final String model;

  /// Hermes fase-9 usage anchor (C5): tekanan konteks BER-ANCHORING (usage
  /// nyata + delta) pass preflight terakhir turn ini; null bila tidak pernah
  /// anchored (anchor basah/absen) — host menampilkan heuristik saja.
  final int? contextPressureTokens;

  /// Fase 31 (audit §7.2): mode tugas hasil classifier heuristik
  /// (fast/tool/plan/deepReasoning/research/coding/knowledge) — advisory
  /// telemetry, tidak mengubah jalur eksekusi. Kosong bila tidak
  /// diklasifikasi (perintah internal / classifier off).
  final String taskMode;

  /// Salinan hasil dengan teks final terganti (dipakai CRITIC gate Fase 46:
  /// anotasi disclosure pada jawaban tanpa mengubah kontrak turn lainnya).
  ChatRunResult withText(String nextText) => ChatRunResult(
    text: nextText,
    success: success,
    retryable: retryable,
    tokensUsed: tokensUsed,
    promptTokens: promptTokens,
    completionTokens: completionTokens,
    toolCallCount: toolCallCount,
    toolCallTraces: toolCallTraces,
    skillsUsed: skillsUsed,
    model: model,
    contextPressureTokens: contextPressureTokens,
    taskMode: taskMode,
  );

  /// Salinan hasil dengan [taskMode] terisi (dipakai chatWithStatus setelah
  /// klasifikasi, tanpa mengubah kontrak konstruktor const yang lama).
  ChatRunResult withTaskMode(String mode) => ChatRunResult(
    text: text,
    success: success,
    retryable: retryable,
    tokensUsed: tokensUsed,
    promptTokens: promptTokens,
    completionTokens: completionTokens,
    toolCallCount: toolCallCount,
    toolCallTraces: toolCallTraces,
    skillsUsed: skillsUsed,
    model: model,
    contextPressureTokens: contextPressureTokens,
    taskMode: mode,
  );

  Map<String, dynamic> toJson() => {
    'text': text,
    'success': success,
    'retryable': retryable,
    'tokens_used': tokensUsed,
    if (promptTokens > 0) 'prompt_tokens': promptTokens,
    if (completionTokens > 0) 'completion_tokens': completionTokens,
    'tool_call_count': toolCallCount,
    'skills_used': skillsUsed,
    if (contextPressureTokens != null)
      'context_pressure_tokens': contextPressureTokens,
    if (taskMode.isNotEmpty) 'task_mode': taskMode,
  };
}

/// One recorded tool step inside an inspected run (Run-inspector).
class RunStep {
  const RunStep({
    required this.tool,
    required this.verdict,
    required this.isError,
    required this.durationMs,
    required this.at,
    this.outputTail,
  });
  final String tool;
  final String verdict;
  final bool isError;
  final int durationMs;
  final String at;

  /// docs/115: ekor output tersanitasi (maks 400 char terakhir) — null
  /// bila hasil kosong. Read-only telemetry, tidak memengaruhi turn.
  final String? outputTail;

  Map<String, dynamic> toJson() => {
    'tool': tool,
    'verdict': verdict,
    'is_error': isError,
    'duration_ms': durationMs,
    'at': at,
    if (outputTail != null) 'output_tail': outputTail,
  };
}

/// Live/recent record of one agent turn (Run-inspector). Runs are kept in a
/// bounded in-memory ring — nothing here is a security decision; every field
/// is sanitized by the caller (same [SecuritySanitizer] used for chat).
class InspectedRun {
  InspectedRun({
    required this.id,
    required this.session,
    required this.channel,
    required this.input,
  }) : startedAt = DateTime.now().toUtc().toIso8601String(),
       subagent = session.contains('/sub/'),
       parent = session.contains('/sub/')
           ? session.substring(0, session.indexOf('/sub/'))
           : null;
  final String id;
  final String session;
  final String channel;
  final String input;
  final bool subagent;
  final String? parent;
  final String startedAt;
  String state = 'running';
  DateTime? endedAt;
  int? durationMs;
  bool? success;
  int tokensUsed = 0;
  int toolCalls = 0;
  String? answer;
  String? error;
  final List<RunStep> steps = [];

  Map<String, dynamic> toJson({bool includeSteps = true}) {
    return {
      'id': id,
      'session': session,
      'channel': channel,
      'subagent': subagent,
      'parent': parent,
      'input': input,
      'state': state,
      'started_at': startedAt,
      'ended_at': endedAt?.toIso8601String(),
      'duration_ms': durationMs,
      'success': success,
      'tokens_used': tokensUsed,
      'tool_calls': toolCalls,
      'answer': answer,
      'error': error,
      'steps': includeSteps
          ? steps.map((s) => s.toJson()).toList()
          : <Map<String, dynamic>>[],
    };
  }
}

/// Live turn registry backing the Run-inspector (GUI-P2-04). Purely
/// observational: begin/record/finish are called around each turn, never
/// influence the turn itself. Bounded memory: recent run ring + step cap.
class TurnInspector {
  static const int _maxRuns = 50;
  static const int _maxStepsPerRun = 100;
  final List<InspectedRun> _runs = [];
  int _seq = 0;

  InspectedRun begin({
    required String session,
    required String channel,
    required String input,
  }) {
    final entry = InspectedRun(
      id: 'run-${DateTime.now().microsecondsSinceEpoch}-${++_seq}',
      session: session,
      channel: channel,
      input: input,
    );
    _runs.add(entry);
    while (_runs.length > _maxRuns) {
      _runs.removeAt(0);
    }
    return entry;
  }

  /// Live tool step; matches by run id (unique per entry, even when several
  /// same-session runs nest via internal commands).
  void recordTool(
    String runId, {
    required String tool,
    required String verdict,
    required bool isError,
    required int durationMs,
    String? outputTail,
  }) {
    final entry = _entry(runId);
    if (entry == null || entry.steps.length >= _maxStepsPerRun) return;
    entry.steps.add(
      RunStep(
        tool: tool,
        verdict: verdict,
        isError: isError,
        durationMs: durationMs,
        at: DateTime.now().toUtc().toIso8601String(),
        outputTail: outputTail,
      ),
    );
  }

  void finish(
    String runId, {
    required bool success,
    required int tokensUsed,
    required int toolCalls,
    String? answer,
  }) {
    final entry = _entry(runId);
    if (entry == null || entry.state != 'running') return;
    entry
      ..state = 'done'
      ..endedAt = DateTime.now().toUtc()
      ..success = success
      ..tokensUsed = tokensUsed
      ..toolCalls = toolCalls
      ..answer = answer
      ..durationMs = entry.endedAt!
          .difference(DateTime.parse(entry.startedAt))
          .inMilliseconds;
  }

  void fail(String runId, {required String error}) {
    final entry = _entry(runId);
    if (entry == null || entry.state != 'running') return;
    entry
      ..state = 'error'
      ..endedAt = DateTime.now().toUtc()
      ..success = false
      ..error = error
      ..durationMs = entry.endedAt!
          .difference(DateTime.parse(entry.startedAt))
          .inMilliseconds;
  }

  InspectedRun? _entry(String runId) {
    for (var i = _runs.length - 1; i >= 0; i--) {
      if (_runs[i].id == runId) return _runs[i];
    }
    return null;
  }

  /// `{active: [...running], recent: [...done/error newest first],
  /// truncated}` — [maxRuns] caps each list.
  Map<String, dynamic> snapshot({int maxRuns = 40}) {
    final cap = maxRuns.clamp(1, _maxRuns);
    final active = <Map<String, dynamic>>[];
    final recent = <Map<String, dynamic>>[];
    for (final run in _runs.reversed) {
      if (run.state == 'running') {
        if (active.length < cap) active.add(run.toJson());
      } else if (recent.length < cap) {
        recent.add(run.toJson());
      }
    }
    return {
      'active': active,
      'recent': recent,
      'truncated': _runs.length >= _maxRuns,
    };
  }

  /// F3 — ringkasan run terakhir untuk tool `log_probe` (aksi runs).
  String summary({int maxRuns = 20}) {
    final out = <String>[];
    for (final run in _runs.reversed) {
      if (out.length >= maxRuns) break;
      final sb = StringBuffer('[${run.state}] ${run.id} ${run.session}');
      if (run.success != null) sb.write(' success=${run.success}');
      sb.write(' tools=${run.toolCalls} tokens=${run.tokensUsed}');
      final input = run.input.replaceAll('\n', ' ');
      sb.write(' :: ${input.length > 80 ? input.substring(0, 80) : input}');
      out.add(sb.toString());
    }
    return out.join('\n');
  }
}

/// F3 (docs/15 §4) — format blok recall error untuk ContextBuilder:
/// maks [k] kecocokan dari ErrorMemoryStore agar konteks tetap ringkas.
String? formatErrorRecall(List<ErrorMemoryMatch> matches) {
  if (matches.isEmpty) return null;
  final lines = <String>[];
  for (final m in matches) {
    final cause = recallCut(m.entry.cause, 160);
    final fix = recallCut(m.entry.fix, 160);
    final pct = (m.similarity * 100).round().clamp(0, 100);
    lines.add(
      '- (mirip $pct%, ${m.entry.hits}x) penyebab: $cause '
      '| perbaikan yang pernah berhasil: $fix',
    );
  }
  return '[RECALL ERROR INTERNAL] Kesalahan serupa yang pernah tercatat: '
      'pertimbangkan pola perbaikan terbukti di bawah sebelum mencoba '
      'pendekatan baru.\n${lines.join('\n')}';
}

String recallCut(String s, int max) {
  final one = s.replaceAll('\n', ' ').trim();
  return one.length <= max ? one : '${one.substring(0, max)}…';
}

/// F3 (docs/15 §4) — post-mortem procedural: setelah verify_project gagal
/// >=2x berturut-turut lalu sukses, tulis lesson (dengan detail kegagalan)
/// ke layered memory (procedural) agar dipakai saat kegagalan serupa berikut.
class VerifyPostMortem {
  VerifyPostMortem({required this.memory, required this.memoryPath});

  final LayeredMemory memory;
  final String memoryPath;
  final List<String> _failDetails = [];

  void observe(String tool, bool isError, {String? detail}) {
    if (tool != 'verify_project') return;
    if (isError) {
      _failDetails.add(
        (detail == null || detail.trim().isEmpty)
            ? '(detail tidak tersedia)'
            : recallCut(detail, 200),
      );
      if (_failDetails.length > 5) {
        _failDetails.removeRange(0, _failDetails.length - 5);
      }
    } else if (_failDetails.length >= 2) {
      memory.add(
        MemoryLayerType.procedural,
        'post-mortem verify_project: gagal ${_failDetails.length}x '
        'berturut-turut lalu sukses. Kegagalan terakhir:\n- '
        '${_failDetails.join('\n- ')}\n'
        'Pelajari pola perbaikan yang bekerja untuk kegagalan serupa.',
        importance: 0.7,
        tags: ['post-mortem', 'verify'],
      );
      unawaited(
        memory.save(memoryPath).catchError((Object _) {
          // best-effort: kegagalan persist layered memory (disk penuh,
          // path tidak valid) tidak boleh menjadi unhandled async error
          // yang menjatuhkan turn/daemon.
        }),
      );
      _failDetails.clear();
    } else {
      _failDetails.clear();
    }
  }
}

class DoctorCheck {
  const DoctorCheck(this.name, this.status, this.detail);
  final String name;
  final CheckStatus status;
  final String detail;

  Map<String, dynamic> toJson() => {
    'name': name,
    'status': status.name,
    'detail': detail,
  };
}
