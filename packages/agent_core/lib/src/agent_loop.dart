import 'dart:async';
import 'dart:io';

import 'cancellation.dart';
import 'compaction_events.dart';
import 'egress_policy.dart';
import 'empty_response_guard.dart';
import 'repetition_guard.dart';
import 'error_classifier.dart';
import 'micro_compaction.dart';
import 'stream_max_lifetime.dart';
import 'interfaces.dart';
import 'models.dart';
import 'context_builder.dart';
import 'compactor.dart';
import 'checkpoints.dart';
import 'context_breakdown.dart';
import 'fast_mode.dart';
import 'image_token_cost.dart';
import 'image_eviction_policy.dart';
import 'message_sanitization.dart';
import 'turn_deadline.dart';
import 'loop_detector.dart';
import 'retry_strategy.dart';
import 'usage_anchor.dart';
import 'edit_loop_guard.dart';
import 'budget_guard.dart';
import 'router.dart';
import 'metrics.dart';
import 'skills.dart';
import 'preflight_gate.dart';
import 'skill_synthesis.dart';
import 'transcript_repair.dart';
import 'turn_liveness.dart';
import 'plan_execute.dart';
import 'trajectory.dart';
import 'trace.dart';
import 'self_consistency.dart';
import 'parallel_tools.dart';
import 'cache_accounting.dart';
import 'adaptive_effort.dart';
import 'tool_result_cache.dart';
import 'prefix_stability.dart';
import 'memory_ingestion.dart';

/// Configuration for the agent loop.
class AgentConfig {
  const AgentConfig({
    this.maxIterations = 12,
    this.maxTokensPerTask = 60000,
    this.maxWallClockSec = 300,
    this.maxToolCalls = 30,
    this.preferredTier,
    this.microCompaction = false,
    this.microCompactionKeepLastExchanges = 2,
    this.streamMaxLifetimeSec = 0,
    this.turnLivenessTimeoutSec = 600,
    this.preflightCompaction = true,
    this.imageEviction = false,
    this.retryWaitCapSec = 90,
    this.iterationWarnRatio,
    this.serviceTier,
    this.fastWindowSec = 60,
    this.reasoningEffort,
    this.strategyRetryAttempts = 1,
    this.planThenExecute = false,
    this.planThenExecuteMaxSteps = 5,
    this.stabilizePrefix = false,
    this.toolResultCache = false,
    this.adaptiveEffort = false,
    this.retryStatusCodes = const <int>[],
  });

  final int maxIterations;
  final int maxTokensPerTask;
  final int maxWallClockSec;
  final int maxToolCalls;

  /// Hermes micro-compaction (`agent/micro_compaction.py`): kompresi bergulir
  /// per-exchange di awal turn. OFF by default — tiap pass menulis ulang
  /// prefix prompt dan memutus provider prompt cache.
  final bool microCompaction;

  /// Exchange terakhir yang selalu tetap panas pada micro-compaction.
  final int microCompactionKeepLastExchanges;

  /// Hermes stream max-lifetime (`agent/stream_max_lifetime.py`): cap
  /// wall-clock total satu attempt stream dalam detik. 0 = off (default).
  final int streamMaxLifetimeSec;

  /// Hermes turn liveness (`agent/turn_liveness.py`): batas tanpa progres
  /// (bukan wall-clock total) dalam detik sebelum stream yang macet
  /// di-abort supaya sesi terbebas. Default 600s menyala seperti Hermes;
  /// 0 = off.
  final int turnLivenessTimeoutSec;

  /// Hermes preflight gate (`agent/turn_preflight_gate.py`): gerbang
  /// tekanan pra-API tiap iterasi — estimasi request penuh, kompresi
  /// preflight saat di atas ambang, blocker progres-tidak-cukup.
  final bool preflightCompaction;

  /// Hermes `evict_stale_outbound_tool_images` (send-path): eviksi gambar
  /// tool-result lama dari SALINAN request saat mendekati limit provider.
  /// Default off — gambar dipertahankan apa adanya bila tak perlu.
  final bool imageEviction;

  /// Hermes `free_tier_cooldown_ends_turn`: cooldown Retry-After (detik)
  /// di atas cap ini mengakhiri turn dengan pesan jelas alih-alih menunggu.
  final int retryWaitCapSec;

  /// Hermes `iteration_budget.py`: rasio (0,1) peringatan sisa iterasi;
  /// null = peringatan off.
  final double? iterationWarnRatio;

  /// Hermes fast mode (`agent/fast_mode.py`): tier default (`agent.
  /// service_tier`) — null = normal. Bounded window (`auto`/`cold`)
  /// diatur [fastWindowSec].
  final String? serviceTier;

  /// Panjang jendela fast bounded (`agent.fast_auto_seconds`, default 60).
  final int fastWindowSec;

  /// Hermes `reasoning_effort.py`: effort default (`agent.reasoning_effort`)
  /// — null = field reasoning TIDAK dikirim ke wire (deviasi sadar: Hermes
  /// menyuntik default medium pada sebagian profil; Tiko fail-open, unset
  /// tetap unset supaya prompt cache dan provider tak-sadari-reasoning
  /// tidak tersentuh).
  final String? reasoningEffort;


  /// When non-null, overrides the router-computed tier for this turn so
  /// callers (team runner, subagent) can pin a per-role model tier instead
  /// of relying on text-based routing only.
  final int? preferredTier;

  /// Fase 52 — S4 (docs/33 §4): jumlah kesempatan ganti-axis saat loop
  /// terdeteksi sebelum turn diakhiri `loop_detected`. Di-clamp 1..3 oleh
  /// [StrategyRetryController]; 0 = off (perilaku lama langsung berhenti).
  final int strategyRetryAttempts;

  /// Token-efficiency Batch C (docs/53): plan-then-execute opt-in di dalam
  /// [AgentLoop] — satu panggilan planner murah menghasilkan rencana
  /// bernomor sebelum loop ReAct dimulai (scaffold mengurangi eksplorasi
  /// tool buta). Default false = perilaku lama tanpa panggilan ekstra.
  final bool planThenExecute;

  /// Batas langkah rencana plan-then-execute (di-clamp 1..12 di loop).
  final int planThenExecuteMaxSteps;

  /// GAP-1b (docs/42): tata ulang deterministik system-volatil agar prefix
  /// prompt stabil di provider prompt cache. OFF by default (mengubah
  /// susunan pesan) — opt-in eksplisit.
  final bool stabilizePrefix;

  /// GAP-4 (docs/42): cache hasil tool read-only. OFF by default; hanya
  /// call yang lolos [toolResultCacheAllowlist] yang memakai cache.
  final bool toolResultCache;

  /// GAP-3 (docs/42): thinking budget adaptif per turn. OFF by default;
  /// saat ON, effort per turn dihitung [AdaptiveEffortController] bila
  /// tidak ada override /reasoning maupun config eksplisit.
  final bool adaptiveEffort;

  /// Kode status HTTP tambahan yang di-retry di provider yang sama sebelum
  /// fallback (docs/67, parity Portkey `retry.on_status_codes`; default
  /// kosong = off — perilaku klasifikasi lama). Kode yang tercantum kejar
  /// jalur backoff yang sama dengan rate limit: satu retry + cooldown.
  final List<int> retryStatusCodes;
}

/// Observed execution of one tool call inside an agent turn. Args are
/// already sanitized by the loop's [ContentSanitizer] when one is wired.
class ToolCallTrace {
  const ToolCallTrace({
    this.callId = '',
    required this.name,
    required this.args,
    required this.isError,
    required this.durationMs,
    this.outputTail,
  });

  final String callId;
  final String name;
  final Map<String, dynamic> args;
  final bool isError;
  final int durationMs;

  /// UI-UX docs/115: Ekor output tool (maks [toolOutputTailMaxChars] karakter
  /// terakhir) dari hasil yang SUDAH disanitasi [ContentSanitizer.toolResult]
  /// — data yang sama yang dilihat model, bukan output mentah. Null bila
  /// hasil kosong/sanitasi membuang semuanya. Untuk tail live `chat.tool`
  /// dan inspeksi run tanpa membuka log.
  final String? outputTail;

  Map<String, dynamic> toJson() => {
        if (callId.isNotEmpty) 'call_id': callId,
        'name': name,
        'args': args,
        'is_error': isError,
        'duration_ms': durationMs,
        if (outputTail != null) 'output_tail': outputTail,
      };
}

/// Batas ekor output tool (docs/115): cukup untuk menilai hasil sekilas,
/// kecil untuk frame WS dan snapshot run.
const int toolOutputTailMaxChars = 400;

/// Ambil [toolOutputTailMaxChars] karakter TERAKHIR dari hasil tersanitasi.
/// Prefix `…` menandai teks terpotong. Fail-open: null/kosong → null.
String? toolOutputTail(String? content) {
  if (content == null) return null;
  if (content.length <= toolOutputTailMaxChars) {
    return content.isEmpty ? null : content;
  }
  return '…${content.substring(content.length - toolOutputTailMaxChars)}';
}

typedef ReplyFn = Future<void> Function(InboundMessage m, String text);
typedef ConfirmFn = Future<bool> Function(ToolCall call, Session session);

