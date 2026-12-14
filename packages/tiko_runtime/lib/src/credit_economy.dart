part of 'tiko_runtime.dart';

/// Fase F14 (V5 otonomi) — ekonomi otonomi: router yang menurunkan tier
/// ke model lokal saat kredit harian mendekati limit (policy router).
///
/// Prinsip: additive dan jujur. Bila policy mati, provider lokal tidak
/// terdaftar, limit 0 (off), atau kredit masih jauh di bawah ambang,
/// routing identik dengan [Router] biasa. Bila provider lokal sedang
/// bermasalah (circuit breaker open / cooldown), keputusan super.route
/// dengan preferensi lokal fail-open ke provider lain — policy tidak pernah
/// memaksa trafik ke provider yang tidak sehat. `preferredProviderId`
/// eksplisit dari pemanggil selalu menang atas policy (keputusan per-turn
/// lebih spesifik daripada kebijakan global).
class CreditEconomyRouter extends Router {
  CreditEconomyRouter({
    required super.providers,
    super.defaultProviderId,
    super.decision,
    super.tierProviders,
    super.fallbackOrder,
    super.thresholds,
    super.clock,
    super.onFallback,
    super.providerCosts,
    super.providerModels,
    super.providerWeights,
    super.weightedSelection,
    required this.credits,
    this.downgradeEnabled = false,
    this.downgradeRatio = 0.8,
    this.localProviderId,
    this.onDowngrade,
  });

  final CreditsTracker credits;

  /// Policy aktif hanya bila `enabled` di config (default off).
  final bool downgradeEnabled;

  /// Rasio pemicu: downgrade saat `spentToday >= ratio * dailyLimitUsd`.
  final double downgradeRatio;

  /// Id provider lokal tujuan downgrade; null = policy tidak aktif.
  final String? localProviderId;

  /// Event sekali per aktivasi downgrade (dan sekali per re-aktivasi setelah
  /// reset — hari baru atau limit berubah).
  final void Function(Map<String, dynamic> event)? onDowngrade;

  bool _downgraded = false;
  String? _lastProviderId;

  /// True bila semua syarat policy terpenuhi. Never-raises.
  bool get _downgradeActive {
    if (!downgradeEnabled || localProviderId == null) return false;
    if (!providers.containsKey(localProviderId)) return false;
    if (credits.dailyLimitUsd <= 0) return false;
    return credits.spentToday >= credits.dailyLimitUsd * downgradeRatio;
  }

  @override
  Future<RouteDecision> route(
    String text,
    Session session, {
    int? preferredTier,
    String? preferredProviderId,
    bool needsVision = false,
  }) async {
    // Preferensi eksplisit pemanggil mengalahkan policy ekonomi.
    final active = _downgradeActive && preferredProviderId == null;
    if (!active) {
      final d = await super.route(
        text,
        session,
        preferredTier: preferredTier,
        preferredProviderId: preferredProviderId,
        needsVision: needsVision,
      );
      _recordTransition(d);
      return d;
    }
    // Turn aktivasi: baseline sekali untuk event 'from' yang jujur (provider
    // yang SEHARUSNYA dipakai tanpa policy). Slot probe hasil baseline
    // dilepas karena baseline tidak dieksekusi — hanya observability.
    if (!_downgraded && _lastProviderId == null) {
      try {
        final base = await super.route(text, session, preferredTier: preferredTier);
        _lastProviderId = base.providerId;
        releaseProbe(base.providerId);
      } catch (_) {} // best-effort
    }
    final d = await super.route(
      text,
      session,
      preferredTier: preferredTier,
      preferredProviderId: localProviderId,
      needsVision: needsVision,
    );
    _recordTransition(d);
    return d;
  }

  /// Mencatat transisi aktif/non-aktif downgrade dan memancarkan event
  /// `onDowngrade` sekali per aktivasi. Never-raises.
  void _recordTransition(RouteDecision d) {
    final nowLocal = localProviderId != null && d.providerId == localProviderId;
    final prev = _lastProviderId;
    _lastProviderId = d.providerId;
    if (nowLocal == _downgraded) return;
    _downgraded = nowLocal;
    if (!nowLocal) return;
    try {
      onDowngrade?.call({
        'from': prev,
        'to': d.providerId,
        'spent_usd': credits.spentToday,
        'limit_usd': credits.dailyLimitUsd,
        'ratio': downgradeRatio,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {} // best-effort
  }
}
