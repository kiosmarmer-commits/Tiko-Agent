
import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'tls_status_card.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Security Center (GUI-P1-10): konsolidasi status keamanan runtime —
/// safe mode/panic, sandbox, state kredensial, consent plugin, token
/// anomaly (E1), anomali rate, growth guard, dan ringkasan audit terakhir.
/// Semua read-only via `GET /v1/security`; tanpa nilai rahasia.
class SecurityPage extends StatelessWidget {
  const SecurityPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.surfaceSection,
    this.tlsStatus,
    this.onInstallTrustedCa,
    this.onIssueClientCert,
    this.onIssueClientMobileConfig,
    this.tlsCaUrl = _defaultTlsCaUrl,
    this.tlsMobileconfigUrl = _defaultTlsMobileconfigUrl,
  });

  final SecuritySnapshot? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Hermes S8: seksi surface A2UI dinamis yang dirender di atas konten.
  final Widget? surfaceSection;

  /// docs/83 — status TLS dashboard (null bila api.tls off → kartu disembunyikan).
  final TlsStatus? tlsStatus;

  /// docs/83 — aksi kartu TLS (opsional; button hilang bila null).
  final Future<Map<String, dynamic>> Function()? onInstallTrustedCa;
  final Future<Map<String, dynamic>> Function(String deviceId,
      {String password})? onIssueClientCert;
  final Future<String> Function(
    String deviceId, {
    String password,
    int days,
  })? onIssueClientMobileConfig;
  final Uri Function() tlsCaUrl;
  final Uri Function() tlsMobileconfigUrl;

  static Uri _defaultTlsCaUrl() => Uri(path: '/v1/tls/ca');
  static Uri _defaultTlsMobileconfigUrl() => Uri(path: '/v1/tls/mobileconfig');

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = this.snapshot;
    return Column(
      children: [
        PageHeader(
          title: 'Security',
          subtitle: snapshot == null
              ? loc.securitySubtitleEmpty
              : loc.securitySubtitle(
                  _statusLabel(snapshot),
                  snapshot.plugins.length,
                  snapshot.activeSessions,
                ),
          online: online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onRefresh != null)
                RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: onRefresh,
                  refreshing: loading,
                ),
            ],
          ),
        ),
        if (surfaceSection != null) surfaceSection!,
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
            StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Expanded(
          child: snapshot == null
              ? StatusViews.empty(context, message: loc.noSecurityData)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    _SafetyCard(snapshot: snapshot),
                    TlsStatusCard(
                      status: tlsStatus,
                      onInstallTrustedCa: onInstallTrustedCa,
                      onIssueClientCert: onIssueClientCert,
                      onIssueClientMobileConfig: onIssueClientMobileConfig,
                      tlsCaUrl: tlsCaUrl,
                      tlsMobileconfigUrl: tlsMobileconfigUrl,
                    ),
                    _AutonomyCard(autonomy: snapshot.autonomy),
                    _TokenAnomalyCard(snapshot: snapshot),
                    _PluginConsentsCard(plugins: snapshot.plugins),
                    _GuardCard(snapshot: snapshot),
                    _AuditCard(
                      total: snapshot.auditTotal,
                      recent: snapshot.auditRecent,
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  String _statusLabel(SecuritySnapshot snapshot) {
    if (snapshot.panic) return 'PANIC';
    if (snapshot.safeMode) return 'safe mode';
    return 'normal';
  }
}

class _SafetyCard extends StatelessWidget {
  const _SafetyCard({required this.snapshot});

  final SecuritySnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final danger = snapshot.panic || snapshot.stopRequested;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(
          color: danger ? context.simpulDanger : context.simpulBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.securitySectionSafety,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _Pill(
                label: snapshot.safeMode ? 'safe mode ON' : 'safe mode OFF',
                status: snapshot.safeMode,
              ),
              if (snapshot.panic)
                _Pill(label: loc.panicPill, status: false),
              if (snapshot.stopRequested)
                _Pill(label: loc.stopRequestPill, status: false),
              _Pill(label: 'sandbox ${snapshot.sandbox}', status: true),
              _Pill(
                label: snapshot.sealedStorage
                    ? loc.credsEncrypted
                    : loc.credsPlaintext,
                status: snapshot.sealedStorage,
              ),
              // R1 (docs/31): ukuran pool kredensial + TTL rotasi
              // terjadwal — hanya angka, tanpa nilai key.
              _Pill(
                label:
                    'creds ${snapshot.credentialTotal} @ ${snapshot.credentialProviders} provider'
                    '${snapshot.credentialMaxAgeDays > 0 ? ' · TTL ${snapshot.credentialMaxAgeDays}d' : ''}',
                status: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(loc.activeSessionsLine(snapshot.activeSessions),
              style: TextStyle(color: context.simpulMuted, fontSize: 12)),
        ],
      ),
    );
  }
}