/// Core ReAct-style agent loop (ALG-01) with budget, loop detection, and permission gate.
class AgentLoop {
  AgentLoop({
    required this.router,
    required this.contextBuilder,
    required this.compactor,
    required this.gate,
    required this.executor,
    required this.memory,
    required this.reply,
    this.confirm,
    this.config = const AgentConfig(),
    this.workspacePath = '.',
    this.audit,
    this.skillRegistry,
    this.skillsDir = 'skills',
    this.metrics,
    this.taintMark,
    this.isToolParallelSafe,
    this.sanitizer,
    this.sessionStore,
    this.shouldStop,
    this.reflector,
    this.enableReflection = false,
    this.trajectory,
    this.enableSelfConsistency = false,
    this.selfConsistencySamples = 3,
    this.autoReflectOnTools = 3,
    this.usageAnchorStore,
    this.imageTokenCosts,
    this.checkpointStore,
    this.fastMode,
    this.reasoningEffortOverride,
    this.synthLlm,
    this.onCompactionEvent,
    this.skillEval = const SkillEvalConfig(),
    this.editLoopVerify = false,
    this.onTextDelta,
    this.onToolCallStart,
    this.onToolTrace,
    this.egressPolicy,
    this.cacheAccountant,
    this.adaptiveEffortController,
    this.toolResultCacheAllowlist,
    this.toolCacheInstance,
  });

  final Router router;
  final ContextBuilder contextBuilder;
  final Compactor compactor;
  final PermissionGate gate;
  final ToolExecutor executor;
  final MemoryStore memory;
  final ReplyFn reply;
  final ConfirmFn? confirm;

  /// Invoked for every raw model text delta while streaming (P1-4). Callers
  /// that push progressive updates to chat platforms must sanitize each
  /// delta themselves; the final reply still passes through the normal
  /// output guard.
  final void Function(String delta)? onTextDelta;

  /// C4 Chat-UX: dipanggil sebelum tiap tool dalam satu batch mulai dijalankan
  /// (nama saja, tanpa args). Pemanggil memakainya untuk status strip live;
  /// eksekusi paralel berarti urutan antar start tidak dijamin.
  final void Function(ToolCall call)? onToolCallStart;

  /// C4 Chat-UX: dipanggil setelah tiap tool selesai — trace berisi nama,
  /// args tersanitasi, status error, dan durasi. Kegagalan callback TIDAK
  /// diperbolehkan menghentikan turn (pemanggil wajib guard sendiri).
  final void Function(ToolCallTrace trace)? onToolTrace;

  /// Kebijakan egress jaringan per-tool (null = tidak dibatasi). Diteruskan
  /// ke ToolContext agar tool jaringan memverifikasi setiap URL sebelum
  /// request (fail-closed, lihat `EgressPolicy`).
  final EgressPolicy? egressPolicy;

  /// GAP-1 (docs/42): akuntansi prompt-cache provider-side (null = off).
  /// Di-record dari usage asli provider di _observeUsage; tidak mengubah
  /// perilaku turn (additive, fail-open).
  final CacheAccountant? cacheAccountant;

  /// GAP-3 (docs/42): controller effort adaptif; null memakai instance
  /// internal loop (state streak tetap hidup sepanjang umur loop).
  final AdaptiveEffortController? adaptiveEffortController;

  /// GAP-4 (docs/42): allowlist tool yang boleh disajikan/di-cache hasilnya.
  /// Null atau false = tidak ada tool yang di-cache (fail-closed).
  final bool Function(ToolCall call)? toolResultCacheAllowlist;

  /// docs/78 — instance cache hasil tool milik host (null = loop membuat
  /// instance per-turn sendiri). Host yang menyuntikkan instance persisten
  /// mendapat cache lintas turn + bisa membaca `stats()` untuk
  /// observability (`GET /v1/insights`, monitor status).
  final ToolResultCache? toolCacheInstance;

  /// Hermes usage anchor (C5): persistence anchor per sesi (null = anchor
  /// hanya hidup dalam turn). Direkomendasikan di host per-turn — tanpa ini
  /// anchor tidak bertahan lintas turn.
  final UsageAnchorStore? usageAnchorStore;

  /// Hermes image token cost (C7): tabel harga per-gambar yang dipelajari
  /// dari usage nyata provider (null = harga default flat, tanpa kalibrasi).
  final ImageTokenCostStore? imageTokenCosts;

  /// Hermes checkpoints (fase-10): snapshot file SEBELUM mutasi (write_file/
  /// patch_file) sehingga host bisa menyediakan `/undo`. Null = tanpa
  /// checkpoint (mutasi tetap berjalan, tanpa kemampuan undo).
  final CheckpointStore? checkpointStore;

  /// Hermes fast mode (fase-11, `agent/fast_mode.py`): state per sesi —
  /// tier + jendela bounded + model tanpa kapasitas fast. Null = fast mode
  /// off (request normal, tanpa service_tier).
  final FastModeState? fastMode;

  /// Hermes `reasoning_effort.py`: override effort per sesi (dari
  /// `/reasoning <level>`). Null → fallback [AgentConfig.reasoningEffort].
  final String? reasoningEffortOverride;

  final AgentConfig config;
  final String workspacePath;
  final void Function(
    ToolCall call,
    PermissionResult verdict,
    ToolResult result,
  )?
  audit;
  final SkillRegistry? skillRegistry;
  final String skillsDir;
  final Metrics? metrics;

  /// Marks a session after successful output from an external trust boundary.
  final void Function(String sessionId)? taintMark;

  /// Returns true only for tools explicitly audited for parallel execution.
  /// Null defaults every tool to serialized execution.
  final bool Function(ToolCall call)? isToolParallelSafe;

  /// Redacts secrets / neutralises untrusted content at trust boundaries.
  final ContentSanitizer? sanitizer;

  /// Persists each finished turn so history survives restart.
  final SessionStore? sessionStore;
  final bool Function()? shouldStop;
  final Reflector? reflector;
  final bool enableReflection;
  final TrajectoryLogger? trajectory;
  final bool enableSelfConsistency;
  final int selfConsistencySamples;

  /// If >0 and tool count >= this, run reflection even without AGENT_REFLECT.
  final int autoReflectOnTools;

  /// FR-01: optional dedicated LLM used for skill-synthesis reflection.
  /// When null, successful turns are compiled with the heuristic fallback.
  final LlmProvider? synthLlm;

  /// Hermes compaction events: sink record `hermes.compaction` v1 dari
  /// micro-compaction dan kompresi batch/prune turn ini. Never-raises.
  final CompactionEventCallback? onCompactionEvent;

  /// FR-01: S_eval weights and threshold for auto skill drafting.
  final SkillEvalConfig skillEval;

  /// F2 (docs/15 §3) — edit-loop guard: bila aktif, setelah `patch_file`
  /// sukses seluruh tool lain ditahan hingga `verify_project` sukses.
  final bool editLoopVerify;

  /// Explainability payload of the most recent routing decision.
  Map<String, dynamic>? _lastRouteExplain;
  Map<String, dynamic>? get lastRouteExplain => _lastRouteExplain;

  /// Model yang dipilih router untuk turn terakhir (kosong bila tak
  /// diketahui) — dipakai host untuk estimasi biaya usage.
  String? _lastModelUsed;
  String? get lastModelUsed => _lastModelUsed;

  /// GAP-3: effort adaptif yang efektif untuk turn berjalan (null = wire
  /// reasoning tidak diubah). Getter observability untuk host.
  String? get effectiveAdaptiveEffort => _adaptiveEffortForTurn;
  String? _adaptiveEffortForTurn;

  final List<String> _lastToolNames = [];
  /// Actual tools whose adapters ran in this loop (used by golden/e2e tests).
  final List<String> executedToolNames = [];

  /// Real telemetry of the tools executed in the most recent handle() call:
  /// sanitized args, error status, and wall-clock duration per call. Consumed
  /// by the self-learning loop so skills are synthesized from the actual
  /// trajectory instead of name-only placeholders.
  final List<ToolCallTrace> _lastToolTraces = [];
  List<ToolCallTrace> get lastToolCalls => List.unmodifiable(_lastToolTraces);

  /// Slugs of non-draft/non-retired skills whose use was recorded during the
  /// most recent handle() call. Consumed by hosts so user feedback 👍/👎 can
  /// be routed back to the exact skills involved in the turn.
  List<String> _lastSkillsUsed = const [];
  List<String> get lastSkillsUsed => _lastSkillsUsed;

  /// Hermes `iteration_budget.py`: observability budget iterasi turn
  /// terakhir untuk host (usage, peringatan mendekati cap).
  int get iterationsUsed => _budget.iterationsUsed;
  int get iterationsRemaining => _budget.iterationsRemaining;
  bool get iterationNearLimit => _budget.nearLimit;

  /// Total tokens reported by providers during the most recent handle() call.
  int get lastTokensUsed => _budget.tokensUsed;

  /// S20-C: rincian prompt tokens dilaporkan provider pada handle() terakhir.
  int get lastPromptTokens => _budget.promptTokens;

  /// S20-C: rincian completion tokens dilaporkan provider pada handle()
  /// terakhir.
  int get lastCompletionTokens => _budget.completionTokens;
  String? _lastAnswer;

  /// True only when the most recent handle() call completed without a
  /// provider/guardrail/budget failure and produced a final answer.
  bool _lastTurnSucceeded = false;
  bool get lastTurnSucceeded => _lastTurnSucceeded;

  /// Mesin sebab turn berakhir (Hermes `turn_explainers.py`): diisi pada
  /// setiap jalur keluar [handle] — 'completed', 'no_answer', 'stop_requested',
  /// 'cancelled', 'budget_exhausted', 'tool_call_limit', 'provider_error',
  /// 'loop_detected', 'iteration_limit', 'critical_risk', 'no_healthy_provider'.
  String? _lastTurnEndReason;

