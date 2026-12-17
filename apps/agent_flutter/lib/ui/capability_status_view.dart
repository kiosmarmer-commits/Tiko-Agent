import 'package:flutter/material.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../data/models.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';

/// P0.3 (Fase F): status kapabilitas — level jujur per grup
/// (available/configured/connected/tested/degraded) dari
/// `GET /v1/capabilities`. Dipakai dashboard dan wizard onboarding.
class CapabilityStatusSection extends StatelessWidget {
  const CapabilityStatusSection({super.key, required this.snapshot});

  final CapabilitySnapshot? snapshot;

  Color _statusColor(BuildContext context, String status) {
    return switch (status) {
      'configured' || 'connected' || 'tested' => context.simpulSuccess,
      'degraded' => context.simpulWarn,
      'available' => context.simpulAccent,
      _ => context.simpulMuted,
    };
  }

  String _statusLabel(AppLocalizations loc, String status) {
    return switch (status) {
      'available' => loc.capabilityLevelAvailable,
      'configured' => loc.capabilityLevelConfigured,
      'connected' => loc.capabilityLevelConnected,
      'tested' => loc.capabilityLevelTested,
      'degraded' => loc.capabilityLevelDegraded,
      _ => loc.capabilityLevelUnknown,
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = this.snapshot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                loc.capabilityTitle,
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            if (snapshot != null && snapshot.degraded)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: context.simpulWarn.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  loc.capabilityDegradedBadge,
                  style: TextStyle(
                      color: context.simpulWarn,
                      fontSize: 11,
                      fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (snapshot == null)
          Text(
            loc.capabilityEmpty,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          )
        // docs/118: snapshot ada tapi kosong sebelumnya merender kolom
        // tanpa isi; kini diberi pesan muted agar pengguna tidak melihat
        // blok kosong tanpa konteks.
        else if (snapshot.groups.isEmpty)
          Text(
            loc.capabilityNoGroups,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          )
        else
          Column(
            children: [
              for (final group in snapshot.groups)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // UI-UX (docs/112): dot status beranimasi — warna
                      // melunak saat snapshot kapabilitas berubah.
                      StatusDot(
                        color: _statusColor(context, group.status),
                        size: 10,
                        margin: const EdgeInsets.only(top: 4),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${group.label} '
                              '\u00b7 ${_statusLabel(loc, group.status)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                            if (group.detail.isNotEmpty)
                              Text(
                                group.detail,
                                style: TextStyle(
                                    color: context.simpulMuted, fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Dialog penjelasan level status (legend) — dipanggil dari dashboard.
Future<void> showCapabilityLegendDialog(BuildContext context) async {
  final loc = locOf(context);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(loc.capabilityLegendTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _legendRow(context, loc.capabilityLevelAvailable,
              loc.capabilityLegendAvailable),
          _legendRow(context, loc.capabilityLevelConfigured,
              loc.capabilityLegendConfigured),
          _legendRow(context, loc.capabilityLevelConnected,
              loc.capabilityLegendConnected),
          _legendRow(context, loc.capabilityLevelTested, loc.capabilityLegendTested),
          _legendRow(context, loc.capabilityLevelDegraded,
              loc.capabilityLegendDegraded),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(loc.close),
        ),
      ],
    ),
  );
}

Widget _legendRow(BuildContext context, String level, String description) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(level,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Text(description,
            style: TextStyle(color: context.simpulMuted, fontSize: 12)),
      ],
    ),
  );
}
