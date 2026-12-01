part of 'tiko_runtime.dart';

/// V3 otonomi (docs/15 §12) — papan misi.
///
/// Scan deterministik atas sinyal kegagalan nyata (scheduler, Kanban, error
/// memory) lalu proposal misi via satu turn analisis LLM tanpa tool.
/// Fail-closed: LLM gagal/invalid → fallback proposal deterministik dari
/// sinyal; tidak ada misi yang dikarang tanpa bukti.
const missionCardPrefix = 'Misi: ';

const missionScanSessionId = 'mission:scan';

/// Satu sinyal kegagalan nyata dari state runtime.
class MissionSignal {
  const MissionSignal({
    required this.kind,
    required this.source,
    required this.detail,
  });

  /// `job_failure_streak` | `kanban_failed` | `error_repeat`.
  final String kind;
  final String source;
  final String detail;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'source': source,
        'detail': detail,
      };
}

/// Satu usulan misi (dari LLM atau fallback deterministik).
class MissionProposal {
  const MissionProposal({
    required this.title,
    required this.reason,
    this.priority = 'medium',
  });

  final String title;
  final String reason;
  final String priority;

  Map<String, dynamic> toJson() => {
        'title': title,
        'reason': reason,
        'priority': priority,
      };
}

/// Laporan `runMissionScan` — jujur atas setiap tahap.
class MissionScanReport {
  const MissionScanReport({
    required this.ok,
    this.error,
    required this.signalCount,
    required this.signals,
    required this.proposals,
    required this.addedCardIds,
    required this.skippedExisting,
    required this.usedFallback,
    this.llmError,
    this.skippedPolicy = const [],
  });

  final bool ok;
  final String? error;
  final int signalCount;
  final List<MissionSignal> signals;
  final List<MissionProposal> proposals;
  final List<String> addedCardIds;
  final List<String> skippedExisting;
  final bool usedFallback;
  final String? llmError;

  /// F19 — sumber sinyal yang diblokir kebijakan retensi (cap/cooldown);
  /// kosong bila policy disabled.
  final List<String> skippedPolicy;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        if (error != null) 'error': error,
        'signal_count': signalCount,
        'signals': signals.map((s) => s.toJson()).toList(),
        'proposals': proposals.map((p) => p.toJson()).toList(),
        'added_card_ids': addedCardIds,
        'skipped_existing': skippedExisting,
        'used_fallback': usedFallback,
        if (llmError != null) 'llm_error': llmError,
        'skipped_policy': skippedPolicy,
      };
}

/// Kumpulkan sinyal kegagalan dari state nyata — tanpa LLM, deterministik.
/// Urutan stabil: job → kanban → error memory (top by hits).
Future<List<MissionSignal>> collectMissionSignals({
  List<Job> jobs = const [],
  List<KanbanTask> kanban = const [],
  List<ErrorMemoryEntry> errors = const [],
  int jobFailureThreshold = 2,
  int errorHitsThreshold = 3,
  int maxErrorSignals = 3,
}) async {
  final signals = <MissionSignal>[];
  for (final job in jobs) {
    if (job.failureStreak >= jobFailureThreshold) {
      signals.add(MissionSignal(
        kind: 'job_failure_streak',
        source: job.id,
        detail: 'job gagal ${job.failureStreak}x berturut-turut'
            '${job.lastStatus == null ? '' : ' (status: ${job.lastStatus})'}: '
            '${_missionClamp(job.prompt, 160)}',
      ));
    }
  }
  for (final task in kanban) {
    if (task.state == KanbanState.failed) {
      signals.add(MissionSignal(
        kind: 'kanban_failed',
        source: task.id,
        detail: 'kartu "${_missionClamp(task.title, 120)}" gagal'
            '${task.result.isEmpty ? '' : ': ${_missionClamp(task.result, 200)}'}',
      ));
    }
  }
  final sortedErrors = [...errors]..sort((a, b) => b.hits.compareTo(a.hits));
  for (final entry in sortedErrors.take(maxErrorSignals)) {
    if (entry.hits >= errorHitsThreshold) {
      signals.add(MissionSignal(
        kind: 'error_repeat',
        source: _missionClamp(entry.signature, 80),
        detail: 'error berulang ${entry.hits}x: '
            '${_missionClamp(entry.cause.isEmpty ? entry.fix : entry.cause, 200)}',
      ));
    }
  }
  return signals;
}

