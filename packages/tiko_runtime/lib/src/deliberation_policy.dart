// Fase 55 — Deliberasi berbudget (docs/33 S-serie, item #4).
//
// Kebijakan deterministik (tanpa LLM, tanpa jaringan) yang mengikat mode task
// hasil `TaskClassifier` ke keputusan reasoning-effort, dengan memperhitungkan
// tekanan kredit harian (`CreditsTracker`). Prinsip:
//  - Fail-closed: tanpa data tekanan (limit 0 / null) → keputusan netral,
//    tidak pernah menaikkan effort.
//  - Additive-only: keputusan hanya berupa override effort opsional; mode
//    task dan konfigurasi user TIDAK pernah ditimpa.
//  - Komplementer dengan `CreditEconomyRouter` (downgrade model berbasis
//    ratio) — modul ini hanya menyentuh axis effort/deep-vs-refleks.
//
// Skala effort: none < low < medium < high < ultra (konsisten dengan
// `agent.reasoning_effort`).
library;

import 'task_classifier.dart';

/// Keputusan deliberasi satu turn. Semua field bebas-konten.
class DeliberationDecision {
  const DeliberationDecision({
    this.effort,
    required this.downgraded,
    required this.deepPreferred,
    required this.reason,
  });

  /// Effort efektif yang diusulkan; null = tidak ada perubahan (pakai base).
  final String? effort;

  /// True bila mode deep-ish diturunkan ke refleks / effort dipangkas.
  final bool downgraded;

  /// True bila mode deep-ish (deepReasoning/research) terdeteksi.
  final bool deepPreferred;

  /// Alasan singkat bebas-konten untuk telemetry `deliberation.policy`.
  final String reason;

  Map<String, dynamic> toJson() => {
        'effort': effort,
        'downgraded': downgraded,
        'deep_preferred': deepPreferred,
        'reason': reason,
      };
}

/// Ambang tekanan kredit dan kebijakan deliberasi (murni statis).
abstract final class DeliberationPolicy {
  /// Di atas ini upgrade ditahan (tanpa downgrade).
  static const double downgradePressureAbove = 0.7;

  /// Di atas ini refleks wajib: mode deep diturunkan, effort di-clamp low.
  static const double reflexPressureAbove = 0.9;

  static const List<String> effortScale = [
    'none',
    'low',
    'medium',
    'high',
    'ultra',
  ];

  /// Mode yang dianggap deep (butuh reasoning panjang).
  static bool isDeepish(TaskMode mode) =>
      mode == TaskMode.deepReasoning || mode == TaskMode.research;

  /// Normalisasi effort bebas (null/unknown → null; nilai valid tetap).
  static String? normalizeEffort(String? raw) {
    if (raw == null) return null;
    final v = raw.trim().toLowerCase();
    return effortScale.contains(v) ? v : null;
  }

  /// Peringkat effort pada skala; unknown = -1.
  static int effortRank(String? effort) {
    final v = normalizeEffort(effort);
    return v == null ? -1 : effortScale.indexOf(v);
  }

  /// Clamp [effort] ke maksimum [maxEffort]; null tetap null.
  static String? clampEffort(String? effort, String maxEffort) {
    final v = normalizeEffort(effort);
    if (v == null) return null;
    final maxV = normalizeEffort(maxEffort) ?? 'low';
    return effortRank(v) > effortRank(maxV) ? maxV : v;
  }

  /// Tekanan kredit dari [spentToday]/[dailyLimitUsd]; null = tanpa limit.
  static double? pressureOf({
    required double dailyLimitUsd,
    required double spentToday,
  }) {
    if (dailyLimitUsd <= 0) return null;
    final p = spentToday / dailyLimitUsd;
    if (p.isNaN || p.isInfinite) return null;
    return p.clamp(0.0, 1.0);
  }

  /// Kebijakan inti. Deterministik, murni fungsi input, never-raises.
  static DeliberationDecision decide({
    required TaskMode mode,
    double? pressure,
    String? baseEffort,
  }) {
    final base = normalizeEffort(baseEffort);
    final deepish = isDeepish(mode);

    // Tanpa data tekanan (limit 0 / null) → netral: tidak naik, tidak turun.
    if (pressure == null) {
      return DeliberationDecision(
        effort: null,
        downgraded: false,
        deepPreferred: deepish,
        reason: deepish
            ? 'mode deep tanpa data tekanan — netral (tidak ada upgrade)'
            : 'tanpa data tekanan — netral',
      );
    }

    // Kritikal: refleks wajib. Mode deep turun ke refleks; effort di-clamp
    // ke low (kecuali user eksplisit 'none').
    if (pressure >= reflexPressureAbove) {
      if (deepish) {
        final capped = clampEffort(base ?? 'low', 'low');
        return DeliberationDecision(
          effort: capped,
          downgraded: true,
          deepPreferred: false,
          reason: 'tekanan kredit >= 0.90 — mode deep diturunkan ke refleks',
        );
      }
      final capped = clampEffort(base, 'low');
      final changed = base != null && capped != base;
      return DeliberationDecision(
        effort: changed ? capped : null,
        downgraded: changed,
        deepPreferred: false,
        reason: changed
            ? 'tekanan kredit >= 0.90 — effort di-clamp ke low'
            : 'tekanan kredit >= 0.90 — effort sudah rendah',
      );
    }

    // Tinggi (0.70–0.89): upgrade ditahan, tanpa downgrade (user eksplisit
    // tetap dihormati; downgrade model dilakukan CreditEconomyRouter).
    if (pressure >= downgradePressureAbove) {
      return DeliberationDecision(
        effort: null,
        downgraded: false,
        deepPreferred: deepish,
        reason: 'tekanan kredit 0.70–0.89 — upgrade ditahan',
      );
    }

    // Longgar (<0.70): mode deep tanpa effort eksplisit naik ke high.
    if (deepish) {
      if (base == null) {
        return const DeliberationDecision(
          effort: 'high',
          downgraded: false,
          deepPreferred: true,
          reason: 'tekanan kredit < 0.70 — mode deep naik ke effort high',
        );
      }
      return const DeliberationDecision(
        effort: null,
        downgraded: false,
        deepPreferred: true,
        reason: 'tekanan kredit < 0.70 — effort eksplisit user dipertahankan',
      );
    }

    return const DeliberationDecision(
      effort: null,
      downgraded: false,
      deepPreferred: false,
      reason: 'tekanan kredit < 0.70 — mode refleks, tanpa perubahan',
    );
  }
}
