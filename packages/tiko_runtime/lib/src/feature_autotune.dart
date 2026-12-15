import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'tiko_config.dart';

/// docs/59 — Auto-Tune heuristik fitur orkestra.
///
/// Tujuan: AI agent dapat MEMAKAI fitur orkestra tim secara otomatis saat
/// dibutuhkan, tanpa operator harus menyalakan tiap knob secara manual satu
/// per satu. Konvensi repo tetap terjaga:
///
/// - **Default off dua lapis**: master `autotune.enabled: false` DAN tiap
///   sub-flag fitur. Tanpa keduanya, tuner tidak pernah elevate apa pun
///   (fail-closed) dan tool `autotune` bahkan tidak terdaftar.
/// - **Whitelist non-keamanan**: hanya team_replan, team_mailbox,
///   team_nested, team_verify_concurrent, plan_execute. Knob keamanan
///   (sandbox, private network, flagged tools) TIDAK tersentuh.
/// - **In-memory per sesi runtime**: elevasi tidak pernah persist ke config;
///   restart mengembalikan perilaku default.
/// - **Budget + cooldown**: maksimum elevasi per sesi dan cooldown per fitur
///   mencegah aktivasi berulang yang membakar token.
/// - **Jujur**: setiap elevasi/skip memancarkan event `team.autotune` /
///   `team.autotune_skipped` dengan alasan eksplisit.
///
/// Heuristik deterministik tanpa LLM (pola `auto_on_high_risk` fase 55):
/// sinyal teks goal (multi-tahap, kolaborasi, modul besar, verifikasi) dan
/// riwayat run tim sebelumnya (`recordTeamRun`). LLM dapat menambah kandidat
/// eksplisit via tool `autotune` (action `request`).

/// Fitur yang dapat di-elevate otomatis (whitelist keras, non-keamanan).
enum AutoFeature {
  teamReplan,
  teamMailbox,
  teamNested,
  teamVerifyConcurrent,
  planExecute,

  /// docs/87 — buku besar tim (docs/85) sebagai kandidat elevasi.
  teamLedger,
}

/// Nama wire-format fitur (dipakai di event, tool, dan stats).
String autoFeatureName(AutoFeature f) {
  switch (f) {
    case AutoFeature.teamReplan:
      return 'team_replan';
    case AutoFeature.teamMailbox:
      return 'team_mailbox';
    case AutoFeature.teamNested:
      return 'team_nested';
    case AutoFeature.teamVerifyConcurrent:
      return 'team_verify_concurrent';
    case AutoFeature.planExecute:
      return 'plan_execute';
    case AutoFeature.teamLedger:
      return 'team_ledger';
  }
}

/// Parse nama wire-format → fitur; null bila tidak dikenal (fail-closed).
AutoFeature? autoFeatureByName(String name) {
  switch (name.trim()) {
    case 'team_replan':
      return AutoFeature.teamReplan;
    case 'team_mailbox':
      return AutoFeature.teamMailbox;
    case 'team_nested':
      return AutoFeature.teamNested;
    case 'team_verify_concurrent':
      return AutoFeature.teamVerifyConcurrent;
    case 'plan_execute':
      return AutoFeature.planExecute;
    case 'team_ledger':
      return AutoFeature.teamLedger;
    default:
      return null;
  }
}

/// Snapshot whitelist + budget dari config (murni data, mudah dites).
class AutoTuneSettings {
  const AutoTuneSettings({
    this.enabled = false,
    this.teamReplan = false,
    this.teamMailbox = false,
    this.teamNested = false,
    this.teamVerifyConcurrent = false,
    this.planExecute = false,
    this.teamLedger = false,
    this.maxActivationsPerSession = 8,
    this.cooldownSec = 300,
    this.teamReplanMaxElevated = 1,
  });

  /// Master switch — tanpa ini tuner pasif total (evaluasi mengembalikan
  /// off dan permintaan tool ditolak jujur).
  final bool enabled;

  final bool teamReplan;
  final bool teamMailbox;
  final bool teamNested;
  final bool teamVerifyConcurrent;
  final bool planExecute;

  /// docs/87 — buku besar tim sebagai kandidat elevasi (default off).
  final bool teamLedger;

  final int maxActivationsPerSession;
  final int cooldownSec;
  final int teamReplanMaxElevated;

  factory AutoTuneSettings.fromCfg(AutoTuneCfg cfg) => AutoTuneSettings(
        enabled: cfg.enabled,
        teamReplan: cfg.teamReplan,
        teamMailbox: cfg.teamMailbox,
        teamNested: cfg.teamNested,
        teamVerifyConcurrent: cfg.teamVerifyConcurrent,
        planExecute: cfg.planExecute,
        teamLedger: cfg.teamLedger,
        maxActivationsPerSession: cfg.maxActivationsPerSession,
        cooldownSec: cfg.cooldownSec,
        teamReplanMaxElevated: cfg.teamReplanMaxElevated,
      );