/// Prompt turn analisis: model diminta balas HANYA array JSON proposal misi.
String missionScanPrompt(List<MissionSignal> signals) {
  final buf = StringBuffer()
    ..writeln(
        'Kamu koordinator misi agent lokal. Di bawah ini sinyal kegagalan '
        'nyata dari sistem (scheduler job, papan kanban, memory error).')
    ..writeln('Usulkan MAKSIMAL 5 misi konkret yang paling berdampak.')
    ..writeln('Balas HANYA array JSON tanpa teks lain, format persis:')
    ..writeln('[{"title": "judul misi 5-120 karakter", '
        '"reason": "alasan singkat maks 500 karakter", '
        '"priority": "low|medium|high"}]')
    ..writeln('Sinyal:');
  for (final s in signals) {
    buf.writeln('- [${s.kind}] ${s.source}: ${s.detail}');
  }
  return buf.toString().trim();
}

/// Parser fail-closed balasan LLM → daftar proposal tervalidasi.
/// Input apa pun (fence, teks stray, JSON rusak, entri jelek) →
/// daftar kosong; pemanggil wajib memakai fallback deterministik.
List<MissionProposal> parseMissionProposals(
  String raw, {
  int maxProposals = 5,
}) {
  var s = raw.trim();
  if (s.startsWith('```')) {
    final firstNl = s.indexOf('\n');
    if (firstNl < 0) return const [];
    s = s.substring(firstNl + 1);
    final lastFence = s.lastIndexOf('```');
    if (lastFence >= 0) s = s.substring(0, lastFence);
    s = s.trim();
  }
  final start = s.indexOf('[');
  final end = s.lastIndexOf(']');
  if (start < 0 || end <= start) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(s.substring(start, end + 1));
  } catch (_) {
    return const [];
  }
  if (decoded is! List) return const [];
  final out = <MissionProposal>[];
  final seen = <String>{};
  for (final item in decoded) {
    if (item is! Map) continue;
    final title = (item['title'] ?? '').toString().trim();
    final reason = (item['reason'] ?? '').toString().trim();
    if (title.length < 5 || title.length > 120) continue;
    if (reason.length > 500) continue;
    final key = title.toLowerCase();
    if (!seen.add(key)) continue;
    var priority = (item['priority'] ?? 'medium').toString().trim().toLowerCase();
    if (priority != 'low' && priority != 'medium' && priority != 'high') {
      priority = 'medium';
    }
    out.add(MissionProposal(title: title, reason: reason, priority: priority));
    if (out.length >= maxProposals) break;
  }
  return List.unmodifiable(out);
}

/// Fallback deterministik — proposal langsung dari sinyal, tanpa LLM.
List<MissionProposal> fallbackMissionProposals(
  List<MissionSignal> signals, {
  int maxProposals = 5,
}) {
  final out = <MissionProposal>[];
  final seen = <String>{};
  for (final s in signals) {
    final title = switch (s.kind) {
      'job_failure_streak' => 'Investigasi kegagalan berulang job ${s.source}',
      'kanban_failed' => 'Tindak lanjuti kartu kanban gagal ${s.source}',
      'error_repeat' => 'Perbaiki error berulang: ${s.source}',
      _ => 'Tinjau sinyal ${s.kind} ${s.source}',
    };
    final key = title.toLowerCase();
    if (!seen.add(key)) continue;
    out.add(MissionProposal(
      title: _missionClamp(title, 120),
      reason: _missionClamp(s.detail, 500),
      priority: s.kind == 'job_failure_streak' ? 'high' : 'medium',
    ));
    if (out.length >= maxProposals) break;
  }
  return out;
}

String _missionClamp(String s, int max) {
  final t = s.trim().replaceAll('\n', ' ');
  return t.length <= max ? t : '${t.substring(0, max)}…';
}

/// Wiring papan misi pada [TikoRuntime].
extension MissionBoardWiring on TikoRuntime {
  KanbanBoard _missionBoard() => KanbanBoard(p.join(dataDir, 'kanban.json'));

  /// Daftar kartu misi (judul berawalan [missionCardPrefix]) di Kanban.
  Future<List<KanbanTask>> listMissionCards() async {
    final tasks = await _missionBoard().list();
    return tasks
        .where((t) => t.title.startsWith(missionCardPrefix))
        .toList(growable: false);
  }