  /// Hermes error_classifier.py: klasifikasi granular kegagalan API
  /// terakhir turn ini (observability; null bila tidak ada kegagalan).
  ClassifiedError? _lastFailover;

  /// Alasan failover terakhir turn ini (null bila tidak ada error API).
  ClassifiedError? get lastFailover => _lastFailover;


  /// Hermes empty-response guard: deteksi jawaban kosong deterministik dan
  /// budget retry sadar-biaya, direset tiap jawaban non-kosong.
  final EmptyResponseGuard _emptyGuard = EmptyResponseGuard();

  /// Hermes micro-compaction (OFF by default — lihat [AgentConfig
  /// .microCompaction]): kompresi bergulir per-exchange sebelum turn
  /// dimulai. State ringkasan bertahan sepanjang umur loop instance.
  late final MicroCompactor _microCompactor = MicroCompactor(
    enabled: config.microCompaction,
    keepLastExchanges: config.microCompactionKeepLastExchanges,
    onCompactionEvent: onCompactionEvent,
  );
  MicroCompactionStats? get lastMicroCompaction => _microCompactor.last;

  /// Ringkasan bergulir micro-compaction untuk observability host.
  String get microRollingSummary => _microCompactor.rollingSummary;
  String? get lastTurnEndReason => _lastTurnEndReason;

  /// Penjelasan bahasa manusia untuk [lastTurnEndReason] — dipakai host
  /// untuk menjelaskan mengapa sebuah turn berakhir tanpa jawaban final.
  String? get lastTurnEndExplanation {
    switch (_lastTurnEndReason) {
      case 'completed':
        return 'Turn selesai dengan jawaban final.';
      case 'no_answer':
        return 'Model tidak menghasilkan jawaban; coba ulangi permintaan.';
      case 'stop_requested':
        return 'Turn dihentikan oleh sinyal stop host.';
      case 'cancelled':
        return 'Turn dibatalkan atas permintaan.';
      case 'budget_exhausted':
      case 'tool_call_limit':
      case 'iteration_limit':
        return 'Turn berakhir karena batas eksekusi tercapai '
            '($_lastTurnEndReason) sebelum jawaban final terbentuk.';
      case 'provider_error':
        return 'Semua provider gagal merespons; periksa konfigurasi/koneksi.';
      case 'loop_detected':
        return 'Turn dihentikan karena pola tool call berulang terdeteksi.';
      case 'critical_risk':
        return 'Permintaan ditolak guardrail (risiko critical).';
      case 'no_healthy_provider':
        return 'Tidak ada provider sehat (circuit breaker terbuka).';
      case 'billing_error':
        return 'Turn dihentikan: provider menolak karena billing/kuota.';
      default:
        return null;
    }
  }

  /// Path file yang berhasil ditulis turn ini (write_file/patch_file sukses).
  final Set<String> _fileMutationsOk = {};
  /// Path file yang seluruh percobaan penulisannya gagal pada turn ini.
  final Set<String> _fileMutationsFailed = {};
  final Map<String, bool> _fileMutationExpectsFile = {};

  /// Final answer text of the most recent handle() call, after output
  /// sanitization. Null when the turn failed or produced no answer.
  String? get lastAnswer => _lastAnswer;

  final _loopDetector = LoopDetector();

  /// Fase 52 — S4 retry ganti kelas strategi (docs/33 §4). `late final`
  /// agar initializer boleh membaca [AgentConfig.strategyRetryAttempts].
  late final _strategyRetry =
      StrategyRetryController(attempts: config.strategyRetryAttempts);
  final _budget = BudgetGuard();

  /// Hermes fase-23: deadline monotonik turn aktif (off bila budget 0).
  TurnDeadline _deadline = TurnDeadline.off();

  /// Hermes preflight gate: state per-turn, di-reset pada handle().
  PreflightGate? _preflight;

  /// Hermes usage anchor (C5): pengukuran nyata provider terakhir + posisi
  /// transcript yang dihargai; di-capture tiap respons dan dipersist per
  /// sesi via [usageAnchorStore]. Loop dibangun per-turn di host — anchor
  /// dipulihkan (dengan validasi fingerprint prefix) di request pertama.
  UsageAnchor? _usageAnchor;

  /// Harga token per-gambar terikat turn (C7): hasil kalibrasi runtime
  /// meng-override tabel yang dipelajari sampai turn berakhir.
  int? _imageCostOverride;

  /// Sesi yang sedang diproses (untuk persist/pulih anchor).
  String? _currentSessionId;

  /// Tekanan konteks ber-anchoring pass preflight TERAKHIR turn ini
  /// (null bila tidak pernah anchored). Getter host untuk observability.
  int? _lastAnchoredPressure;
  int? get lastAnchoredPressureTokens => _lastAnchoredPressure;

  /// Anchor usage aktif turn ini (null = belum ada / sudah kedaluwarsa).
  UsageAnchor? get usageAnchor => _usageAnchor;

  /// Hermes checkpoints (fase-10): snapshot file pre-mutasi turn berjalan
  /// (batch berurutan); host mendorongnya ke ledger per sesi untuk `/undo`.
  List<FileCheckpoint> _turnCheckpoints = const [];

  /// Hermes fase-11 fast mode: tier wire yang terlampir pada request
  /// terakhir + model tujuannya — dipakai untuk menandai model tanpa
  /// kapasitas fast saat rate limit menghantam request ber-tier.
  String? _fastTierAttached;
  String? _fastTierModel;
  List<FileCheckpoint> get lastTurnCheckpoints => _turnCheckpoints;

  /// Hermes context breakdown (fase-10): breakdown kategori konteks turn
  /// terakhir (system/tools/percakapan/gambar + occupancy anchored).
  ContextBreakdownResult? _lastContextBreakdown;
  ContextBreakdownResult? get lastContextBreakdown => _lastContextBreakdown;

  /// Rencana scaffold plan-then-execute turn terakhir (Batch C, docs/53);
  /// null bila knob off, turn tanpa tool, atau planner gagal (fail-open).
  String? _lastPlan;
  String? get lastPlan => _lastPlan;

  final _editGuard = EditLoopGuard();

  /// GAP-4 (docs/42): cache hasil tool read-only turn ini; null = off.
  /// docs/78: instance host (persisten lintas turn) dipakai bila disuntik.
  ToolResultCache? get toolResultCache => _toolResultCache;
  late final ToolResultCache? _toolResultCache = toolCacheInstance ??
      (config.toolResultCache ? ToolResultCache() : null);

  /// GAP-3 (docs/42): controller default bila host tidak menyuntikkan;
  /// dipakai juga untuk observeTurn() di akhir handle().
  final AdaptiveEffortController _defaultAdaptiveEffort =
      AdaptiveEffortController();

  /// Cooperative cancellation token for the turn currently being handled.
  /// Hosts call [cancelTurn] (from a stop button, gateway command, or team
  /// orchestrator) to abandon the turn at the next iteration/tool boundary.
  CancellationToken? _turnCancel;

  /// Cancels the turn currently being handled by this loop, if any.
  void cancelTurn() => _turnCancel?.cancel();

