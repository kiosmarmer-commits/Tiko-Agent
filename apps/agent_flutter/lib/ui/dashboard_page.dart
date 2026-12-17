import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import 'capability_status_view.dart';
import 'estop_card.dart';
import 'info_card.dart';
import 'insights_card.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'theme.dart';

/// GUI-P4/P1.5: halaman dashboard diekstrak dari main.dart agar file induk
/// lebih mudah dirawat. Widget murni presentasional — seluruh state dan
/// callback tetap dimiliki pemiliknya (_AgentAppState).

// ——— Dashboard ———
class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.status,
    required this.caps,
    required this.capabilitySnapshot,
    required this.doctor,
    required this.events,
    required this.approvals,
    required this.loading,
    required this.error,
    required this.online,
    required this.onRefresh,
    this.digestText,
    this.digestLoading = false,
    this.digestError,
    this.onLoadDigest,
    this.estopSnapshot,
    this.estopLoading = false,
    this.estopError,
    this.onSetEstop,
    this.onRefreshEstop,
    this.insightsReport,
    this.insightsDays = 30,
    this.insightsLoading = false,
    this.insightsError,
    this.onLoadInsights,
    this.showStarterCard = false,
    this.onStarterChat,
    this.onStarterProvider,
    this.onStarterHelp,
    this.onDismissStarterCard,
  });

  /// Digest harian deterministik (F5) — null = belum dimuat.
  final String? digestText;
  final bool digestLoading;
  final String? digestError;
  final Future<void> Function()? onLoadDigest;

  /// GUI-P4: kartu ESTOP runtime.
  final EstopSnapshot? estopSnapshot;
  final bool estopLoading;
  final String? estopError;
  final Future<bool> Function(bool engaged, String? reason)? onSetEstop;
  final Future<void> Function()? onRefreshEstop;

  /// GUI-P4: kartu insight pemakaian (paritas `/insights [days]` TUI).
  final Map<String, dynamic>? insightsReport;
  final int insightsDays;
  final bool insightsLoading;
  final String? insightsError;
  final Future<void> Function({int? days})? onLoadInsights;

  /// UIUX-NEWUSER: kartu "Mulai di sini" untuk pengguna baru — tiga CTA
  /// (Chat / Provider / Bantuan) plus dismiss permanen (setting
  /// `ui.showStarterCard`). Default false agar kartu hanya muncul bila
  /// host memintanya (golden-safe: widget uji tidak mengirim flag ini).
  final bool showStarterCard;
  final VoidCallback? onStarterChat;
  final VoidCallback? onStarterProvider;
  final VoidCallback? onStarterHelp;
  final VoidCallback? onDismissStarterCard;

  final Map<String, dynamic>? status;
  final Map<String, dynamic>? caps;
  final CapabilitySnapshot? capabilitySnapshot;
  final List<Map<String, dynamic>> doctor;
  final List<RuntimeEvent> events;
  final List<ApprovalSummary> approvals;
  final bool loading;
  final String? error;
  final bool online;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final pending = approvals.where((a) => a.isPending).length;
    final routing = RoutingSummary.fromStatus(status);
    return Column(
      children: [
        PageHeader(
          title: loc.dashboardTitle,
          subtitle: online ? loc.chatStatusOnline : loc.chatStatusOffline,
          online: online,
          trailing: RefreshIconButton(
            tooltip: loc.reloadTooltip,
            onPressed: onRefresh,
            refreshing: loading,
          ),
        ),
        if (showStarterCard)
          _StarterCard(
            onChat: onStarterChat,
            onProvider: onStarterProvider,
            onHelp: onStarterHelp,
            onDismiss: onDismissStarterCard,
          ),
        AnimatedSwitcher(
          // UI-UX (docs/112): durasi dari token TikoMotion (sebelumnya
          // 180 ms raw).
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : TikoMotion.durationSm,
          child: loading
              ? KeyedSubtree(
                  key: const ValueKey('dash-loading'),
                  child: StatusViews.loadingBanner(context),
                )
              : error != null
              ? KeyedSubtree(
                  key: const ValueKey('dash-error'),
                  child: StatusViews.errorBanner(
                    context,
                    error!,
                    onRetry: onRefresh,
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('dash-idle')),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  InfoCard(
                    title: loc.runtimeCard,
                    // UI-UX (docs/113): baris key-value (kunci API mono
                    // muted, nilai mono) — sebelumnya satu blok teks mentah.
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _KeyValueRow(
                          'provider',
                          '${status?['provider'] ?? caps?['provider'] ?? '—'}',
                        ),
                        _KeyValueRow(
                          'memory',
                          '${status?['memory'] ?? caps?['memory'] ?? '—'}',
                        ),
                        _KeyValueRow(
                          'profile',
                          '${status?['resource_profile'] ?? caps?['resource_profile'] ?? '—'}',
                        ),
                        _KeyValueRow(
                          'safe',
                          '${status?['safe_mode'] ?? '—'}',
                        ),
                        _KeyValueRow(
                          'sandbox',
                          '${status?['sandbox'] ?? caps?['sandbox'] ?? '—'}',
                        ),
                      ],
                    ),
                  ),
                  InfoCard(
                    title: loc.capabilityTitle,
                    child: CapabilityStatusSection(
                      snapshot: capabilitySnapshot,
                    ),
                  ),
                  InfoCard(
                    title: loc.routingCard,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loc.routingDefaultProvider(routing.defaultProvider),
                        ),
                        for (final tier in const ['1', '2', '3'])
                          Text(
                            loc.routingTierMapping(
                              tier,
                              routing.providerForTier(tier),
                            ),
                          ),
                        if (routing.health.isEmpty)
                          Text(
                            loc.noHealthData,
                            style: TextStyle(color: context.simpulMuted),
                          ),
                        for (final e in routing.health.entries)
                          // UI-UX (docs/113): health circuit jadi pill
                          // (StatusDot + label) — open/healthy terbaca
                          // sekilas; warna tetap dari status nyata.
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: AnimatedContainer(
                              duration: prefersReducedMotion(context)
                                  ? Duration.zero
                                  : TikoMotion.durationSm,
                              curve: TikoMotion.easeOut,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (e.value['open'] == true
                                        ? context.simpulDanger
                                        : context.simpulSuccess)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: e.value['open'] == true
                                      ? context.simpulDanger
                                      : context.simpulSuccess,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  StatusDot(
                                    color: e.value['open'] == true
                                        ? context.simpulDanger
                                        : context.simpulSuccess,
                                    size: 6,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${e.key} · ${e.value['open'] == true ? loc.circuitOpen : loc.healthy}'
                                    ' (${loc.failuresCount((e.value['failures'] ?? 0) as int)})',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: e.value['open'] == true
                                          ? context.simpulDanger
                                          : context.simpulSuccess,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  InfoCard(
                    title: loc.mcpCard,
                    child: routing.mcpServers.isEmpty
                        ? Text(
                            loc.noMcpServers,
                            style: TextStyle(color: context.simpulMuted),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final s in routing.mcpServers)
                                Text(
                                  '${s['id']} · ${s['type']} · '
                                  '${s['enabled'] == true ? loc.mcpActive : loc.mcpInactive}',
                                  style: TextStyle(
                                    color: s['enabled'] == true
                                        ? null
                                        : context.simpulMuted,
                                  ),
                                ),
                            ],
                          ),
                  ),
                  EstopCard(
                    snapshot: estopSnapshot,
                    loading: estopLoading,
                    error: estopError,
                    onToggle: onSetEstop,
                    onRefresh: onRefreshEstop,
                  ),
                  InsightsCard(
                    report: insightsReport,
                    days: insightsDays,
                    loading: insightsLoading,
                    error: insightsError,
                    onDaysChanged: (days) => onLoadInsights?.call(days: days),
                    onRefresh: () async {
                      await onLoadInsights?.call();
                    },
                  ),
                  InfoCard(
                    title: loc.digestCardTitle,
                    child: digestLoading
                        ? Text(
                            '…',
                            style: TextStyle(color: context.simpulMuted),
                          )
                        : digestError != null
                        ? Text(
                            digestError!,
                            style: TextStyle(color: context.simpulDanger),
                          )
                        : Text(
                            (digestText == null || digestText!.isEmpty)
                                ? loc.digestEmpty
                                : digestText!,
                            style: const TextStyle(height: 1.4),
                          ),
                  ),
                  InfoCard(
                    title: loc.approvalsCard,
                    child: Text(
                      pending == 0
                          ? loc.noPendingApprovals
                          : loc.pendingDecisionCount(pending),
                      style: TextStyle(
                        color: pending > 0
                            ? context.simpulWarn
                            : context.simpulMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InfoCard(
                    title: loc.doctorCard,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: doctor.isEmpty
                          ? [
                              Text(
                                '—',
                                style: TextStyle(color: context.simpulMuted),
                              ),
                            ]
                          : doctor
                                .map(
                                  (c) => Text(
                                    '[${c['status']}] ${c['name']}: ${c['detail']}',
                                    style: TextStyle(
                                      color: c['status'] == 'fail'
                                          ? context.simpulDanger
                                          : c['status'] == 'warn'
                                          ? context.simpulWarn
                                          : null,
                                      height: 1.4,
                                    ),
                                  ),
                                )
                                .toList(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                loc.recentEvents,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              ...events
                  .take(20)
                  .map(
                    (e) => ListTile(
                      dense: true,
                      title: Text(e.type),
                      subtitle: Text(e.at),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// UIUX-NEWUSER: kartu "Mulai di sini" di dashboard — tiga langkah pertama
/// untuk pengguna baru (obrolan pertama, hubungkan provider, bantuan).
/// Semua aksi opsional: bila callback null, CTA terkait tidak dirender
/// (golden-safe). Dismiss hanya menyembunyikan kartu via host callback.
class _StarterCard extends StatelessWidget {
  const _StarterCard({
    this.onChat,
    this.onProvider,
    this.onHelp,
    this.onDismiss,
  });

  final VoidCallback? onChat;
  final VoidCallback? onProvider;
  final VoidCallback? onHelp;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      key: const Key('starter-card'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radius),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.rocket_launch_outlined, color: context.simpulAccent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  loc.starterCardTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(loc.starterCardBody, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (onChat != null)
                      FilledButton.icon(
                        key: const Key('btn-starter-chat'),
                        onPressed: onChat,
                        icon: const Icon(Icons.chat_bubble_outline, size: 16),
                        label: Text(loc.starterCardChat),
                      ),
                    if (onProvider != null)
                      OutlinedButton.icon(
                        key: const Key('btn-starter-provider'),
                        onPressed: onProvider,
                        icon: const Icon(Icons.key, size: 16),
                        label: Text(loc.starterCardProvider),
                      ),
                    if (onHelp != null)
                      TextButton(
                        key: const Key('btn-starter-help'),
                        onPressed: onHelp,
                        child: Text(loc.starterCardHelp),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (onDismiss != null)
            IconButton(
              key: const Key('btn-starter-dismiss'),
              tooltip: loc.starterCardDismiss,
              icon: const Icon(Icons.close_outlined, size: 18),
              onPressed: onDismiss,
            ),
        ],
      ),
    );
  }
}

/// UI-UX (docs/113): baris key-value untuk kartu runtime — kunci API mono
/// muted, nilai mono warna teks normal. Kunci adalah nama field status
/// runtime (bukan kata terlokalisasi).
class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TikoTheme.mono.copyWith(
                fontSize: 12,
                color: context.simpulMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TikoTheme.mono.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
