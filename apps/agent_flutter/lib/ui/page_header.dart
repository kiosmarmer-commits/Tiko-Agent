import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import 'theme.dart';

/// Header halaman bersama (GUI-P1): judul + subjudul + status runtime.
/// Dipakai halaman admin di main.dart dan halaman fitur baru.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.online,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final bool online;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final backLabel = loc?.back ?? 'Kembali';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        border: Border(bottom: BorderSide(color: context.simpulBorder)),
      ),
      child: Row(
        children: [
          if (Navigator.of(context).canPop())
            IconButton(
              tooltip: backLabel,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SimpulTheme.pageTitle.copyWith(fontSize: 18),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.simpulMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final label = online
                  ? (loc?.statusOnline ?? 'Online')
                  : (loc?.statusOffline ?? 'Offline');
              final statusColor =
                  online ? context.simpulSuccess : context.simpulDanger;
              // UI-UX (docs/111): pill status koneksi beranimasi — warna
              // pill & dot melunak 160 ms, label crossfade. Sebelumnya
              // perubahan online↔offline terjadi seketika di SEMUA halaman.
              final reduceMotion = prefersReducedMotion(context);
              final status = AnimatedContainer(
                duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
                curve: TikoMotion.easeOut,
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(SimpulTheme.radiusPill),
                  border: Border.all(color: statusColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration:
                          reduceMotion ? Duration.zero : TikoMotion.durationSm,
                      curve: TikoMotion.easeOut,
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                      ),
                    ),
                    if (constraints.maxWidth >= 70) ...[
                      const SizedBox(width: 6),
                      AnimatedSwitcher(
                        duration:
                            reduceMotion ? Duration.zero : TikoMotion.durationSm,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: child,
                        ),
                        child: Text(
                          label,
                          key: ValueKey(online),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
              return Semantics(
                label:
                    '${loc?.connectionStatus ?? 'Status koneksi'}: $label',
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: status,
                ),
              );
            },
          ),
          if (trailing != null) Flexible(child: trailing!),
        ],
      ),
    );
  }
}
