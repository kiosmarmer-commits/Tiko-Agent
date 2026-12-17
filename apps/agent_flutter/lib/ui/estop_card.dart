import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import 'info_card.dart';
import 'theme.dart';
import 'result_snack.dart';

/// Kartu ESTOP runtime (GUI-P4): status engage/release + tombol toggle.
/// Engage meminta alasan (opsional), release konfirmasi dulu.
class EstopCard extends StatelessWidget {
  const EstopCard({
    super.key,
    required this.snapshot,
    this.loading = false,
    this.error,
    this.onToggle,
    this.onRefresh,
  });

  final EstopSnapshot? snapshot;
  final bool loading;
  final String? error;
  final Future<bool> Function(bool engaged, String? reason)? onToggle;
  final Future<void> Function()? onRefresh;

  Future<void> _toggle(BuildContext context, bool engage) async {
    final loc = locOf(context);
    String? reason;
    if (engage) {
      reason = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          final controller = TextEditingController();
          return AlertDialog(
            title: Text(loc.estopEngageTitle),
            content: TextField(
              key: const Key('estop-reason-field'),
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: loc.estopReasonHint,
                hintText: loc.estopReasonHint,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(loc.cancel),
              ),
              FilledButton(
                key: const Key('estop-engage-confirm'),
                onPressed: () =>
                    Navigator.of(dialogContext).pop(controller.text),
                child: Text(loc.estopEngageButton),
              ),
            ],
          );
        },
      );
      if (reason == null) return;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(loc.estopReleaseTitle),
          content: Text(loc.estopReleaseConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              key: const Key('estop-release-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(loc.estopReleaseButton),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    final ok =
        await onToggle?.call(
          engage,
          reason == null || reason.trim().isEmpty ? null : reason.trim(),
        ) ??
        false;
    if (!context.mounted) return;
    final loc2 = locOf(context);
    showStatusSnack(
      context,
      ok: ok,
      message: ok ? loc2.estopToggled : loc2.estopToggleFailed,
    );
    await onRefresh?.call();
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final engaged = snapshot?.engaged ?? false;
    final color = engaged ? context.simpulDanger : context.simpulSuccess;
    // UI-UX (docs/112): perubahan state keselamatan engaged↔released
    // melunak 200 ms (ikon morph + warna) — sebelumnya melompat seketika.
    final reduceMotion = prefersReducedMotion(context);
    return InfoCard(
      title: loc.estopCardTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSwitcher(
                duration: reduceMotion ? Duration.zero : TikoMotion.durationMd,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: animation, child: child),
                ),
                child: Icon(
                  engaged ? Icons.report : Icons.verified_outlined,
                  key: ValueKey(engaged),
                  size: 18,
                  color: color,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: reduceMotion
                      ? Duration.zero
                      : TikoMotion.durationMd,
                  curve: TikoMotion.easeOut,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  child: Text(engaged ? loc.estopEngaged : loc.estopReleased),
                ),
              ),
            ],
          ),
          if (engaged &&
              snapshot?.reason != null &&
              snapshot!.reason!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              loc.estopReasonLabel(snapshot!.reason!),
              style: TextStyle(color: context.simpulMuted, height: 1.4),
            ),
          ],
          if (engaged && snapshot?.engagedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              '${loc.estopEngagedAtLabel}: ${snapshot!.engagedAt}',
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 6),
            Text(
              error!,
              style: TextStyle(color: context.simpulDanger, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          loading
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonalIcon(
                  key: Key(engaged ? 'estop-release-btn' : 'estop-engage-btn'),
                  onPressed: onToggle == null
                      ? null
                      : () => _toggle(context, !engaged),
                  style: FilledButton.styleFrom(foregroundColor: color),
                  icon: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : TikoMotion.durationMd,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: Icon(
                      engaged ? Icons.play_arrow_outlined : Icons.report,
                      key: ValueKey(engaged),
                      size: 18,
                    ),
                  ),
                  label: Text(
                    engaged ? loc.estopReleaseButton : loc.estopEngageButton,
                  ),
                ),
        ],
      ),
    );
  }
}
