import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart' as crypto;

/// Plan mode interaktif (paritas Claude Code plan mode; docs/26 §P2):
/// agent menyusun rencana terstruktur per fase, USER yang menyetujui
/// (approve/reject) sebelum agent boleh memulai eksekusi.
///
/// Kontrak fail-closed:
/// - `plan_submit` menyimpan rencana ber-status `awaiting_approval`;
///   agent TIDAK bisa menyetujui rencananya sendiri — satu-satunya jalur
///   approve/reject adalah [decide] yang dipanggil permukaan user
///   (HTTP API `/v1/plans/{id}/approve|reject`, GUI, atau CLI).
/// - `plan_execute` menolak rencana yang belum `approved` dan menolak
///   rencana milik sesi lain (id + session_id divalidasi).
/// - Persist JSON per rencana di `<dataDir>/plans/`; nama file disanitasi
///   (pola sama HandoffNoteStore). Status transisi satu arah:
///   awaiting_approval → approved|rejected → executing → done|cancelled.
/// - Maks [maxSteps] langkah dan [maxTitleChars]/[maxStepChars] di-clamp.
class PlanGateStore {
  PlanGateStore({required this.dir, this.onEvent});

  final String dir;

  /// Callback event bus opsional (dipasang runtime): `plan.submitted`,
  /// `plan.approved`, `plan.rejected`, `plan.execution_started`,
  /// `plan.done`. Payload bebas-konten (id, session, status).
  final void Function(String type, Map<String, dynamic> data)? onEvent;

  static const int maxSteps = 12;
  static const int maxTitleChars = 200;
  static const int maxStepChars = 500;

  Map<String, PlanRecord> _cache = {};

  PlanRecord submit({
    required String sessionId,
    required String title,
    required List<String> steps,
  }) {
    final cleanTitle = _clamp(title.trim(), maxTitleChars);
    final cleanSteps = [
      for (final s in steps.take(maxSteps)) _clamp(s.trim(), maxStepChars),
    ].where((s) => s.isNotEmpty).toList();
    if (cleanTitle.isEmpty) {
      throw ArgumentError('judul rencana wajib diisi');
    }
    if (cleanSteps.isEmpty) {
      throw ArgumentError('rencana minimal punya 1 langkah');
    }
    final id = 'plan-${DateTime.now().millisecondsSinceEpoch}'
        '-${crypto.sha256.convert(utf8.encode('$sessionId$cleanTitle')).toString().substring(0, 6)}';
    final record = PlanRecord(
      id: id,
      sessionId: sessionId,
      title: cleanTitle,
      steps: cleanSteps,
      status: PlanStatus.awaitingApproval,
      createdAt: DateTime.now().toUtc(),
    );
    _save(record);
    onEvent?.call('plan.submitted', {
      'id': id,
      'session': sessionId,
      'steps': cleanSteps.length,
    });
    return record;
  }