  /// Scan penuh: sinyal → turn analisis LLM (tanpa tool) → fallback
  /// deterministik bila perlu → tambah kartu Kanban (dedupe). Never-raises.
  Future<MissionScanReport> runMissionScan({int maxProposals = 5}) async {
    final board = _missionBoard();
    var signals = <MissionSignal>[];
    try {
      signals = await collectMissionSignals(
        jobs: jobs.all,
        kanban: await board.list(),
        errors: await errorMemory.entries(),
      );
    } catch (e) {
      return MissionScanReport(
        ok: false,
        error: 'gagal mengumpulkan sinyal: $e',
        signalCount: 0,
        signals: const [],
        proposals: const [],
        addedCardIds: const [],
        skippedExisting: const [],
        usedFallback: false,
      );
    }
    // F19 — gerbang retensi: sinyal over-cap / cooldown diblokir sebelum
    // LLM maupun fallback (anti-churn; lihat [MissionRetentionStore]).
    final gate = await MissionRetentionStore(
      persistPath: p.join(dataDir, 'mission', 'retention.json'),
      policy: config.missionRetention,
      events: events,
    ).gate(signals);
    signals = gate.allowed;
    events.emit('mission.scan', {
      'signal_count': signals.length,
      'max_proposals': maxProposals,
    });
    if (signals.isEmpty) {
      return MissionScanReport(
        ok: true,
        signalCount: 0,
        signals: const [],
        proposals: const [],
        addedCardIds: const [],
        skippedExisting: const [],
        usedFallback: false,
        skippedPolicy: gate.blocked,
      );
    }
    final cap = maxProposals.clamp(1, 5);
    List<MissionProposal> proposals = const [];
    String? llmError;
    try {
      final run = await chatWithStatus(
        missionScanPrompt(signals),
        sessionId: missionScanSessionId,
        channel: 'mission',
        userKey: 'mission',
        toolFilter: const <String>{},
        internalCommand: true,
        configOverride: AgentConfig(
          maxIterations: 2,
          maxToolCalls: 0,
          maxTokensPerTask: 4000,
          maxWallClockSec: 120,
        ),
      );
      if (run.success) {
        proposals = parseMissionProposals(run.text, maxProposals: cap);
      } else {
        llmError = 'turn analisis tidak sukses (retryable: ${run.retryable})';
      }
    } catch (e) {
      llmError = '$e';
    }
    var usedFallback = false;
    if (proposals.isEmpty) {
      usedFallback = true;
      proposals = fallbackMissionProposals(signals, maxProposals: cap);
    }
    final existing = <String>{
      for (final t in await board.list())
        if (t.title.startsWith(missionCardPrefix))
          t.title.substring(missionCardPrefix.length).trim().toLowerCase(),
    };
    final addedIds = <String>[];
    final skipped = <String>[];
    final accepted = <MissionProposal>[];
    for (final prop in proposals) {
      final key = prop.title.toLowerCase();
      if (existing.contains(key)) {
        skipped.add(prop.title);
        continue;
      }
      existing.add(key);
      accepted.add(prop);
    }
    for (final prop in accepted) {
      try {
        final task = await board.add(
          '$missionCardPrefix${prop.title}',
          createdBy: 'mission-scan',
        );
        addedIds.add(task.id);
      } catch (e) {
        if (llmError == null) llmError = 'gagal menambah kartu: $e';
      }
    }
    if (addedIds.isNotEmpty) {
      try {
        await MissionRetentionStore(
          persistPath: p.join(dataDir, 'mission', 'retention.json'),
          policy: config.missionRetention,
          events: events,
        ).recordAdded(signals);
      } catch (e) {
        // best-effort — kegagalan pencatatan retensi tidak menggagalkan scan
      }
    }
    events.emit('mission.proposed', {
      'added': addedIds.length,
      'skipped_existing': skipped.length,
      'skipped_policy': gate.blocked.length,
      'used_fallback': usedFallback,
    });
    return MissionScanReport(
      ok: true,
      signalCount: signals.length,
      signals: signals,
      proposals: proposals,
      addedCardIds: addedIds,
      skippedExisting: skipped,
      usedFallback: usedFallback,
      llmError: llmError,
      skippedPolicy: gate.blocked,
    );
  }
}

/// Tool `mission_board` — pemicu scan/eksekusi dari chat/scheduled job
/// biasa tanpa menyentuh scheduler handler. Aksi `scan` (baca sinyal +
/// tulis kartu backlog) dan `execute` (F17: klaim + kerjakan satu kartu
/// misi end-to-end), risiko medium karena memutasi papan bersama.
class MissionBoardTool implements Tool {
  MissionBoardTool(this._scan, [this._execute, this._autopilot, this._retention]);

  final Future<MissionScanReport> Function() _scan;