  Future<void> handle(
    InboundMessage m,
    Session session, {
    CancellationToken? cancelToken,
    String? preferredProviderId,
    LlmProvider? preferredLlm,
  }) async {
    _lastToolNames.clear();
    executedToolNames.clear();
    _lastToolTraces.clear();
    _lastSkillsUsed = const [];
    _lastAnswer = null;
    _lastTurnSucceeded = false;
    _lastTurnEndReason = null;
    _fileMutationsOk.clear();
    _fileMutationsFailed.clear();
    _fileMutationExpectsFile.clear();
    _editGuard.reset();
    _strategyRetry.reset();
    final cancel = _turnCancel = cancelToken ?? CancellationToken();
    final trace = TraceContext();
    trace.span('start');

    late final RouteDecision route;
    try {
      route = await router.route(
        m.text,
        session,
        preferredTier: config.preferredTier,
        preferredProviderId: preferredProviderId,
        needsVision: m.attachments.any((a) => a.type == 'image'),
      );
    } on NoHealthyProviderException {
      _lastTurnEndReason = 'no_healthy_provider';
      await reply(
        m,
        'Semua provider AI sedang tidak tersedia (circuit breaker terbuka). '
        'Periksa koneksi/kuota provider atau coba lagi setelah jeda pemulihan.',
      );
      return;
    }
    _lastRouteExplain = route.toJson();
    // GAP-3 (docs/42): hitung effort adaptif untuk turn ini (opt-in).
    _adaptiveEffortForTurn = null;
    if (config.adaptiveEffort) {
      try {
        final controller = adaptiveEffortController ?? _defaultAdaptiveEffort;
        _adaptiveEffortForTurn = controller.effortForTurn(
          AdaptiveEffortSignals(
            complexity: route.complexity,
            needTools: route.needTools,
            loopDetectedLastTurn: _lastTurnEndReason == 'loop_detected',
            errorCountLastTurn:
                _lastToolTraces.where((t) => t.isError).length,
          ),
        );
      } catch (_) {} // best-effort + fail-open: adaptasi gagal = perilaku lama
    }
    final routeModel = route.model;
    if (routeModel != null && routeModel.isNotEmpty) {
      _lastModelUsed = routeModel;
    }
    if (route.risk == 'critical') {
      _lastTurnEndReason = 'critical_risk';
      router.releaseProbe(route.providerId);
      await reply(m, 'Permintaan ditolak oleh guardrail (risiko critical).');
      return;
    }
    late final AgentContext initialContext;
    try {
      initialContext = await contextBuilder.build(session, m, route);
    } catch (_) {
      router.releaseProbe(route.providerId);
      rethrow;
    }
    var ctx = initialContext;
    var activeLlm = preferredLlm ?? route.llm;
    var activeProviderId =
        route.providerId.isEmpty ? route.llm.id : route.providerId;
    // Fase-10: pulihkan anchor tersimpan sejak awal turn (validasi prefix)
    // supaya breakdown konteks & preflight pertama sudah ber-anchoring.
    _usageAnchor ??= _restoreUsageAnchor(initialContext);
    try {
      _lastContextBreakdown = ContextBreakdown.compute(
        initialContext,
        anchor: _usageAnchor,
        imageCost: _boundImageCost(activeLlm),
      );
    } catch (_) {} // best-effort: breakdown bukan keharusan turn
    if (config.microCompaction) {
      try {
        ctx = await _microCompactor.maybeMicroCompact(
          ctx,
          summarizer: synthLlm,
        );
      } catch (_) {} // best-effort: fail-open: kompresi gagal ≠ turn gagal
    }

    final sw = Stopwatch()..start();
    var success = true;
    var initialProviderAttempted = false;

    try {
      _budget.reset(
        maxIterations: config.maxIterations,
        maxTokens: config.maxTokensPerTask,
        maxWallClockSec: config.maxWallClockSec,
        maxToolCalls: config.maxToolCalls,
      );
      _budget.warnRatio = config.iterationWarnRatio;
      // Hermes fase-23 (turn deadline monotonik): sisa-waktu turn dihitung
      // Stopwatch (bebas lompatan jam) dan dicek sebelum ronde tool baru.
      _deadline = config.maxWallClockSec > 0
          ? TurnDeadline(Duration(seconds: config.maxWallClockSec))
          : TurnDeadline.off();
      _preflight = PreflightGate(enabled: config.preflightCompaction);
      _currentSessionId = session.id;
      _imageCostOverride = null;
      _lastAnchoredPressure = null;
      _turnCheckpoints = const [];
      // Hermes fase-11 (fast_mode): buka (atau tolak) jendela fast di batas
      // user turn — `cold` hanya turn pertama tanpa riwayat pra-turn.
      _fastTierAttached = null;
      _fastTierModel = null;
      final fm = fastMode;
      if (fm != null) {
        fm.window = Duration(
          seconds: config.fastWindowSec > 0
              ? config.fastWindowSec
              : defaultFastWindowSec,
        );
        final msgs = initialContext.messages;
        final prior = (msgs.isNotEmpty && msgs.last.role == 'user')
            ? msgs.sublist(0, msgs.length - 1)
            : msgs;
        fm.beginTurn(prior);
      }

      // Token-efficiency Batch C (docs/53) — plan-then-execute opt-in:
      // satu panggilan planner murah (auxiliary LLM bila tersedia) membuat
      // rencana bernomor sebelum loop ReAct; scaffold mengurangi eksplorasi
      // tool buta (ReWOO/plan-execute research). Fail-open: kegagalan rencana
      // tidak pernah menggagalkan turn. Hanya turn berbutuh tool
      // (route.needTools) yang dibebani overhead panggilan ekstra.
      if (config.planThenExecute &&
          route.needTools &&
          !cancel.isCancelled &&
          shouldStop?.call() != true) {
        try {
          final steps = await PlanExecute(synthLlm ?? activeLlm).plan(
            m.text,
            maxSteps: config.planThenExecuteMaxSteps.clamp(1, 12).toInt(),
          );
          if (steps.isNotEmpty) {
            final scaffold = StringBuffer(
              '[RENCANA] draf langkah awal (boleh disesuaikan saat '
              'eksekusi; jangan mengulang rencana ini di jawaban):',
            );
            for (var s = 0; s < steps.length; s++) {
              scaffold
                ..write('\n${s + 1}. ')
                ..write(steps[s]);
            }
            _lastPlan = scaffold.toString();
            ctx = AgentContext(
              messages: [
                ...ctx.messages,
                ChatMessage(role: 'system', content: _lastPlan!),
              ],
              tools: ctx.tools,
              session: ctx.session,
              systemPrompt: ctx.systemPrompt,
              toolFilter: ctx.toolFilter,
            )..recentToolCalls.addAll(ctx.recentToolCalls);
          }
        } catch (_) {} // best-effort: rencana gagal ≠ turn gagal
      }

      agentLoop:
      for (var i = 0; i < config.maxIterations; i++) {
        if (shouldStop?.call() == true) {
          _lastTurnEndReason = 'stop_requested';
          await reply(m, 'Tugas dihentikan (stop).');
          success = false;
          break;
        }
        if (cancel.isCancelled) {
          _lastTurnEndReason = 'cancelled';
          success = false;
          try {
            await reply(m, 'Turn dibatalkan atas permintaan.');
          } catch (_) {} // best-effort
          break agentLoop;
        }
        if (_budget.exceeded) {
          _lastTurnEndReason = 'budget_exhausted';
          await reply(m, 'Budget habis (${_budget.reason}). Berhenti.');
          success = false;
          break;
        }

        final callSw = Stopwatch()..start();
        initialProviderAttempted = true;
        var resp = await _requestLlm(ctx, activeLlm);
        var isErr = resp.finishReason == 'error';
        final attemptedProviders = <String>{activeProviderId};
        if (isErr && resp.errorCode == llmErrorCodeTurnLiveness) {
          // Hermes turn_liveness: stream macet tanpa progres di-abort agar
          // sesi terbebas — TIDAK diikuti fallback chain (provider lain
          // besar kemungkinan macet dengan cara yang sama).
          _lastTurnEndReason = turnEndReasonLivenessAbort;
          success = false;
          try {
            await reply(
              m,
              turnLivenessAbortMessage(config.turnLivenessTimeoutSec),
            );
          } catch (_) {} // best-effort
          break agentLoop;
        }
        if (isErr) {
          // Klasifikasi + recovery chain satu kali di provider yang sama
          // (Hermes turn_recovery/turn_overflow): overflow → kompres konteks
          // lalu retry; rate limit → backoff lalu retry; billing → terminal.
          final err = ApiErrorClassifier.classify(
            code: resp.errorCode,
            message: resp.errorMessage ?? resp.text,
          );
          // Hermes error_classifier.py: taksonomi granular + recovery hints
          // untuk observability (additive — perilaku recovery existing
          // tidak berubah).
          _lastFailover = ApiErrorClassifierFailureTaxonomy.classifyFailure(
            code: resp.errorCode,
            message: resp.errorMessage ?? resp.text,
          );
          if (err.terminal) {
            _lastTurnEndReason = 'billing_error';
            success = false;
            await reply(
              m,
              'Permintaan ditolak provider (billing/kuota). '
              'Periksa langganan atau kuota akun, lalu coba lagi.',
            );
            break agentLoop;
          }
          // docs/67 (parity Portkey retry.on_status_codes): kode status
          // tambahan dari config di-retry di provider sama (jalur backoff
          // rate limit) sebelum fallback — default kosong = perilaku lama.
          final extraRetryable = err.statusCode != null &&
              config.retryStatusCodes.contains(err.statusCode);
          if (err.retrySameProvider || extraRetryable) {
            if (err.kind == ApiErrorKind.overflow) {
              try {
                ctx = await compactor.maybeCompact(
                  ctx,
                  llmOverride: activeLlm,
                  trigger: 'overflow',
                );
                ctx = compactor.pruneToolResults(ctx);
              } catch (_) {} // recovery best-effort
            } else {
              // Hermes free_tier_cooldown_ends_turn + retry_utils: cooldown
              // Retry-After di atas cap diakhiri dengan pesan jelas alih-
              // alih menunggu; di bawah cap → backoff singkat + cooldown
              // eksplisit supaya fallback chain melewatinya.
              final retryAfter =
                  ApiErrorClassifier.retryAfterSecondsFrom(
                code: resp.errorCode,
                message: resp.errorMessage ?? resp.text,
              );
              if (retryAfter != null &&
                  retryAfter > config.retryWaitCapSec) {
                router.setCooldown(
                  activeProviderId,
                  Duration(seconds: retryAfter),
                );
                _lastTurnEndReason = 'cooldown_ends_turn';
                success = false;
                try {
                  await reply(
                    m,
                    'Provider $activeProviderId kena rate limit dengan '
                    'cooldown ${retryAfter}s — menunggu tidak praktis, '
                    'turn diakhiri. Coba lagi nanti.',
                  );
                } catch (_) {} // best-effort
                break agentLoop;
              }
              await Future<void>.delayed(_rateLimitBackoff);
              router.setCooldown(
                activeProviderId,
                retryAfter != null
                    ? Duration(seconds: retryAfter)
                    : Duration(
                        milliseconds: _rateLimitBackoff.inMilliseconds),
              );
            }
            // Hermes fase-11 (mark_fast_mode_unavailable): 429 pada request
            // ber-tier fast → model ditandai tanpa kapasitas fast, retry
            // sekali di tier normal (deviasi: deteksi header limit=0 tidak
            // bisa di-port — provider Tiko tidak mengekspos header error).
            if (err.kind == ApiErrorKind.rateLimit &&
                _fastTierAttached != null) {
              fastMode?.markUnavailable(_fastTierModel);
            }
            resp = await _requestLlm(ctx, activeLlm);
            isErr = resp.finishReason == 'error';
          }
        }
        if (isErr) {
          router.recordFailure(activeProviderId, resp.text);
          // Walk the configured fallback chain, trying every eligible provider
          // at most once for this request. One failure must not be double-counted.
          while (isErr && attemptedProviders.length < router.providers.length) {
            final next = router.nextFallback(
              route,
              activeProviderId,
              exclude: attemptedProviders,
            );
            if (next == null) break;
            activeLlm = next;
            activeProviderId = next.id;
            attemptedProviders.add(activeProviderId);
            final fallbackSw = Stopwatch()..start();
            resp = await _requestLlm(ctx, activeLlm);
            isErr = resp.finishReason == 'error';
            if (isErr) {
              router.recordFailure(activeProviderId, resp.text);
            } else {
              router.recordSuccess(
                activeProviderId,
                fallbackSw.elapsedMilliseconds.toDouble(),
              );
            }
          }
        } else {
          router.recordSuccess(
            activeProviderId,
            callSw.elapsedMilliseconds.toDouble(),
          );
        }
        if (isErr) {
          _lastTurnEndReason = 'provider_error';
          success = false;
          await reply(m, 'Provider gagal merespons dan tidak ada fallback yang berhasil. Periksa konfigurasi atau koneksi provider.');
          break agentLoop;
        }
        _budget.addTokens(resp.usage);
        _budget.tickIteration();

        if (resp.toolCalls.isEmpty) {
          // Hermes empty-response guard: jawaban kosong tanpa penanda
          // (refusal yang diproxy) di-retry terbatas di provider yang sama
          // sebelum menyerah; dua kosong deterministik → langsung menyerah
          // (fallback chain tinggal satu langkah di turn berikutnya).
          if (resp.text.trim().isEmpty) {
            _recordEmptyAttempt(resp, activeProviderId);
            final budget = _emptyGuard.retryBudget();
            while (!_emptyGuard.deterministicEmpty &&
                _emptyGuard.attempts <= budget) {
              resp = await _requestLlm(ctx, activeLlm);
              if (resp.toolCalls.isNotEmpty || resp.text.trim().isNotEmpty) {
                break;
              }
              _recordEmptyAttempt(resp, activeProviderId);
            }
          } else {
            _emptyGuard.reset();
          }
          var ans = resp.text.trim().isEmpty
              ? '(tidak ada jawaban)'
              : resp.text;
          _lastTurnEndReason =
              resp.text.trim().isEmpty ? 'no_answer' : 'completed';
          if (ans == '(tidak ada jawaban)') {
            success = false;
            _emptyGuard.reset();
          }
          ans = sanitizer?.output(ans) ?? ans;
          // Hermes turn-explainer (footer verifikasi mutasi): beri tahu model
          // dan user ketika mutasi file yang diklaim tidak benar-benar terjadi
          // di disk. Best-effort — footer tidak pernah menggagalkan jawaban.
          ans = _withMutationFooter(ans);
          if (enableSelfConsistency) {
            try {
              final sc = SelfConsistency(
                activeLlm,
                samples: selfConsistencySamples,
              );
              final voted = await sc.answer(messages: ctx.messages);
              if (voted.trim().isNotEmpty) ans = voted.trim();
            } catch (_) {} // best-effort
          }
          ans = sanitizer?.output(ans) ?? ans;
          // Hermes repetition guard: jawaban final yang degenerate menjadi
          // loop repetisi runaway tidak dikirim apa adanya — user menerima
          // penjelasan potongan yang jelas, bukan 60k karakter echo. Watch
          // stream juga menandai finishReason 'repetition_loop' saat loop
          // terdeteksi selesai streaming.
          if (resp.finishReason == 'repetition_loop' ||
              (ans.length >= stopPathMinChars && isRunawayRepetition(ans))) {
            ans = repetitionLoopInterrupted;
            success = false;
            _lastTurnEndReason = 'repetition_loop';
          }
          _lastAnswer = ans;
          await reply(m, ans);
          break;
        }

        // Permission phase (sequential — may need user confirm)
        final allowed = <ToolCall>[];
        final denied =
            <({ToolCall call, ToolResult result, PermissionResult verdict})>[];
        final pendingResults = <({ToolCall call, ToolResult result})>[];
        for (final received in resp.toolCalls) {
          // Normalize to a mutable args map: the approval path injects a
          // capability token into call.args, and provider models may emit
          // const (unmodifiable) maps.
          final call = ToolCall(
            id: received.id,
            name: received.name,
            args: Map<String, dynamic>.from(received.args),
            thoughtSignature: received.thoughtSignature,
          );
          if (_deadline.isExpired) {
            _lastTurnEndReason = 'deadline';
            await reply(m, 'Batas waktu turn tercapai. Berhenti.');
            success = false;
            break agentLoop;
          }
          if (_budget.toolCallsExceeded) {
            _lastTurnEndReason = 'tool_call_limit';
            await reply(m, 'Batas tool call tercapai. Berhenti.');
            success = false;
            break agentLoop;
          }
          // Fase 52 — S4: retry dengan signature yang sama seperti loop
          // yang sedang diwajibkan berubah ditolak sebelum eksekusi; jika
          // model terus mengulang setelah penolakan, turn diakhiri
          // deterministik (fallback perilaku lama).
          final strategyRejection = _strategyRetry.rejectionFor(call);
          if (strategyRejection != null) {
            final rejected = ToolResult(
              callId: call.id,
              content: strategyRejection,
              isError: true,
            );
            metrics?.recordTool(error: true);
            success = false;
            pendingResults.add((call: call, result: rejected));
            if (_strategyRetry.registerRejectedRepeat()) {
              _lastTurnEndReason = 'loop_detected';
              await reply(
                m,
                'Loop terdeteksi (retry identik ditolak, axis tidak '
                    'berubah). Berhenti.',
              );
              break agentLoop;
            }
            continue;
          }
          var verdict = await gate.check(call, session);
          if (verdict.verdict == PermissionVerdict.needsConfirm) {
            final ok = confirm != null ? await confirm!(call, session) : false;
            if (!ok) {
              verdict = const PermissionResult(
                PermissionVerdict.denied,
                reason: 'user rejected',
              );
            } else {
              final again = await gate.check(call, session);
              verdict = again.verdict == PermissionVerdict.allowed
                  ? again
                  : PermissionResult(
                      PermissionVerdict.denied,
                      reason: again.reason ??
                          'approval could not be validated by the policy gate',
                    );
            }
          }
          if (editLoopVerify &&
              verdict.verdict == PermissionVerdict.allowed &&
              _editGuard.intercept(call) != null) {
            // F2 edit-loop guard: tool lain ditahan sebelum eksekusi; model
            // menerima hasil error dan dapat memulihkan dengan verify_project.
            final result = _editGuard.intercept(call)!;
            denied.add(
              (
                call: call,
                result: result,
                verdict: const PermissionResult(
                  PermissionVerdict.denied,
                  reason: 'edit-loop guard menunggu verify_project',
                ),
              ),
            );
            audit?.call(
              call,
              const PermissionResult(
                PermissionVerdict.denied,
                reason: 'edit-loop guard menunggu verify_project',
              ),
              result,
            );
            metrics?.recordTool(error: true);
            pendingResults.add((call: call, result: result));
          } else if (verdict.verdict == PermissionVerdict.allowed) {
            // Capability is validated and consumed by the gate; it must not
            // reach tool adapters, tool output, or persisted execution traces.
            // Copy the args instead of mutating them: a ToolCall may carry a
            // const (unmodifiable) map, which rejects remove() at runtime.
            final sanitizedArgs = Map<String, dynamic>.from(call.args)
              ..remove('_capability_id');
            allowed.add(
              ToolCall(
                id: call.id,
                name: call.name,
                args: sanitizedArgs,
                thoughtSignature: call.thoughtSignature,
              ),
            );
          } else {
            success = false;
            final result = ToolResult.denied(verdict);
            denied.add((call: call, result: result, verdict: verdict));
            audit?.call(call, verdict, result);
            metrics?.recordTool(error: true);
            pendingResults.add((call: call, result: result));
          }
        }

        // Execute allowed tools in parallel. The batch races the turn's
        // cancellation token: a cancelled turn stops waiting on tool results
        // (cooperative — long-running tools also observe the token via
        // ToolContext.cancelToken and should stop early on their own).
        for (final call in allowed) {
          onToolCallStart?.call(call);
        }
        // Hermes checkpoints (fase-10): snapshot file pre-mutasi SEBELUM
        // eksekusi batch — /undo memulihkan keadaan pra-turn. Fail-open:
        // snapshot gagal tidak pernah memblokir tool.
        final cpStore = checkpointStore;
        if (cpStore != null && allowed.isNotEmpty) {
          try {
            final batch = cpStore.snapshotBatch(
              workspacePath,
              [
                for (final call in allowed)
                  if (_mutationToolNames.contains(call.name))
                    for (final path in _mutationPaths(call))
                      (call.name, path),
              ],
            );
            if (batch.isNotEmpty) {
              _turnCheckpoints = [..._turnCheckpoints, ...batch];
            }
          } catch (_) {} // best-effort
        }
        // GAP-4 (docs/42): bungkus executor dengan cache hasil tool
        // read-only (default off; hanya call ber-allowlist yang kena).
        final runner = ParallelToolRunner(
          (_toolResultCache != null)
              ? CachedToolExecutor(
                  executor,
                  cache: _toolResultCache,
                  isCacheable: toolResultCacheAllowlist,
                )
              : executor,
        );
        final executed = await cancel.guard(
          runner.runAll(
            allowed,
            ToolContext(
              session: session,
              workspacePath: workspacePath,
              cancelToken: cancel,
              egress: egressPolicy,
            ),
            parallel: allowed.length > 1,
            isParallelSafe: isToolParallelSafe,
          ),
        );
        for (final item in executed) {
          final call = item.call;
          final result = item.result;
          final verdict = const PermissionResult(PermissionVerdict.allowed);
          audit?.call(call, verdict, result);
          metrics?.recordTool(error: result.isError);
          if (editLoopVerify) _editGuard.observe(call.name, result.isError);
          if (result.isError) success = false;
          _lastToolNames.add(call.name);
          executedToolNames.add(call.name);
          // docs/115: hasil disanitasi dulu agar ekor output pada trace
          // memakai konten yang sama dengan yang diteruskan ke model.
          final safeResult = sanitizer == null
              ? result
              : ToolResult(
                  callId: result.callId,
                  content: sanitizer!.toolResult(call, result.content),
                  isError: result.isError,
                  durationMs: result.durationMs,
                  discoveredTools: result.discoveredTools,
                );
          final trace = ToolCallTrace(
            callId: call.id,
            name: call.name,
            args: sanitizer?.sanitizeArgs(call.args) ??
                Map<String, dynamic>.of(call.args),
            isError: result.isError,
            durationMs: result.durationMs ?? 0,
            outputTail: toolOutputTail(safeResult.content),
          );
          _lastToolTraces.add(trace);
          onToolTrace?.call(trace);
          if (!result.isError && ToolTrust.isExternalTaintSource(call.name)) {
            taintMark?.call(session.id);
          }
          _budget.tickToolCall();
          pendingResults.add((call: call, result: safeResult));
          _recordFileMutation(call, result);
        }
        ctx = ctx.withToolResults(
          _orderedToolResults(resp.toolCalls, pendingResults),
        );
        if (_loopDetector.isLooping(ctx.recentToolCalls)) {
          // Fase 52 — S4: sebelum berhenti, beri SATU reprompt wajib
          // ganti-axis (tool/dekomposisi/abstraksi/eskalasi). Signature
          // yang sama tidak pernah diberi dua kesempatan.
          final loopSignature = ctx.recentToolCalls.isEmpty
              ? ''
              : StrategyRetryController.callSignature(
                  ctx.recentToolCalls.last,
                );
          if (_strategyRetry.shouldOfferChange(loopSignature)) {
            final nudge = _strategyRetry.demandChange(loopSignature);
            ctx = AgentContext(
              messages: [
                ...ctx.messages,
                ChatMessage(role: 'system', content: nudge),
              ],
              tools: ctx.tools,
              session: ctx.session,
              systemPrompt: ctx.systemPrompt,
              toolFilter: ctx.toolFilter,
            )..recentToolCalls.addAll(ctx.recentToolCalls);
            continue agentLoop;
          }
          _lastTurnEndReason = 'loop_detected';
          await reply(m, 'Loop terdeteksi (tool+args sama ≥3×). Berhenti.');
          success = false;
          break agentLoop;
        }

        // Kompresi konteks memakai LLM aktif turn ini sebagai peringkas
        // (fallback heuristic naive bila call gagal) sehingga sesi panjang
        // tidak pernah membawa transkrip penuh ke provider berikutnya.
        ctx = await compactor.maybeCompact(ctx, llmOverride: activeLlm);
        // Proactive tool-result prune (Hermes): hasil tool lama yang besar
        // diganti stub tanpa LLM — jauh lebih murah daripada kompresi penuh.
        ctx = compactor.pruneToolResults(ctx);
        // Scaffolding kompresi aktif (R5): nudge sistem berkala agar model
        // menjaga konteks ramping — LLM tidak cost-aware tanpa pengingat.
        final nudge =
            compactor.consumeProgressNudge(ctx.recentToolCalls.length);
        if (nudge != null) {
          ctx = AgentContext(
            messages: [
              ...ctx.messages,
              ChatMessage(role: 'system', content: nudge),
            ],
            tools: ctx.tools,
            session: ctx.session,
            systemPrompt: ctx.systemPrompt,
            toolFilter: ctx.toolFilter,
          )..recentToolCalls.addAll(ctx.recentToolCalls);
        }
      }

      // Loop for selesai tanpa jawaban final (iterasi habis).
      if (_lastAnswer == null && _lastTurnEndReason == null) {
        _lastTurnEndReason = 'iteration_limit';
      }

    } on OperationCancelledException {
      success = false;
      _lastAnswer = null;
      _lastTurnEndReason ??= 'cancelled';
      try {
        await reply(m, 'Turn dibatalkan atas permintaan.');
      } catch (_) {} // best-effort
    } finally {
      // A route can reserve a half-open probe before execution begins. If the
      // loop exits before the first provider call (including an exception in
      // budget/stop handling), release it so the next request can probe.
      if (!initialProviderAttempted) router.releaseProbe(route.providerId);
    }

    // A run that exhausts its iteration budget without a final answer is
    // incomplete. Do not count it as a successful use of a skill.
    if (_lastAnswer == null) success = false;
    _lastTurnSucceeded = success;

    // optional reflection (ALG-03)
    final shouldReflect =
        reflector != null &&
        _lastAnswer != null &&
        (enableReflection ||
            (autoReflectOnTools > 0 &&
                _lastToolNames.length >= autoReflectOnTools));
    if (shouldReflect) {
      try {
        final r = await reflector!.reflect(
          goal: m.text,
          answer: _lastAnswer!,
          toolTrace: _lastToolNames,
        );
        if (r.revision != null && r.revision!.trim().isNotEmpty) {
          await reply(m, r.revision!);
          _lastAnswer = r.revision;
        }
      } catch (e) {
        stderr.writeln('agent_loop: refleksi/revision gagal: $e');
      }
    }

    final answer = _lastAnswer;
    if (answer != null) {
      try {
        await sessionStore?.appendTurn(
          session.id,
          user: m.text,
          assistant: answer,
          tools: List<String>.from(_lastToolNames),
          provider: activeProviderId,
          model: _modelFor(route, activeLlm),
        );
        await memory.addMessage(
          Message(sessionId: session.id, role: 'user', content: m.text),
        );
        await memory.addMessage(
          Message(sessionId: session.id, role: 'assistant', content: answer),
        );
      } catch (error) {
        stderr.writeln('agent_loop: gagal menyimpan riwayat sesi: $error');
      }
    }
    final explicitMemory = explicitMemoryAssertion(m.text);
    if (explicitMemory != null) {
      try {
        await memory.upsertFact(Fact(
          id: '',
          text: explicitMemory,
          kind: 'preference',
          importance: 0.8,
          sourceSession: session.id,
          ownerKey: session.userKey,
          createdAt: DateTime.now().toUtc(),
          provenance: Provenance.user,
          confidence: 0.9,
          state: 'active',
        ));
      } catch (error) {
        stderr.writeln('agent_loop: gagal menyimpan memori eksplisit: $error');
      }
    } else if (requestsMemoryResult(m.text)) {
      final hasMemoryCandidate = _lastToolTraces.any(
        (trace) =>
            trace.name == 'memory_add' &&
            !trace.isError &&
            !isMemoryCommandLike(trace.args['text'] as String? ?? ''),
      );
      final candidate = answer == null ? null : memoryCandidateFromAnswer(answer);
      if (!hasMemoryCandidate && candidate != null) {
        try {
          await memory.upsertFact(Fact(
            id: '',
            text: candidate,
            kind: 'fact',
            importance: 0.5,
            sourceSession: session.id,
            ownerKey: session.userKey,
            createdAt: DateTime.now().toUtc(),
            provenance: Provenance.agent,
            confidence: 0.3,
            ttlDays: 14,
            state: 'pending',
          ));
        } catch (error) {
          stderr.writeln('agent_loop: gagal menyimpan kandidat hasil memori: $error');
        }
      }
    }
    await memory.afterTurn(session);
    final usedSkills = <String>[];
    for (final skill in skillRegistry?.match(m.text) ?? const <Skill>[]) {
      if (skill.status != SkillStatus.draft && skill.status != SkillStatus.retired) {
        skillRegistry?.recordUse(skill.slug, success: success);
        usedSkills.add(skill.slug);
      }
    }
    // docs/106: skill yang dimuat model via tool `use_skill` juga dihitung —
    // trigger-match di atas tidak menangkap pilihan eksplisit model saat
    // trigger substring tidak ada di teks user. Slug dari trace argumen
    // (sudah disanitasi); fail-closed terhadap lifecycle yang sama.
    final explicitlyLoaded = <String>{
      for (final trace in _lastToolTraces)
        if (trace.name == 'use_skill')
          (trace.args['slug'] as String?)?.trim() ?? '',
    }..removeWhere((slug) => slug.isEmpty);
    for (final slug in explicitlyLoaded) {
      if (usedSkills.contains(slug)) continue;
      final skill = skillRegistry?.get(slug);
      if (skill != null &&
          skill.status != SkillStatus.draft &&
          skill.status != SkillStatus.retired) {
        skillRegistry?.recordUse(slug, success: success);
        usedSkills.add(slug);
      }
    }
    _lastSkillsUsed = List.unmodifiable(usedSkills);
    // FR-01 (closed-loop self-learning): compile a successful multi-tool
    // turn into a reusable SKILL.md draft when S_eval >= threshold.
    final registry = skillRegistry;
    if (registry != null) {
      final sEval = SkillSynthesis.evalScore(
        success: success,
        toolCalls: _lastToolNames.toSet().length,
        tokensUsed: _budget.tokensUsed,
        config: skillEval,
      );
      if (sEval >= skillEval.threshold) {
        try {
          final knownTools = {for (final s in ctx.tools) s.name};
          Skill? skill;
          final synth = synthLlm;
          if (synth != null) {
            skill = await SkillSynthesis.synthesizeDraft(
              llm: synth,
              goal: m.text,
              outcome: _lastAnswer ?? '',
              tools: _lastToolNames.toSet().toList(),
              skillsDir: skillsDir,
              knownTools: knownTools,
            );
          }
          skill ??= await SkillSynthesis.naiveDraft(
            goal: m.text,
            tools: _lastToolNames.toSet().toList(),
            skillsDir: skillsDir,
            knownTools: knownTools,
          );
          if (skill != null) {
            skill.status = SkillStatus.draft;
            registry.register(skill);
          }
        } catch (_) {
          // synthesis is best-effort; never fails the delivered answer
        }
      }
    }
    // GAP-3 (docs/42): umpan balik hasil turn ke controller adaptif.
    try {
      (adaptiveEffortController ?? _defaultAdaptiveEffort).observeTurn(
        loopDetected: _lastTurnEndReason == 'loop_detected',
        errors: _lastToolTraces.where((t) => t.isError).length,
      );
    } catch (_) {} // best-effort: observability tidak boleh menggagalkan turn
    trace.span(success ? 'done' : 'fail');
    metrics?.recordTask(success: success, latencyMs: sw.elapsedMilliseconds);

    // Hermes S6: simpan status turn terakhir + provider/model untuk indikator
    // dan filter history; kegagalan pencatatan tidak mengubah hasil turn.
    try {
      await sessionStore?.markTurnOutcome(
        session.id,
        ok: success,
        provider: activeProviderId,
        model: _modelFor(route, activeLlm),
      );
    } catch (_) {} // best-effort

    // ignore: discarded_futures
    trajectory?.logTurn(
      sessionId: session.id,
      input: sanitizer?.output(m.text) ?? m.text,
      output: sanitizer?.output(_lastAnswer ?? '') ?? (_lastAnswer ?? ''),
      tools: List.from(_lastToolNames),
      latencyMs: sw.elapsedMilliseconds,
      success: success,
    );
  }

