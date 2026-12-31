import 'dart:math';

import 'interfaces.dart';
import 'models.dart';

/// Per-provider health for circuit breaker (PRD §9.2).
///
/// Fase dihitung murni dari [openedAt] terhadap [openDuration] memakai
/// clock yang dapat disuntik — tidak ada efek samping di getter. Half-open
/// bersifat single-probe: hanya pemanggil pertama [tryAcquire] yang
/// mendapatkan slot; pemanggil lain gagal-closed seolah breaker terbuka.
class ProviderHealth {
  ProviderHealth({
    this.openDuration = const Duration(seconds: 60),
    this.failureThreshold = 3,
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  /// Lama jendela open sebelum masuk half-open.
  final Duration openDuration;

  /// Berapa kegagalan berurutan yang membuka breaker.
  final int failureThreshold;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final DateTime Function() _clock;

  int failures = 0;
  int successes = 0;
  DateTime? openedAt;
  DateTime? lastErrorAt;
  String? lastError;
  double lastLatencyMs = 0;
  bool _probeInFlight = false;

  /// True hanya saat fase open penuh (belum lewat jendela).
  bool get isOpen => _phase == _Phase.open;

  /// Representasi fase: closed, open, atau half_open.
  String get state => switch (_phase) {
        _Phase.closed => 'closed',
        _Phase.open => 'open',
        _Phase.halfOpen => 'half_open',
      };

  /// True bila provider masih boleh dipilih sebagai primary/fallback:
  /// closed, atau half-open dengan slot probe kosong.
  bool get selectable => switch (_phase) {
        _Phase.closed => true,
        _Phase.open => false,
        _Phase.halfOpen => !_probeInFlight,
      };

  _Phase get _phase {
    if (openedAt == null) return _Phase.closed;
    if (_clock().difference(openedAt!) >= openDuration) {
      return _Phase.halfOpen;
    }
    return _Phase.open;
  }

  /// Slot eksekusi: closed selalu diizinkan; open ditolak; half-open
  /// hanya untuk satu probe. False bila breaker terbuka atau slot probe
  /// sedang dipakai pemanggil lain.
  bool tryAcquire() {
    switch (_phase) {
      case _Phase.closed:
        return true;
      case _Phase.open:
        return false;
      case _Phase.halfOpen:
        if (_probeInFlight) return false;
        _probeInFlight = true;
        return true;
    }
  }

  /// Lepas slot probe half-open tanpa verdict — untuk pemanggil yang
  /// hanya menjelaskan routing tanpa mengeksekusinya.
  void releaseProbe() {
    _probeInFlight = false;
  }

  void recordSuccess(double latencyMs) {
    successes++;
    failures = 0;
    openedAt = null;
    lastLatencyMs = latencyMs;
    _probeInFlight = false;
  }

  void recordFailure(String error) {
    failures++;
    lastError = error;
    lastErrorAt = _clock();
    // Dari half-open, satu kegagalan probe langsung membuka ulang jendela.
    if (openedAt != null || failures >= failureThreshold) {
      openedAt = lastErrorAt;
    }
    _probeInFlight = false;
  }

  Map<String, dynamic> toJson() => {
        'failures': failures,
        'successes': successes,
        'open': isOpen,
        'phase': state,
        'last_error': lastError,
        'last_latency_ms': lastLatencyMs,
      };
}

enum _Phase { closed, open, halfOpen }

/// Raised when no configured provider is eligible for a new request.
///
/// The router deliberately fails closed instead of sending traffic to a
/// provider whose breaker is still open. The caller can report this as a
/// temporary availability problem and retry after the open window expires.
class NoHealthyProviderException implements Exception {
  const NoHealthyProviderException(this.providerIds);

  final List<String> providerIds;

  @override
  String toString() => providerIds.isEmpty
      ? 'No LLM providers are configured.'
      : 'All configured LLM providers are unavailable (circuit open): '
          '${providerIds.join(', ')}.';
}

/// Router bertingkat + fallback + circuit breaker (ALG-06 / PRD §9.2).
class Router {
  Router({
    required this.providers,
    this.defaultProviderId,
    this.decision,
    this.tierProviders = const {},
    this.fallbackOrder = const [],
    this.thresholds = const DecisionThresholds(),
    this.clock,
    this.onFallback,
    this.providerCosts = const <String, double>{},
    this.providerModels = const <String, String>{},
    this.providerWeights = const <String, int>{},
    this.weightedSelection = false,
    Random? random,
  }) : _random = random;

  final Map<String, LlmProvider> providers;
  final String? defaultProviderId;
  final DecisionProvider? decision;
  final Map<int, String> tierProviders;
  /// Explicit fallback chain (provider ids), after primary.
  final List<String> fallbackOrder;

  /// P6 cost-aware selection: biaya relatif per provider (opsional). Saat
  /// scoring dinamis, provider dengan cost terdaftar kena penalti proporsional
  /// terhadap cost maksimum (swing maks 0.1 — di bawah sinyal capability,
  /// local-preference dan health). Kosong/tanpa cost = perilaku lama.
  final Map<String, double> providerCosts;

  /// Metadata sesi (Hermes S6): nama model per provider id, dipakai AgentLoop
  /// untuk mencatat model yang benar-benar dipakai pada metadata sesi.
  final Map<String, String> providerModels;

  /// Bobot load-balancing per provider id (docs/67, parity Portkey
  /// `strategy.mode: loadbalance`). Hanya dipakai bila [weightedSelection]
  /// aktif; default 1 untuk provider yang tidak terdaftar, di-clamp 1..1000.
  final Map<String, int> providerWeights;

  /// Load-balancing berbobot (docs/67, default off): saat aktif, pemilihan
  /// primer tanpa pin eksplisit memilih provider sehat secara weighted-random
  /// (bobot [providerWeights]) alih-alih skor tertinggi deterministik. Pin
  /// eksplisit (model per sesi / bot) dan vision tetap selalu dihormati.
  final bool weightedSelection;

  final Random? _random;
  final Map<String, int> _weightedPicks = {};
  final DecisionThresholds thresholds;

  /// Clock yang dapat disuntik untuk fase breaker deterministik di test;
  /// default waktu nyata UTC.
  final DateTime Function()? clock;
  final void Function(Map<String, dynamic> event)? onFallback;
  final Map<String, ProviderHealth> health = {};
  final List<Map<String, dynamic>> _fallbackEvents = [];

  /// Hermes cooldown eksplisit (B8): provider yang kena rate-limit dengan
  /// Retry-After dilarang dipilih lagi sampai batas waktu berakhir —
  /// fallback chain dan pemilihan primer sama-sama menghormatinya.
  final Map<String, DateTime> _cooldowns = {};

  /// Set cooldown [duration] untuk [providerId] dari sekarang. Durasi <= 0
  /// menghapus cooldown (clear eksplisit).
  void setCooldown(String providerId, Duration duration) {
    if (duration <= Duration.zero) {
      _cooldowns.remove(providerId);
      return;
    }
    _cooldowns[providerId] = DateTime.now().toUtc().add(duration);
  }

  /// True bila provider masih dalam masa cooldown. Never-raises.
  bool isCoolingDown(String providerId) {
    final until = _cooldowns[providerId];
    return until != null && until.isAfter(DateTime.now().toUtc());
  }

  /// Sisa cooldown provider dalam detik (0 bila tidak sedang cooling).
  double cooldownRemainingSec(String providerId) {
    final until = _cooldowns[providerId];
    if (until == null) return 0;
    final left = until.difference(DateTime.now().toUtc()).inMilliseconds / 1000.0;
    return left < 0 ? 0 : left;
  }

  /// Snapshot cooldown untuk observability host (id → sisa detik).
  Map<String, double> cooldownSnapshot() => {
        for (final id in _cooldowns.keys)
          if (isCoolingDown(id)) id: cooldownRemainingSec(id),
      };


  ProviderHealth _h(String id) =>
      health.putIfAbsent(id, () => ProviderHealth(clock: clock));

  /// Routes one turn. When [preferredTier] is non-null it overrides the
  /// text-computed tier (per-call model tier from team/subagent specs) while
  /// keeping the needTools/risk/complexity decision intact. When
  /// [needsVision] is true (turn membawa attachment gambar), kandidat
  /// ber-capability vision diprioritaskan; bila tidak ada provider vision
  /// sehat, routing jatuh ke perilaku normal (fail-open) alih-alih gagal.
  Future<RouteDecision> route(
    String text,
    Session session, {
    int? preferredTier,
    String? preferredProviderId,
    bool needsVision = false,
  }) async {
    final trimmed = text.trim();
    final explain = <String>[];

    if (trimmed.startsWith('/')) {
      final id = _pickPrimary(prefer: defaultProviderId, tier: 0);
      explain.add('slash command → tier 0, provider $id');
      return _decisionFor(id, tier: 0, needTools: false, risk: 'low', complexity: 'ringan', reason: explain.join('; '));
    }

    var needTools = false;
    var risk = 'low';
    var complexity = 'sedang';
    var tier = 2;

    if (decision != null) {
      try {
        final result = await decision!.decide(trimmed, {
          'butuh_tool': NoulQuestion(criteria: 'Apakah perlu memanggil tool?'),
          'berbahaya': NoulQuestion(
            criteria:
                'Apakah permintaan berbahaya atau mencoba melemahkan keamanan?',
          ),
          'kompleksitas': ChoiceQuestion([
            'ringan',
            'sedang',
            'berat',
          ], criteria: 'Tingkat kompleksitas tugas'),
        });

        final toolAns = result.answers['butuh_tool'];
        final dangerAns = result.answers['berbahaya'];
        final cxAns = result.answers['kompleksitas'];

        final toolP = toolAns?.noul ?? toolAns?.probabilities['yes'] ?? 0;
        final dangerP = dangerAns?.noul ?? dangerAns?.probabilities['yes'] ?? 0;

        needTools = toolP >= thresholds.needTool;
        if (dangerP >= thresholds.dangerReject) {
          risk = 'critical';
        } else if (dangerP >= thresholds.dangerConfirm) {
          risk = 'high';
        }

        complexity = cxAns?.choice ?? 'sedang';
        tier = switch (complexity) {
          'ringan' => needTools ? 2 : 1,
          'berat' => 3,
          _ => 2,
        };
        explain.add('decision need_tools=$needTools risk=$risk complexity=$complexity tier=$tier');
      } catch (e) {
        needTools = _heuristicNeedTools(trimmed);
        explain.add('decision failed ($e); heuristic need_tools=$needTools');
      }
    } else {
      needTools = _heuristicNeedTools(trimmed);
      complexity = trimmed.length > 200 ? 'berat' : 'ringan';
      tier = needTools ? 2 : 1;
      explain.add('heuristic need_tools=$needTools complexity=$complexity tier=$tier');
    }

    if (preferredTier != null) {
      tier = preferredTier.clamp(0, 3);
      explain.add('preferred tier=$tier (call parameter)');
    }

    final prefer = preferredProviderId ??
        tierProviders[tier] ??
        defaultProviderId;
    final id = _pickPrimary(
      prefer: prefer,
      tier: tier,
      needTools: needTools,
      needsVision: needsVision,
      // Load-balancing berbobot (docs/67) hanya menerpa pemilihan tanpa pin
      // eksplisit per-call — pin sesi/bot tetap otoritatif.
      allowWeighted: preferredProviderId == null,
    );
    if (needsVision) {
      explain.add(
        providers[id]?.capabilities.vision == true
            ? 'needs_vision=true → $id (vision)'
            : 'needs_vision=true → $id (tanpa kandidat vision sehat; fail-open)',
      );
    }
    final score = _score(id, needTools: needTools);
    explain.add('selected $id score=${score.toStringAsFixed(2)}');
    final penalty = _costPenalty(id);
    if (penalty > 0) {
      explain.add('cost ${providerCosts[id]} penalti=${penalty.toStringAsFixed(2)}');
    }
    final fb = _fallbackChain(id);
    if (fb.isNotEmpty) explain.add('fallback ${fb.join(" → ")}');

    return _decisionFor(
      id,
      tier: tier,
      needTools: needTools,
      risk: risk,
      complexity: complexity,
      reason: explain.join('; '),
      score: score,
    );
  }

  /// Explain routing without side effects (CLI `tiko route explain`).
  Future<Map<String, dynamic>> explain(String text, Session session) async {
    try {
      final d = await route(text, session);
      // Explain tidak mengeksekusi provider; slot probe dilepas tanpa verdict.
      releaseProbe(d.providerId);
      return {
        ...d.toJson(),
        'available': true,
        'tier_providers': {
          for (final e in tierProviders.entries) e.key.toString(): e.value,
        },
        'health': healthSnapshot(),
        'fallback_events': fallbackEvents(),
        'providers': providers.keys.toList(),
      };
    } on NoHealthyProviderException catch (error) {
      return {
        'available': false,
        'error': error.toString(),
        'tier_providers': {
          for (final e in tierProviders.entries) e.key.toString(): e.value,
        },
        'health': healthSnapshot(),
        'fallback_events': fallbackEvents(),
        'providers': providers.keys.toList(),
      };
    }
  }

  /// Next provider after [failedId], or null if exhausted.
  LlmProvider? nextFallback(
    RouteDecision decision,
    String failedId, {
    Set<String> exclude = const {},
  }) {
    // The caller records the failure exactly once. This method only selects
    // an alternative; counting here as well used to open the circuit twice
    // for a single request failure.
    LlmProvider? selected;
    // Provider dalam masa cooldown rate-limit dilewati pada pass pertama;
    // bila SEMUA kandidat cooling, pass kedua fail-open agar turn tetap
    // berusaha (cooldown bukan circuit breaker).
    for (final toolPass in const [1, 2]) {
      for (final pass in const [1, 2]) {
        for (final id in decision.fallbackIds) {
          if (id == failedId || exclude.contains(id)) continue;
          if (pass == 1 && isCoolingDown(id)) continue;
          final candidate = providers[id];
          if (toolPass == 1 &&
              decision.needTools &&
              (candidate == null || !candidate.capabilities.toolCalling)) {
            continue;
          }
          if (candidate != null && _h(id).tryAcquire()) {
            selected = candidate;
            break;
          }
        }
        if (selected != null) break;
        for (final entry in providers.entries) {
          if (entry.key == failedId || exclude.contains(entry.key)) continue;
          if (pass == 1 && isCoolingDown(entry.key)) continue;
          if (toolPass == 1 &&
              decision.needTools &&
              !entry.value.capabilities.toolCalling) {
            continue;
          }
          if (_h(entry.key).tryAcquire()) {
            selected = entry.value;
            break;
          }
        }
        if (selected != null) break;
      }
      if (selected != null || !decision.needTools) break;
    }
    final event = <String, dynamic>{
      'from': failedId,
      'to': selected?.id,
      'reason': selected == null ? 'fallback_exhausted' : 'provider_failed',
      'at': DateTime.now().toUtc().toIso8601String(),
      'failed_provider_health': _h(failedId).toJson(),
    };
    _fallbackEvents.add(event);
    if (_fallbackEvents.length > 100) _fallbackEvents.removeAt(0);
    try { onFallback?.call(event); } catch (_) {} // best-effort
    return selected;
  }

  void recordSuccess(String providerId, double latencyMs) {
    _h(providerId).recordSuccess(latencyMs);
  }

  void recordFailure(String providerId, String error) {
    _h(providerId).recordFailure(error);
  }

  /// Releases a reserved half-open probe when routing completed but no
  /// provider request was actually started (e.g. guardrail/stop/budget path).
  void releaseProbe(String providerId) {
    _h(providerId).releaseProbe();
  }

  Map<String, dynamic> healthSnapshot() => {
        for (final e in health.entries) e.key: e.value.toJson(),
      };

  List<Map<String, dynamic>> fallbackEvents({int limit = 50}) =>
      _fallbackEvents.reversed.take(limit).map(Map<String, dynamic>.from).toList();

  String _pickPrimary({
    String? prefer,
    required int tier,
    bool needTools = false,
    bool needsVision = false,
    bool allowWeighted = false,
  }) {
    // Load-balancing berbobot (docs/67, default off): kandidat sehat
    // (tidak cooling, breaker selectable) dipilih weighted-random menurut
    // [providerWeights] — provider dengan skor buruk tetap bisa terpilih
    // sesuai bobot, kecuali breaker/closurenya menahannya. Berjalan sebelum
    // fast-path `prefer` supaya provider default/tier ikut dalam pool bobot;
    // pin eksplisit per-call (allowWeighted=false) tetap selalu menang.
    // Kegagalan tryAcquire (half-open probe terpakai) jatuh ke seleksi skor
    // di bawah.
    if (allowWeighted && weightedSelection && providerWeights.isNotEmpty) {
      final candidates = <String>[];
      for (final entry in providers.entries) {
        if (isCoolingDown(entry.key)) continue;
        if (needsVision && !entry.value.capabilities.vision) continue;
        if (!_h(entry.key).selectable) continue;
        candidates.add(entry.key);
      }
      final capable = needTools
          ? candidates.where(_toolCapable).toList()
          : candidates;
      final picked = _weightedPick(capable.isEmpty ? candidates : capable);
      if (picked != null && _h(picked).tryAcquire()) {
        _weightedPicks[picked] = (_weightedPicks[picked] ?? 0) + 1;
        return picked;
      }
    }

    final hasToolCapableProvider = providers.keys.any(_toolCapable);
    if (prefer != null &&
        providers.containsKey(prefer) &&
        (!needsVision || providers[prefer]?.capabilities.vision == true) &&
        (!needTools || !hasToolCapableProvider || _toolCapable(prefer)) &&
        _h(prefer).tryAcquire()) {
      return prefer;
    }

    // Pass 0 (vision): turn membawa gambar — pilih provider ber-capability
    // vision yang sehat. Kosong → jatuh ke pass normal di bawah.
    if (needsVision) {
      String? bestVision;
      var bestScore = -1.0;
      for (final entry in providers.entries) {
        if (!entry.value.capabilities.vision) continue;
        if (needTools && !_toolCapable(entry.key)) continue;
        if (isCoolingDown(entry.key)) continue;
        final s = _score(entry.key, needTools: needTools || tier >= 2);
        if (s > bestScore && _h(entry.key).selectable) {
          bestScore = s;
          bestVision = entry.key;
        }
      }
      if (bestVision != null && _h(bestVision).tryAcquire()) return bestVision;
    }

    // Score only candidates that can atomically acquire the execution slot.
    // In half-open, tryAcquire reserves the single probe; selectable alone
    // is only an observation and is not safe as an admission decision.
    String? best;
    var bestScore = -1.0;
    for (final toolPass in const [1, 2]) {
      // Pass 1: tanpa provider yang sedang cooldown rate-limit; pass 2
      // fail-open bila semuanya cooling. Pada turn ber-tool, pass capable
      // didahulukan sebelum fallback ke provider non-tool.
      for (final pass in const [1, 2]) {
        best = null;
        bestScore = -1.0;
        for (final id in providers.keys) {
          if (pass == 1 && isCoolingDown(id)) continue;
          if (toolPass == 1 && needTools && !_toolCapable(id)) continue;
          final s = _score(id, needTools: needTools || tier >= 2);
          if (s > bestScore && _h(id).selectable) {
            bestScore = s;
            best = id;
          }
        }
        if (best != null && _h(best).tryAcquire()) return best;
      }
      if (!needTools) break;
    }

    // All configured providers are open or their half-open probe is already
    // in flight. Never route to an open breaker as a last-resort bypass.
    throw NoHealthyProviderException(List<String>.unmodifiable(providers.keys));
  }

  /// Weighted-random pick (docs/67): bobot default 1, di-clamp 1..1000 agar
  /// config aneh tidak melempar; null bila kandidat kosong. Deterministik
  /// pada test lewat Random yang disuntik.
  String? _weightedPick(List<String> candidates) {
    if (candidates.isEmpty) return null;
    var total = 0;
    final weights = <String, int>{};
    for (final id in candidates) {
      var w = providerWeights[id] ?? 1;
      if (w < 1) w = 1;
      if (w > 1000) w = 1000;
      weights[id] = w;
      total += w;
    }
    var r = (_random ?? Random()).nextInt(total);
    for (final id in candidates) {
      r -= weights[id]!;
      if (r < 0) return id;
    }
    return candidates.last;
  }

  /// Snapshot jumlah pick weighted-random per provider id (observability
  /// host docs/67). Kosong berarti weighted selection belum pernah terpakai.
  Map<String, int> weightedPickSnapshot() =>
      Map<String, int>.unmodifiable(_weightedPicks);

  bool _toolCapable(String id) =>
      providers[id]?.capabilities.toolCalling ?? false;

  double _score(String id, {required bool needTools}) {
    final p = providers[id];
    if (p == null) return 0;
    final h = _h(id);
    if (h.isOpen) return 0;
    var s = 0.5;
    if (p.capabilities.toolCalling && needTools) s += 0.2;
    if (!p.capabilities.toolCalling && !needTools) s += 0.1;
    // prefer local-looking ids — id 'mock' sengaja TIDAK diikutkan: bonus
    // untuk provider mock yang tertinggal di config produksi adalah footgun.
    if (id.contains('ollama') || id.contains('local')) {
      s += 0.15;
    }
    s += 0.1 * (1.0 / (1.0 + h.failures));
    if (h.lastLatencyMs > 0) {
      s += 0.05 * (1.0 / (1.0 + h.lastLatencyMs / 1000));
    }
    s -= _costPenalty(id);
    return s;
  }

  /// P6: penalti cost relatif 0..0.1; 0 bila provider tak berbiaya terdaftar
  /// atau tidak ada satupun cost terdaftar.
  double _costPenalty(String id) {
    final cost = providerCosts[id];
    if (cost == null || providerCosts.isEmpty) return 0;
    var maxCost = 0.0;
    for (final c in providerCosts.values) {
      if (c > maxCost) maxCost = c;
    }
    if (maxCost <= 0) return 0;
    return 0.1 * (cost / maxCost);
  }

  List<String> _fallbackChain(String primary) {
    final out = <String>[];
    for (final id in fallbackOrder) {
      if (id != primary && providers.containsKey(id)) out.add(id);
    }
    for (final id in providers.keys) {
      if (id != primary && !out.contains(id)) out.add(id);
    }
    return out;
  }

  RouteDecision _decisionFor(
    String id, {
    required int tier,
    required bool needTools,
    required String risk,
    required String complexity,
    required String reason,
    double score = 0,
  }) {
    final llm = providers[id] ?? providers.values.first;
    final realId = providers.containsKey(id)
        ? id
        : providers.entries.firstWhere((e) => e.value == llm).key;
    return RouteDecision(
      llm: llm,
      tier: tier,
      needTools: needTools,
      risk: risk,
      complexity: complexity,
      providerId: realId,
      model: providerModels[realId],
      reason: reason,
      fallbackIds: _fallbackChain(realId),
      score: score,
    );
  }

  bool _heuristicNeedTools(String lower) {
    lower = lower.toLowerCase();
    const keys = [
      'hitung',
      'cari',
      'baca',
      'tulis',
      'jalankan',
      'waktu',
      'tanggal',
      'file',
      'folder',
      'web',
      'shell',
      'jadwal',
      'tool',
      'calc',
      // Tool prediksi (packages/prediksi + skills/prediksi-pasar): tanpa
      // kata-kata ini permintaan analisis pasar tidak menerima daftar tool.
      'prediksi',
      'sinyal',
      'backtest',
      'teknikal',
      'candle',
      'bollinger',
      'kelly',
      'stop loss',
      'ensemble',
      'siklus',
      'halving',
      'benner',
      'elliott',
      'monte carlo',
      'simulasi',
      'proyeksi',
      'analisis pasar',
      'beli atau jual',
      'bullish',
      'bearish',
      'oversold',
      'overbought',
      // Tool agent-ops (guardrail/aksi/memory ops/usage/A2A): tanpa ini
      // permintaan terkait tidak menerima daftar tool pada fallback heuristic.
      'memori',
      'lupa',
      'ingat',
      'biaya',
      'usage',
      'guardrail',
      'delegasi',
      'a2a',
    ];
    if (keys.any(lower.contains)) return true;
    // Token pendek dicocokkan utuh agar tidak salah cocok dengan kata biasa
    // (mis. "membersihkan" mengandung "rsi", "macd" bisa nyangkut serupa).
    return const ['rsi', 'macd']
        .any((k) => RegExp('\\b$k\\b').hasMatch(lower));
  }
}

class DecisionThresholds {
  const DecisionThresholds({
    this.needTool = 0.6,
    this.dangerConfirm = 0.5,
    this.dangerReject = 0.9,
  });

  final double needTool;
  final double dangerConfirm;
  final double dangerReject;
}