  bool allows(AutoFeature f) {
    switch (f) {
      case AutoFeature.teamReplan:
        return teamReplan;
      case AutoFeature.teamMailbox:
        return teamMailbox;
      case AutoFeature.teamNested:
        return teamNested;
      case AutoFeature.teamVerifyConcurrent:
        return teamVerifyConcurrent;
      case AutoFeature.planExecute:
        return planExecute;
      case AutoFeature.teamLedger:
        return teamLedger;
    }
  }

  List<String> whitelistNames() {
    final out = <String>[];
    for (final f in AutoFeature.values) {
      if (allows(f)) out.add(autoFeatureName(f));
    }
    return out;
  }
}

/// Elevasi yang disetujui untuk satu run/turn (immutable).
class AutoTuneGrant {
  const AutoTuneGrant({
    this.activated = const <AutoFeature>[],
    this.reasons = const <AutoFeature, String>{},
    this.teamReplanMax = 0,
  });

  static const AutoTuneGrant off = AutoTuneGrant();

  final List<AutoFeature> activated;
  final Map<AutoFeature, String> reasons;

  /// Nilai `maxReplans` saat team_replan di-elevate; 0 bila tidak.
  final int teamReplanMax;

  bool has(AutoFeature f) => activated.contains(f);
  bool get isEmpty => activated.isEmpty;
}

/// Hasil evaluasi satu run/turn: grant + alasan skip yang jujur.
class AutoTuneEvaluation {
  const AutoTuneEvaluation({
    required this.grant,
    this.skippedReason,
    this.candidates = const <String>[],
  });

  final AutoTuneGrant grant;

  /// Non-null bila ada kandidat tapi tidak ada yang di-elevate.
  final String? skippedReason;

  /// Nama fitur kandidat sebelum filtering (untuk observabilitas).
  final List<String> candidates;
}

/// Stateful tuner per sesi runtime. Semua metode never-raises terhadap
/// input teks; kegagalan internal tidak pernah menggagalkan run tim.
class FeatureAutoTuner {
  FeatureAutoTuner({required this.settings, this.emit});

  final AutoTuneSettings settings;

  /// Event bus host (opsional pada unit test) — emit event jujur.
  final void Function(String type, Map<String, Object?> data)? emit;

  int _activationsUsed = 0;
  final Map<AutoFeature, DateTime> _lastActivation = <AutoFeature, DateTime>{};
  final Map<AutoFeature, String> _requests = <AutoFeature, String>{};
  bool _lastTeamRunFailed = false;
  int _lastFailedNodes = 0;
  int _lastNodeCount = 0;

  /// plan-then-execute (docs/53) otomatis: operator whitelist ATAU LLM
  /// meminta via tool `autotune`. Selalu tunduk pada master switch.
  bool get wantsPlanExecute =>
      settings.enabled &&
      (settings.planExecute || _requests.containsKey(AutoFeature.planExecute));

  // ── Heuristik teks (deterministik, tanpa LLM) ──────────────────────────
  static const List<String> _multiStepKeys = [
    'lalu',
    'kemudian',
    'setelah itu',
    'langkah',
    'tahap',
    'step',
  ];
  static const List<String> _collabKeys = [
    'diskusikan',
    'diskusi',
    'koordinasi',
    'berkoordinasi',
    'saling',
    'sepakati',
    'review antar',
  ];
  static const List<String> _nestedKeys = [
    'subtim',
    'sub-tim',
    'modul besar',
    'banyak modul',
    'beberapa modul',
    'tim kedua',
  ];
  static const List<String> _verifyKeys = [
    'verifikasi',
    'verify',
    'uji',
    'pastikan lulus',
  ];