  List<PlanRecord> list({String? sessionId}) {
    _loadAll();
    return [
      for (final r in _cache.values)
        if (sessionId == null || r.sessionId == sessionId) r,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  PlanRecord? get(String id) {
    _loadAll();
    return _cache[id];
  }

  /// Satu-satunya jalur approve/reject — HANYA untuk permukaan user
  /// (HTTP API/GUI/CLI), tidak diekspos sebagai tool agent.
  PlanRecord? decide(
    String id, {
    required bool approve,
    String actor = 'user',
    String? reason,
  }) {
    final record = get(id);
    if (record == null) return null;
    if (record.status != PlanStatus.awaitingApproval) return record;
    record.status = approve ? PlanStatus.approved : PlanStatus.rejected;
    record.decidedBy = actor;
    if (reason != null && reason.trim().isNotEmpty) {
      record.decisionReason = _clamp(reason.trim(), maxStepChars);
    }
    _save(record);
    onEvent?.call(approve ? 'plan.approved' : 'plan.rejected', {
      'id': id,
      'session': record.sessionId,
      'actor': actor,
    });
    return record;
  }

  /// Dipanggil tool `plan_execute`: verifikasi kepemilikan + status, lalu
  /// transisi ke `executing`. Melempar [StateError] dengan pesan jelas
  /// bila gate belum lulus (fail-closed).
  PlanRecord beginExecution({
    required String id,
    required String sessionId,
  }) {
    final record = get(id);
    if (record == null) {
      throw StateError('rencana tidak ditemukan: $id');
    }
    if (record.sessionId != sessionId) {
      throw StateError('rencana $id bukan milik sesi ini');
    }
    if (record.status == PlanStatus.awaitingApproval) {
      throw StateError(
        'rencana $id masih menunggu persetujuan user — minta user '
        'menyetujui lewat panel plan/HTTP API sebelum eksekusi',
      );
    }
    if (record.status == PlanStatus.rejected) {
      throw StateError('rencana $id ditolak user — revisi lalu submit ulang');
    }
    if (record.status != PlanStatus.approved) {
      throw StateError('rencana $id ber-status ${record.status.name}');
    }
    record.status = PlanStatus.executing;
    _save(record);
    onEvent?.call('plan.execution_started', {
      'id': id,
      'session': sessionId,
    });
    return record;
  }

  PlanRecord? markDone(String id, {required String sessionId}) {
    final record = get(id);
    if (record == null ||
        record.sessionId != sessionId ||
        record.status != PlanStatus.executing) {
      return null;
    }
    record.status = PlanStatus.done;
    _save(record);
    onEvent?.call('plan.done', {'id': id, 'session': sessionId});
    return record;
  }

  void _save(PlanRecord record) {
    Directory(dir).createSync(recursive: true);
    File('${dir.isNotEmpty ? dir : '.'}/${_fileName(record.id)}')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      ...record.toJson(),
      'decision_reason': record.decisionReason,
    }));
    _cache[record.id] = record;
  }

  void _loadAll() {
    final d = Directory(dir);
    if (!d.existsSync()) return;
    for (final entity in d.listSync()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final raw = jsonDecode(entity.readAsStringSync()) as Map<String, dynamic>;
        final record = PlanRecord.fromJson(raw);
        _cache[record.id] = record;
      } on FormatException {
        // File korup dilewati; rencana lain tetap tersedia.
      }
    }
  }

  String _fileName(String id) {
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
    if (safe == id && safe.isNotEmpty) return '$safe.json';
    return '${crypto.sha256.convert(utf8.encode(id)).toString().substring(0, 16)}.json';
  }

  static String _clamp(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}

enum PlanStatus { awaitingApproval, approved, rejected, executing, done }

/// Satu rencana ber-gate approval.
class PlanRecord {
  PlanRecord({
    required this.id,
    required this.sessionId,
    required this.title,
    required this.steps,
    required this.status,
    required this.createdAt,
    this.decidedBy,
    this.decisionReason,
  });

  final String id;
  final String sessionId;
  final String title;
  final List<String> steps;
  PlanStatus status;
  final DateTime createdAt;
  String? decidedBy;
  String? decisionReason;

  Map<String, dynamic> toJson() => {
        'id': id,
        'session_id': sessionId,
        'title': title,
        'steps': steps,
        'status': status.name,
        'created_at': createdAt.toIso8601String(),
        if (decidedBy != null) 'decided_by': decidedBy,
      };

  factory PlanRecord.fromJson(Map<String, dynamic> json) => PlanRecord(
        id: '${json['id'] ?? ''}',
        sessionId: '${json['session_id'] ?? ''}',
        title: '${json['title'] ?? ''}',
        steps: [
          for (final s in (json['steps'] as List? ?? const [])) '$s',
        ],
        status: PlanStatus.values.firstWhere(
          (s) => s.name == (json['status'] ?? ''),
          orElse: () => PlanStatus.awaitingApproval,
        ),
        createdAt:
            DateTime.tryParse('${json['created_at'] ?? ''}')?.toUtc() ??
                DateTime.now().toUtc(),
        decidedBy: json['decided_by'] as String?,
        decisionReason: json['decision_reason'] as String?,
      );
}