  /// Null → aksi `execute` ditolak jujur (runtime tanpa executor).
  final Future<MissionExecuteReport> Function({String? cardId})? _execute;

  /// F19 — kontrol autopilot (`status`|`pause`|`resume`); null → aksi
  /// `autopilot` ditolak jujur (runtime tanpa engine autopilot).
  final Map<String, dynamic> Function(String mode)? _autopilot;

  /// F20 — kelola kebijakan retensi (`list`|`reset`, `key` opsional);
  /// null → aksi `retention` ditolak jujur.
  final Future<Map<String, dynamic>> Function(String mode, String? key)?
      _retention;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'mission_board',
        description:
            'Papan misi otonom: pindai sinyal kegagalan nyata (job gagal '
            'berulang, kartu kanban gagal, error berulang) lalu usulkan '
            'misi baru ke backlog Kanban. Gunakan saat diminta mengevaluasi '
            'apa yang perlu dikerjakan agent berikutnya.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['scan', 'execute', 'autopilot', 'retention'],
              'description':
                  'scan = usulkan misi baru dari sinyal; execute = klaim dan '
                  'kerjakan satu kartu misi backlog sampai selesai (F17); '
                  'autopilot = status/pause/resume loop otonom (F19); '
                  'retention = lihat/reset kebijakan anti-churn (F20)',
            },
            'mode': {
              'type': 'string',
              'enum': ['status', 'pause', 'resume', 'list', 'reset'],
              'description':
                  'Opsional: untuk action=autopilot (status/pause/resume) '
                  'atau action=retention (list/reset)',
            },
            'key': {
              'type': 'string',
              'description':
                  'Opsional untuk action=retention mode=reset: kunci '
                  '`kind|source` spesifik; kosong = reset semua',
            },
            'card_id': {
              'type': 'string',
              'description':
                  'Opsional untuk action=execute: id kartu spesifik; kosong = '
                  'kartu misi backlog terlama',
            },
          },
          'required': ['action'],
        },
        risk: 'medium',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? 'scan';
    if (action == 'execute') {
      final executor = _execute;
      if (executor == null) {
        return const ToolResult(
          callId: '',
          content: 'mission executor tidak tersedia di runtime ini',
          isError: true,
        );
      }
      try {
        final report = await executor(
          cardId: (args['card_id'] as String?)?.trim(),
        );
        return ToolResult(
          callId: '',
          content: const JsonEncoder.withIndent('  ').convert(report.toJson()),
          isError: !report.success,
        );
      } catch (e) {
        return ToolResult(
          callId: '',
          content: 'mission execute gagal: $e',
          isError: true,
        );
      }
    }
    if (action == 'autopilot') {
      final autopilot = _autopilot;
      if (autopilot == null) {
        return const ToolResult(
          callId: '',
          content: 'mission autopilot tidak tersedia di runtime ini',
          isError: true,
        );
      }
      var mode = (args['mode'] as String?)?.trim().toLowerCase() ?? 'status';
      if (mode != 'status' && mode != 'pause' && mode != 'resume') mode = 'status';
      try {
        final result = autopilot(mode);
        return ToolResult(
          callId: '',
          content: const JsonEncoder.withIndent('  ').convert(result),
        );
      } catch (e) {
        return ToolResult(
          callId: '',
          content: 'mission autopilot gagal: $e',
          isError: true,
        );
      }
    }
    if (action == 'retention') {
      final retention = _retention;
      if (retention == null) {
        return const ToolResult(
          callId: '',
          content: 'kebijakan retensi tidak tersedia di runtime ini',
          isError: true,
        );
      }
      var mode = (args['mode'] as String?)?.trim().toLowerCase() ?? 'list';
      if (mode != 'list' && mode != 'reset') mode = 'list';
      try {
        final result = await retention(
          mode,
          (args['key'] as String?)?.trim(),
        );
        return ToolResult(
          callId: '',
          content: const JsonEncoder.withIndent('  ').convert(result),
        );
      } catch (e) {
        return ToolResult(
          callId: '',
          content: 'mission retention gagal: $e',
          isError: true,
        );
      }
    }
    if (action != 'scan') {
      return const ToolResult(
        callId: '',
        content:
            'aksi tidak dikenal; hanya "scan", "execute", "autopilot", '
            'atau "retention"',
        isError: true,
      );
    }
    try {
      final report = await _scan();
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert(report.toJson()),
      );
    } catch (e) {
      return ToolResult(callId: '', content: 'mission scan gagal: $e', isError: true);
    }
  }
}