  /// Kandidat fitur dari teks goal + riwayat run. Deterministik dan jujur:
  /// alasan selalu menyebut buktinya.
  Map<AutoFeature, String> heuristicCandidates(String goal) {
    final out = <AutoFeature, String>{};
    final g = goal.toLowerCase();
    // docs/87 — buku besar tim ikut jadi kandidat pada sinyal yang sama
    // dengan re-plan: run sebelumnya gagal atau goal panjang/multi-tahap
    // (progres lintas node membantu koordinasi). Perilaku lama teamReplan
    // tidak berubah.
    if (_lastTeamRunFailed) {
      final why = 'run tim sebelumnya gagal '
          '($_lastFailedNodes/$_lastNodeCount node)';
      out[AutoFeature.teamReplan] = why;
      out[AutoFeature.teamLedger] = why;
    } else {
      var steps = 0;
      for (final k in _multiStepKeys) {
        if (g.contains(k)) steps++;
      }
      final len = goal.trim().length;
      if (len > 600 || steps >= 2) {
        final why = steps >= 2
            ? 'goal multi-tahap ($steps sinyal langkah)'
            : 'goal panjang ($len char)';
        out[AutoFeature.teamReplan] = why;
        out[AutoFeature.teamLedger] = why;
      }
    }
    for (final k in _collabKeys) {
      if (g.contains(k)) {
        out[AutoFeature.teamMailbox] = 'sinyal kolaborasi: "$k"';
        break;
      }
    }
    for (final k in _nestedKeys) {
      if (g.contains(k)) {
        out[AutoFeature.teamNested] = 'sinyal tim-nested: "$k"';
        break;
      }
    }
    for (final k in _verifyKeys) {
      if (g.contains(k)) {
        out[AutoFeature.teamVerifyConcurrent] = 'goal menyebut verifikasi: "$k"';
        break;
      }
    }
    return out;
  }

  /// Evaluasi elevasi knob orkestra untuk satu run tim. Fitur yang sudah
  /// on via config operator dikirim di [alreadyOn] agar tidak memboroskan
  /// budget sesi. Tidak pernah throw.
  AutoTuneEvaluation evaluateForTeamRun({
    required String goal,
    Set<AutoFeature> alreadyOn = const <AutoFeature>{},
  }) {
    if (!settings.enabled) {
      return const AutoTuneEvaluation(grant: AutoTuneGrant.off);
    }
    final cands = heuristicCandidates(goal);
    // Permintaan eksplisit LLM (tool `autotune`) ikut jadi kandidat.
    for (final entry in _requests.entries) {
      if (entry.key == AutoFeature.planExecute) continue;
      if (!cands.containsKey(entry.key)) {
        cands[entry.key] = 'diminta via tool autotune (${entry.value})';
      }
    }
    final candidateNames = [
      for (final f in cands.keys) autoFeatureName(f),
    ];
    for (final f in alreadyOn) {
      cands.remove(f);
    }
    if (cands.isEmpty) {
      return AutoTuneEvaluation(
        grant: AutoTuneGrant.off,
        candidates: candidateNames,
      );
    }

    final blocked = <String>[];
    final activated = <AutoFeature>[];
    final reasons = <AutoFeature, String>{};
    final now = DateTime.now();
    for (final entry in cands.entries) {
      final f = entry.key;
      if (!settings.allows(f)) {
        blocked.add(
            '${autoFeatureName(f)}: tidak di-whitelist operator (sub-flag mati)');
        continue;
      }
      final last = _lastActivation[f];
      if (last != null && settings.cooldownSec > 0) {
        final elapsed = now.difference(last).inSeconds;
        if (elapsed < settings.cooldownSec) {
          blocked.add('${autoFeatureName(f)}: cooldown '
              '(${settings.cooldownSec - elapsed}s tersisa)');
          continue;
        }
      }
      activated.add(f);
      reasons[f] = entry.value;
    }

    if (activated.isEmpty) {
      return AutoTuneEvaluation(
        grant: AutoTuneGrant.off,
        skippedReason: blocked.join('; '),
        candidates: candidateNames,
      );
    }
    if (_activationsUsed >= settings.maxActivationsPerSession) {
      return AutoTuneEvaluation(
        grant: AutoTuneGrant.off,
        skippedReason: 'budget sesi habis '
            '($_activationsUsed/${settings.maxActivationsPerSession})',
        candidates: candidateNames,
      );
    }

    _activationsUsed++;
    for (final f in activated) {
      _lastActivation[f] = now;
    }
    return AutoTuneEvaluation(
      grant: AutoTuneGrant(
        activated: activated,
        reasons: reasons,
        teamReplanMax: settings.teamReplanMaxElevated,
      ),
      candidates: candidateNames,
    );
  }

  /// Catat hasil run tim sebagai sinyal run berikutnya (never-raises).
  void recordTeamRun({
    required bool success,
    required int failedNodes,
    required int nodeCount,
  }) {
    _lastTeamRunFailed = !success && nodeCount > 0;
    _lastFailedNodes = failedNodes;
    _lastNodeCount = nodeCount;
  }

