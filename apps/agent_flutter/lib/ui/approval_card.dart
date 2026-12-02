import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import 'chat_controller.dart';
import 'theme.dart';

/// R2 (UX agent, paper arXiv 2512.00742): kartu persetujuan yang netral dan
/// terinformasi — nama tool + chip level risiko + args tampil jelas, dengan
/// tombol approve/deny berbobot visual SETARA (tanpa nudge ke approve).
///
/// Data (tool/risk/args) berasal dari event `approval.pending` yang dibawa
/// frame `confirm` WS; kosong bila transport lama tidak menyediakannya.
class ApprovalCard extends StatelessWidget {
  const ApprovalCard({
    super.key,
    required this.confirm,
    required this.onAllow,
    required this.onDeny,
  });

  final ConfirmRequest confirm;
  final VoidCallback onAllow;
  final VoidCallback onDeny;

  Color _riskColor(BuildContext context) => switch (confirm.risk) {
        'high' || 'critical' => context.simpulDanger,
        'medium' => context.simpulWarn,
        'low' => context.simpulSuccess,
        _ => context.simpulMuted,
      };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final riskColor = _riskColor(context);
    final prompt = confirm.prompt;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        border: Border(top: BorderSide(color: context.simpulBorder)),
      ),
      child: Semantics(
        liveRegion: true,
        label: loc.approvalWaiting(prompt),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 20, color: riskColor),
                const SizedBox(width: 10),
                if (confirm.risk.isNotEmpty) ...[
                  Container(
                    key: const Key('chip-approval-risk'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: riskColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      loc.approvalRiskLabel(confirm.risk),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: riskColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    confirm.tool.isEmpty
                        ? loc.approvalToolUnknown
                        : confirm.tool,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
            if (confirm.args.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                confirm.args,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: context.simpulMuted,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              loc.confirmPrompt(prompt),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.simpulWarn, fontSize: 12),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('btn-approval-deny'),
                  onPressed: onDeny,
                  child: Text(loc.deny),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const Key('btn-approval-allow'),
                  onPressed: onAllow,
                  child: Text(loc.allow),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