  /// Jeda tunggu sebelum retry provider yang sama setelah rate limit.
  static const _rateLimitBackoff = Duration(milliseconds: 800);

  /// Tools yang menulis/mengubah file di workspace (mutation tools).
  static const _mutationToolNames = {
    'write_file',
    'patch_file',
    'delete_file',
    'move_copy',
  };

  static List<String?> _mutationPaths(ToolCall call) {
    if (call.name == 'move_copy') {
      final src = call.args['src'];
      final dest = call.args['dest'];
      return [src is String ? src : null, dest is String ? dest : null];
    }
    final path = call.args['path'];
    return [path is String ? path : null];
  }

  List<({ToolCall call, ToolResult result})> _orderedToolResults(
    List<ToolCall> calls,
    List<({ToolCall call, ToolResult result})> results,
  ) {
    final byId = <String, List<({ToolCall call, ToolResult result})>>{};
    for (final result in results) {
      byId.putIfAbsent(result.call.id, () => []).add(result);
    }
    final used = <String, int>{};
    final ordered = <({ToolCall call, ToolResult result})>[];
    for (final call in calls) {
      final matches = byId[call.id];
      final index = used[call.id] ?? 0;
      if (matches == null || index >= matches.length) continue;
      ordered.add(matches[index]);
      used[call.id] = index + 1;
    }
    return ordered;
  }