  /// Permintaan aktivasi dari LLM via tool `autotune`. Fail-closed: hanya
  /// fitur di whitelist operator yang diterima. Return pesan jujur.
  String requestFeature({
    required String feature,
    String reason = '',
    String source = 'llm',
  }) {
    final name = feature.trim();
    if (!settings.enabled) {
      return 'gagal: autotune tidak diaktifkan operator (autotune.enabled: false)';
    }
    final f = autoFeatureByName(name);
    if (f == null) {
      return 'gagal: fitur "$name" tidak dikenal. Whitelist: '
          'team_replan, team_mailbox, team_nested, team_verify_concurrent, '
          'plan_execute';
    }
    if (!settings.allows(f)) {
      return 'gagal: fitur ${autoFeatureName(f)} tidak di-whitelist operator '
          '(sub-flag autotune mati)';
    }
    var r = reason.trim();
    if (r.isEmpty) r = '(tanpa alasan diberikan)';
    if (r.length > 200) r = '${r.substring(0, 200)}…';
    _requests[f] = '$source: $r';
    if (f == AutoFeature.planExecute) {
      return 'ok: plan_execute akan di-elevate pada turn berikutnya '
          '(in-memory, tidak persist)';
    }
    return 'ok: ${autoFeatureName(f)} menjadi kandidat elevasi pada run tim '
        'berikutnya (tunduk heuristik + budget + cooldown)';
  }

  /// Hapus permintaan LLM yang tertunda (action `reset` tool).
  void resetRequests() {
    _requests.clear();
  }

  /// Snapshot status jujur untuk tool `autotune` (action `status`).
  Map<String, Object?> stats() {
    return <String, Object?>{
      'enabled': settings.enabled,
      'whitelist': settings.whitelistNames(),
      'activations_used': _activationsUsed,
      'max_activations_per_session': settings.maxActivationsPerSession,
      'cooldown_sec': settings.cooldownSec,
      'last_team_run_failed': _lastTeamRunFailed,
      'last_failed_nodes': _lastFailedNodes,
      'last_node_count': _lastNodeCount,
      'plan_execute_active': wantsPlanExecute,
      'pending_requests': [
        for (final e in _requests.entries)
          {'feature': autoFeatureName(e.key), 'source_reason': e.value},
      ],
    };
  }
}

/// Nilai knob efektif satu run (murni, mudah dites): operator SELALU menang —
/// elevasi hanya mengisi nilai saat config operator 0/false.
int effectiveTeamReplanMax({
  required int configured,
  required AutoTuneGrant grant,
}) {
  if (configured > 0) return configured;
  return grant.has(AutoFeature.teamReplan) ? grant.teamReplanMax : 0;
}

bool effectiveTeamFlag({
  required bool configured,
  required AutoTuneGrant grant,
  required AutoFeature feature,
}) {
  return configured || grant.has(feature);
}

/// Tool `autotune` — jalur eksplisit LLM untuk melihat status dan meminta
/// elevasi fitur. Fail-closed: hanya fitur yang di-whitelist operator yang
/// diterima; tidak pernah persist; tool hanya terdaftar bila master on.
class AutoTuneTool implements Tool {
  AutoTuneTool(this.tuner);

  final FeatureAutoTuner tuner;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'autotune',
        description:
            'Lihat status auto-tune fitur orkestra, atau minta elevasi fitur '
            '(team_replan, team_mailbox, team_nested, team_verify_concurrent, '
            'plan_execute, team_ledger) untuk run/turn berikutnya. Aktivasi tunduk pada '
            'whitelist operator, budget sesi, dan cooldown; in-memory, tidak '
            'pernah persist ke config. Args: action ("status"|"request", '
            'default status), feature (wajib untuk request), reason (opsional).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['status', 'request'],
              'description': 'default "status"',
            },
            'feature': {
              'type': 'string',
              'description': 'nama fitur; wajib untuk action=request',
            },
            'reason': {
              'type': 'string',
              'description': 'alasan singkat permintaan (opsional)',
            },
          },
        },
        risk: 'low',
        timeoutSec: 5,
        maxOutputChars: 2000,
        parallelSafe: false,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = args['action'];
    if (action is String && action.trim() == 'request') {
      final feature = args['feature'];
      if (feature is! String || feature.trim().isEmpty) {
        return const ToolResult(
          callId: '',
          content: 'error: "feature" wajib string non-kosong untuk action=request',
          isError: true,
        );
      }
      final reason = args['reason'] is String ? args['reason'] as String : '';
      try {
        return ToolResult(
          callId: '',
          content: tuner.requestFeature(feature: feature, reason: reason),
        );
      } catch (e) {
        // best-effort: jangan bocorkan isi error, cukup tipe.
        return ToolResult(
          callId: '',
          content: 'error: kegagalan internal (${e.runtimeType})',
          isError: true,
        );
      }
    }
    try {
      return ToolResult(callId: '', content: jsonEncode(tuner.stats()));
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: kegagalan internal (${e.runtimeType})',
        isError: true,
      );
    }
  }
}