/// `plan_submit` — agent menyusun rencana terstruktur untuk approval user.
class PlanSubmitTool implements Tool {
  PlanSubmitTool(this.store);

  final PlanGateStore store;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'plan_submit',
        description:
            'Ajukan rencana bernomor (per fase) untuk DISETUJUI USER sebelum '
            'boleh dieksekusi. Gunakan sebelum pekerjaan besar/berisiko. '
            'Argumen: title, steps (array string).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'title': {'type': 'string', 'maxLength': 200},
            'steps': {
              'type': 'array',
              'items': {'type': 'string'},
              'maxItems': 12,
            },
          },
          'required': ['title', 'steps'],
        },
        risk: 'low',
        timeoutSec: 15,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final title = (args['title'] as String?)?.trim() ?? '';
    final steps = [
      for (final s in (args['steps'] as List? ?? const [])) '$s',
    ];
    try {
      final record = store.submit(
        sessionId: ctx.session.id,
        title: title,
        steps: steps,
      );
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'success': true,
          'plan_id': record.id,
          'status': record.status.name,
          'hint': 'Tunggu user menyetujui rencana ini (HTTP API '
              'POST /v1/plans/$record.id/approve atau panel plan) sebelum '
              'memanggil plan_execute.',
        }),
      );
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: '${e.message}', isError: true);
    }
  }
}

/// `plan_status` — cek status rencana (milik sesi ini).
class PlanStatusTool implements Tool {
  PlanStatusTool(this.store);

  final PlanGateStore store;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'plan_status',
        description:
            'Cek status rencana yang pernah diajukan di sesi ini '
            '(awaiting_approval/approved/rejected/executing/done).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'plan_id': {'type': 'string'},
          },
          'required': [],
        },
        risk: 'low',
        timeoutSec: 15,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['plan_id'] as String?)?.trim() ?? '';
    if (id.isNotEmpty) {
      final record = store.get(id);
      if (record == null || record.sessionId != ctx.session.id) {
        return ToolResult(
          callId: '',
          content: 'rencana tidak ditemukan di sesi ini: $id',
          isError: true,
        );
      }
      return ToolResult(callId: '', content: jsonEncode(record.toJson()));
    }
    final plans = [
      for (final r in store.list(sessionId: ctx.session.id)) r.toJson(),
    ];
    return ToolResult(callId: '', content: jsonEncode({'plans': plans}));
  }
}

/// `plan_execute` — GATE: menandai rencana approved mulai dieksekusi.
/// Menolak fail-closed bila user belum menyetujui.
class PlanExecuteTool implements Tool {
  PlanExecuteTool(this.store);

  final PlanGateStore store;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'plan_execute',
        description:
            'Mulai eksekusi rencana yang SUDAH DISETUJUI USER '
            '(plan_id dari plan_submit). Menolak bila rencana masih '
            'menunggu persetujuan atau ditolak.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'plan_id': {'type': 'string'},
          },
          'required': ['plan_id'],
        },
        risk: 'medium',
        timeoutSec: 15,
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['plan_id'] as String?)?.trim() ?? '';
    if (id.isEmpty) {
      return const ToolResult(
          callId: '', content: 'plan_id wajib', isError: true);
    }
    try {
      final record = store.beginExecution(id: id, sessionId: ctx.session.id);
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'success': true,
          'plan_id': record.id,
          'status': record.status.name,
          'steps': record.steps,
        }),
      );
    } on StateError catch (e) {
      return ToolResult(callId: '', content: '${e.message}', isError: true);
    }
  }
}