  void _recordFileMutation(ToolCall call, ToolResult result) {
    if (!_mutationToolNames.contains(call.name)) return;
    for (final path in _mutationPaths(call)) {
      if (path == null || path.trim().isEmpty) continue;
      final isMoveSource =
          call.name == 'move_copy' &&
          path == call.args['src'] &&
          call.args['mode'] != 'copy';
      final expectsFile = call.name != 'delete_file' && !isMoveSource;
      if (result.isError) {
        _fileMutationsFailed.add(path);
        _fileMutationsOk.remove(path);
      } else {
        _fileMutationsOk.add(path);
        _fileMutationsFailed.remove(path);
        _fileMutationExpectsFile[path] = expectsFile;
      }
    }
  }

  /// Footer verifikasi mutasi (Hermes `turn_explainers.py`): peringatkan
  /// bila jawaban mengklaim perubahan pada path yang seluruh percobaan
  /// penulisannya gagal, atau path yang diklaim tersimpan tidak ada di disk.
  /// Deterministik: hanya path yang benar-benar dicoba tool mutasi turn ini.
  String _withMutationFooter(String answer) {
    if (_fileMutationsOk.isEmpty && _fileMutationsFailed.isEmpty) {
      return answer;
    }
    final warnings = <String>[];
    for (final path in _fileMutationsFailed) {
      if (answer.contains(path)) {
        warnings.add(
          '- `$path` diklaim berubah tetapi seluruh percobaan mutasi '
          'pada turn ini gagal.',
        );
      }
    }
    for (final path in _fileMutationsOk) {
      if (!answer.contains(path)) continue;
      final expected = _fileMutationExpectsFile[path] ?? true;
      final exists = _fileExistsInWorkspace(path);
      if (exists != null && exists != expected) {
        warnings.add(
          expected
              ? '- `$path` diklaim tersimpan tetapi tidak ditemukan di disk.'
              : '- `$path` diklaim dihapus/pindah tetapi masih ditemukan di disk.',
        );
      }
    }
    if (warnings.isEmpty) return answer;
    var shown = warnings;
    var extra = 0;
    if (shown.length > 5) {
      extra = shown.length - 5;
      shown = shown.sublist(0, 5);
    }
    final suffix = extra > 0 ? '\n- ... dan $extra peringatan lainnya.' : '';
    return '$answer\n\n[verifikasi mutasi]\n'
        '${shown.join('\n')}$suffix';
  }