/// docs/60 — kartu status otonomi read-only: profil, godmode, mode izin
/// efektif, dan budget. Tidak dirender bila daemon lama tidak menyediakan
/// key `autonomy` (fail-open). Read-only — perubahan tetap hanya via
/// config file + restart (operator-only, docs/60 §6).
class _AutonomyCard extends StatelessWidget {
  const _AutonomyCard({required this.autonomy});

  final Map<String, dynamic> autonomy;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    if (autonomy.isEmpty) return const SizedBox.shrink();
    final profile = '${autonomy['profile'] ?? 'off'}';
    final godmode = autonomy['godmode'] == true;
    final mode = '${autonomy['permission_mode_effective'] ?? '-'}';
    final channel = '${autonomy['report_channel'] ?? ''}';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(
          color: profile == 'autopilot'
              ? context.simpulAccent
              : context.simpulBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.autonomyCardTitle,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _Pill(
                label: '${loc.autonomyProfileLabel}: '
                    '${profile == 'autopilot' ? loc.autonomyActive : loc.autonomyOff}',
                status: profile == 'autopilot',
                tooltip: loc.tooltipAutonomyProfile,
              ),
              _Pill(
                label: '${loc.autonomyGodmodeLabel}: '
                    '${godmode ? loc.autonomyActive : loc.autonomyOff}',
                status: godmode,
                tooltip: loc.tooltipAutonomyGodmode,
              ),
              _Pill(
                label: '${loc.autonomyPermissionModeLabel}: $mode',
                status: true,
                tooltip: loc.tooltipAutonomyPermissionMode,
              ),
              if (channel.isNotEmpty)
                _Pill(
                  label: '${loc.autonomyReportChannelLabel}: $channel',
                  status: true,
                  tooltip: loc.tooltipAutonomyReportChannel,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TokenAnomalyCard extends StatelessWidget {
  const _TokenAnomalyCard({required this.snapshot});

  final SecuritySnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.securitySectionTokenAnomaly,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          Text(
            snapshot.tokenAnomalyEnabled
                ? loc.anomalyActive(
                    snapshot.quarantinesToday,
                    snapshot.maxQuarantinesPerDay,
                  )
                : loc.anomalyInactive,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          if (snapshot.tokenSkillStats.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...snapshot.tokenSkillStats.map(
              (s) => Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  loc.baselineSamples(s.slug, s.samples),
                  style: TextStyle(color: context.simpulMuted, fontSize: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PluginConsentsCard extends StatelessWidget {
  const _PluginConsentsCard({required this.plugins});

  final List<SecurityPluginItem> plugins;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.securitySectionPluginConsent,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          if (plugins.isEmpty)
            Text(loc.noPluginsRegistered,
                style: TextStyle(color: context.simpulMuted, fontSize: 12))
          else
            ...plugins.map(
              (plugin) => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(plugin.id,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Text(
                      plugin.pending
                          ? loc.pendingConsent
                          : plugin.registered
                              ? loc.grantedCount(plugin.grantedCount)
                              : loc.notRegistered,
                      style: TextStyle(
                        color: plugin.pending
                            ? context.simpulWarn
                            : context.simpulMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GuardCard extends StatelessWidget {
  const _GuardCard({required this.snapshot});

  final SecuritySnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.securitySectionGuardRate,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          Text(
            loc.guardRateLine(
              snapshot.guardBlockedTurns,
              snapshot.guardSanitizedTurns,
              snapshot.rateMaxEvents,
              snapshot.rateWindowSec,
            ),
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _AuditCard extends StatelessWidget {
  const _AuditCard({required this.total, required this.recent});

  final int total;
  final List<Map<String, dynamic>> recent;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.lastAuditTitle(total),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 6),
          if (recent.isEmpty)
            Text(loc.noAuditEntries,
                style: TextStyle(color: context.simpulMuted, fontSize: 12))
          else
            ...recent.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${entry['ts'] ?? '-'} \u00b7 ${entry['tool'] ?? '-'} \u00b7 '
                  'risk ${entry['risk'] ?? '-'} \u00b7 ${entry['verdict'] ?? '-'}'
                  '${entry['session'] == null ? '' : ' \u00b7 ${entry['session']}'}',
                  style: TextStyle(color: context.simpulMuted, fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.status, this.tooltip});

  final String label;
  final bool status;

  /// UIUX-NEWUSER: penjelasan singkat istilah otonomi (profile, godmode,
  /// permission mode, report channel) — bantu pengguna baru memahami arti
  /// tiap pill tanpa harus membuka dokumentasi. Null = tanpa tooltip.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final color = status ? context.simpulSuccess : context.simpulMuted;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
    if (tooltip == null || tooltip!.isEmpty) return pill;
    return Tooltip(message: tooltip!, child: pill);
  }
}