  bool? _fileExistsInWorkspace(String relPath) {
    try {
      final path = relPath.trim();
      final target = path.startsWith('/') ? path : '$workspacePath/$path';
      return FileSystemEntity.typeSync(target, followLinks: false) !=
          FileSystemEntityType.notFound;
    } catch (_) {
      return null;
    }
  }

  String? _modelFor(RouteDecision route, LlmProvider llm) {
    return route.model ?? (llm.id == route.providerId ? null : llm.id);
  }

  /// Catat satu jawaban kosong ke guard: bukti usage (nol output) atau
  /// konten teream. Harga tak dikenal → budget tetap default.
  void _recordEmptyAttempt(LlmResponse resp, String providerId) {
    final usagePresent = resp.usage.prompt > 0 || resp.usage.total > 0;
    _emptyGuard.recordAttempt(
      model: '',
      provider: providerId,
      finishReason: resp.finishReason,
      usagePresent: usagePresent,
      zeroOutput: usagePresent && resp.usage.completion == 0,
      observedGeneration: false,
    );
  }

  /// Hermes fase-8: satu panggilan request lengkap — gerbang preflight
  /// (kompresi pra-API saat tekanan di atas ambang) lalu perbaikan
  /// transcript (buang tool result/call yatim) sebelum request dikirim.
  /// Fase-9: gerbang preflight mendapat anchor usage (C5) dan harga
  /// per-gambar terikat turn (C7); setelah respons, usage nyata dicatat
  /// (re-anchor + kalibrasi gambar).
  Future<LlmResponse> _requestLlm(AgentContext ctx, LlmProvider llm) async {
    var useCtx = ctx;
    final preflight = _preflight;
    if (preflight != null) {
      // C5: pulihkan anchor tersimpan pada request pertama turn (validasi
      // fingerprint prefix; kedaluwarsa = dibuang, fail-closed).
      _usageAnchor ??= _restoreUsageAnchor(ctx);
      preflight.usageAnchor = _usageAnchor;
      preflight.imageTokenCost = _boundImageCost(llm);
      try {
        final verdict = await preflight.run(
          useCtx,
          compactor: compactor,
          llmOverride: llm,
        );
        useCtx = verdict.ctx;
        _lastAnchoredPressure = verdict.anchored ? verdict.pressure : null;
      } catch (_) {} // best-effort: gerbang pra-API tidak boleh menggagalkan turn
    }
    if (config.imageEviction) {
      useCtx = _withImageEviction(useCtx);
    }
    final request = _withProviderCapabilities(
      _withReasoningEffort(
        _withServiceTier(
          useCtx.toRequest(),
          _fastTierFor(llm.id),
        ),
      ),
      llm,
    );
    // GAP-1b (docs/42): stabilitas prefix (opt-in) sebelum sanitasi.
    final orderedMessages = config.stabilizePrefix
        ? stabilizePrefix(request.messages)
        : request.messages;
    final repaired = repairTranscript(sanitizeChatMessages(orderedMessages));
    final LlmResponse resp;
    if (repaired.length == request.messages.length) {
      resp = await _safeCollect(() => llm.chat(request));
    } else {
      resp = await _safeCollect(
        () => llm.chat(
          ChatRequest(
            messages: repaired,
            tools: request.tools,
            toolChoice: request.toolChoice,
            maxTokens: request.maxTokens,
            temperature: request.temperature,
            stream: request.stream,
            model: request.model,
            serviceTier: request.serviceTier,
            reasoningEffort: request.reasoningEffort,
          ),
        ),
      );
    }
    _observeUsage(repaired, resp, request.model ?? llm.id);
    return resp;
  }

  /// Pulihkan anchor tersimpan untuk sesi berjalan; hanya dihormati bila
  /// transcript masih membawa prefix yang dihargai (Hermes
  /// `restore_usage_anchor`); bila tidak, blob basah dibuang supaya tidak
  /// pernah menekan kompresi secara keliru.
  UsageAnchor? _restoreUsageAnchor(AgentContext ctx) {
    final store = usageAnchorStore;
    final sessionId = _currentSessionId;
    if (store == null || sessionId == null) return null;
    try {
      final anchor = store.load(sessionId);
      if (anchor == null) return null;
      if (anchor.matches(ctx.toRequest().messages)) return anchor;
      store.save(sessionId, null);
    } catch (_) {} // best-effort
    return null;
  }

  /// Hermes fase-11 fast mode: tier wire efektif untuk [model] (null =
  /// normal), dan tempelkan ke request bila non-null.
  String? _fastTierFor(String? model) {
    final fm = fastMode;
    if (fm == null) return null;
    final tier = fm.effectiveServiceTier(model);
    if (tier != null) {
      _fastTierAttached = tier;
      _fastTierModel = model;
    }
    return tier;
  }

  /// Hermes fase-20 (`evict_stale_outbound_tool_images`): eviksi gambar
  /// tool-result lama dari salinan konteks per-request. Never-raises:
  /// kegagalan klasifikasi (header gambar tak terbaca) dihitung "tidak aman"
  /// oleh kebijakan, bukan error turn.
  AgentContext _withImageEviction(AgentContext ctx) {
    try {
      final r = evictStaleOutboundImages(ctx.messages);
      if (r.pruned == 0) return ctx;
      return AgentContext(
        messages: r.messages,
        tools: ctx.tools,
        session: ctx.session,
        systemPrompt: ctx.systemPrompt,
        toolFilter: ctx.toolFilter,
      )..recentToolCalls.addAll(ctx.recentToolCalls);
    } catch (_) {
      return ctx;
    }
  }

  ChatRequest _withProviderCapabilities(ChatRequest request, LlmProvider llm) {
    if (llm.capabilities.toolCalling) return request;
    return request.withoutToolCalling();
  }

  ChatRequest _withServiceTier(ChatRequest r, String? tier) {
    if (tier == null || tier.isEmpty) return r;
    return ChatRequest(
      messages: r.messages,
      tools: r.tools,
      toolChoice: r.toolChoice,
      maxTokens: r.maxTokens,
      temperature: r.temperature,
      stream: r.stream,
      model: r.model,
      serviceTier: tier,
      reasoningEffort: r.reasoningEffort,
    );
  }

  /// Hermes `reasoning_effort.py`: effort efektif = override per-sesi
  /// (`/reasoning`) else default config; null/empty → request tak berubah
  /// (byte-identical, prompt cache aman).
  ChatRequest _withReasoningEffort(ChatRequest r) {
    // GAP-3 (docs/42): override /reasoning > effort adaptif turn ini >
    // config statis. Tanpa adaptiveEffort, _adaptiveEffortForTurn null dan
    // perilaku identik dengan sebelumnya.
    final effort = (reasoningEffortOverride ??
            _adaptiveEffortForTurn ??
            config.reasoningEffort)
        ?.trim() ??
        '';
    if (effort.isEmpty) return r;
    return ChatRequest(
      messages: r.messages,
      tools: r.tools,
      toolChoice: r.toolChoice,
      maxTokens: r.maxTokens,
      temperature: r.temperature,
      stream: r.stream,
      model: r.model,
      serviceTier: r.serviceTier,
      reasoningEffort: effort,
    );
  }

  /// Harga token per-gambar efektif turn ini (C7): hasil kalibrasi runtime
  /// > tabel yang dipelajari > harga default flat.
  int _boundImageCost(LlmProvider llm) {
    if (_imageCostOverride != null) return _imageCostOverride!;
    return imageTokenCosts?.learnedFor(_lastModelUsed ?? llm.id) ??
        defaultImageTokenCost;
  }

  /// Hermes fase-9: setelah satu respons terhargai — (1) kalibrasi harga
  /// per-gambar dari residu (C7, memakai anchor SEBELUMNYA), lalu (2) re-
  /// anchor ke usage respons ini (C5). Usage tidak bisa dipakai → anchor
  /// lama dipertahankan (Hermes: caller keeps its anchor).
  void _observeUsage(List<ChatMessage> priced, LlmResponse resp, String model) {
    try {
      final usage = resp.usage;
      final pt = usage.prompt;
      if (pt <= 0) return;
      // GAP-1 (docs/42): akuntansi prompt-cache provider-side (additive).
      cacheAccountant?.record(model: model, usage: usage);
      final store = imageTokenCosts;
      if (store != null) {
        final learned = store.calibrateFromUsage(
          model: model,
          promptTokens: pt,
          anchor: _usageAnchor,
          messages: priced,
        );
        if (learned != null) _imageCostOverride = learned;
      }
      final anchor = UsageAnchor.capture(pt, usage.completion, priced);
      if (anchor != null) {
        _usageAnchor = anchor;
        usageAnchorStore?.save(_currentSessionId ?? '', anchor);
      }
    } catch (_) {
      // Observability tidak boleh menggagalkan turn.
    }
  }

  Future<LlmResponse> _safeCollect(
    Stream<LlmEvent> Function() openStream,
  ) async {
    try {
      // Invoke inside try so a provider that throws synchronously while
      // creating its stream follows the same fallback path as async errors.
      return await _collect(openStream());
    } catch (_) {
      // A provider may throw while opening or streaming a response instead
      // of emitting LlmError. Normalize both paths into the same fail-closed
      // fallback flow without leaking exception details into the transcript.
      return LlmResponse(
        text: '[error] provider stream failed',
        finishReason: 'error',
      );
    }
  }

  Future<LlmResponse> _collect(Stream<LlmEvent> events) async {
    final resp = LlmResponse();
    final buf = StringBuffer();
    var hasError = false;
    // Hermes stream watchdog (RunawayStreamWatch): kanal teks yang menjadi
    // loop repetisi runaway dihentikan sejak 16k char — delta berikutnya
    // tidak dikonsumsi lagi (stream di-cancel), output diganti pesan
    // interupsi yang jelas alih-alih 60k karakter echo.
    final watch = RunawayStreamWatch();
    var streamRunaway = false;
    // Hermes stream max-lifetime: cap wall-clock TOTAL satu attempt stream.
    // 0 = off (default); timer terpisah dari maxWallClockSec yang mencakup
    // seluruh turn termasuk eksekusi tool.
    final lifetime = config.streamMaxLifetimeSec > 0
        ? StreamLifetime(cap: config.streamMaxLifetimeSec.toDouble())
        : null;
    // Hermes turn liveness (B4): stream yang berhenti mengirim event tanpa
    // error > timeout di-abort (LlmError kode `turn_liveness`) supaya turn
    // tidak menggantung selamanya dan sesi terbebas.
    Stream<LlmEvent> source = events;
    if (config.turnLivenessTimeoutSec > 0) {
      final livenessTimeout =
          Duration(seconds: config.turnLivenessTimeoutSec);
      source = events.timeout(
        livenessTimeout,
        onTimeout: (sink) => sink.add(
          LlmError(
            turnLivenessAbortMessage(config.turnLivenessTimeoutSec),
            code: llmErrorCodeTurnLiveness,
          ),
        ),
      );
    }
    var livenessAbort = false;
    await for (final e in source) {
      if (streamRunaway) break;
      if (lifetime != null) {
        final exceeded = lifetime.exceeded(0);
        if (exceeded != null) {
          hasError = true;
          resp.finishReason = 'error';
          resp.errorMessage = streamLifetimeExceededMessage(exceeded, lifetime.cap);
          buf.write('\n[error] ${resp.errorMessage}');
          break;
        }
      }
      switch (e) {
        case LlmTextDelta(:final delta):
          if (watch.feed(delta)) {
            streamRunaway = true;
            continue;
          }
          buf.write(delta);
          onTextDelta?.call(delta);
        case LlmToolCall(:final call):
          resp.toolCalls = [...resp.toolCalls, call];
        case LlmUsage(:final usage):
          resp.usage = usage;
        case LlmDone(:final finishReason):
          resp.finishReason = finishReason;
        case LlmError(:final message, :final code):
          hasError = true;
          resp.errorCode = code;
          resp.errorMessage = message;
          buf.write('\n[error] $message');
          if (code == llmErrorCodeTurnLiveness) {
            livenessAbort = true;
          }
      }
      if (livenessAbort) break;
    }
    if (streamRunaway) {
      hasError = false;
      resp.finishReason = 'repetition_loop';
      resp.text = repetitionLoopInterrupted;
      return resp;
    }
    if (hasError) resp.finishReason = 'error';
    resp.text = buf.toString();
    return resp;
  }
}
